/*
 * Tencent is pleased to support the open source community by making
 * MMKV available.
 *
 * Copyright (C) 2026 THL A29 Limited, a Tencent company.
 * All rights reserved.
 *
 * Licensed under the BSD 3-Clause License (the "License"); you may not use
 * this file except in compliance with the License. You may obtain a copy of
 * the License at
 *
 *       https://opensource.org/licenses/BSD-3-Clause
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#undef NDEBUG
#include <MMKV/MMKV.h>
#include "MMKVMetaInfo.hpp"
#include <cassert>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <filesystem>
#include <fstream>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

namespace fs = std::filesystem;
using mmkv::MMKVMetaInfo;

// Link the static core so this hook can stop a process right after it shrinks the file.
static bool exitAfterTruncate = false;

extern "C" int ftruncate(int fd, off_t size) noexcept(noexcept(::ftruncate(fd, size))) {
    static const auto original = reinterpret_cast<int (*)(int, off_t)>(dlsym(RTLD_NEXT, "ftruncate"));
    const auto result = original(fd, size);
    if (exitAfterTruncate) {
        _exit(result == 0 ? 0 : 1);
    }
    return result;
}

static MMKVMetaInfo readMeta(const fs::path &root, const std::string &id) {
    MMKVMetaInfo info;
    std::ifstream file(root / (id + ".crc"), std::ios::binary);
    assert(file.read(reinterpret_cast<char *>(&info), sizeof(info)));
    return info;
}

static void checkValue(MMKV *kv, const std::string &expected) {
    std::string value;
    assert(kv && kv->getString("keep", value) && value == expected);
}

class ChangeHandler : public mmkv::MMKVHandler {
public:
    std::string lastChangedID;
    unsigned changes = 0;

    void onContentChangedByOuterProcess(const std::string &id) override {
        lastChangedID = id;
        ++changes;
    }
};

static void notifyPeer(int fd) {
    assert(write(fd, "r", 1) == 1);
}

static void waitForPeer(int fd) {
    char ack;
    assert(read(fd, &ack, 1) == 1);
}

static void waitForChild(pid_t child) {
    int status = 0;
    assert(waitpid(child, &status, 0) == child);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

static void checkNotification(MMKV *reader, ChangeHandler &handler) {
    const auto previous = handler.changes;
    reader->checkContentChanged();
    reader->checkContentChanged();
    assert(handler.changes == previous + 1 && handler.lastChangedID == reader->mmapID());
}

static void testTrim(const std::string &root, const std::string *key, bool compacted) {
    const auto id = std::string("trim-") + (key ? "encrypted-" : "plain-") + (compacted ? "compact" : "pending");
    auto *reader = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
    assert(reader && reader->set("live", "keep"));
    const std::string padding(sysconf(_SC_PAGESIZE) * 3, 'p');
    assert(reader->set(padding, "pad1") && reader->set(padding, "pad2"));
    reader->close();

    // Fork before opening the reader and writer so they acquire independent file locks.
    int fds[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, fds) == 0);
    const auto child = fork();
    assert(child >= 0);
    if (child == 0) {
        close(fds[0]);
        auto *writer = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
        assert(writer && writer->removeValuesForKeys({"pad1", "pad2"}));
        if (!compacted) {
            assert(writer->set(true, "extra"));
        }
        notifyPeer(fds[1]);
        waitForPeer(fds[1]);
        writer->trim();
        _exit(0);
    }
    close(fds[1]);
    waitForPeer(fds[0]);
    reader = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
    checkValue(reader, "live");
    const auto oldCapacity = reader->totalSize();
    const auto oldSequence = readMeta(root, id).m_sequence;
    notifyPeer(fds[0]);
    close(fds[0]);
    waitForChild(child);
    assert(readMeta(root, id).m_sequence == oldSequence + 1);
    ChangeHandler handler;
    MMKV::registerHandler(&handler);
    checkNotification(reader, handler);
    assert(reader->totalSize() < oldCapacity);
    checkValue(reader, "live");
    assert(reader->containsKey("extra") == !compacted);
    reader->close();
    MMKV::unRegisterHandler();
}

static void testInterruptedClear(const std::string *key) {
    const auto id = std::string("clear-") + (key ? "encrypted" : "plain");
    auto *reader = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
    assert(reader && reader->set("live", "keep"));
    assert(reader->set(std::string(sysconf(_SC_PAGESIZE) * 3, 'p'), "pad"));
    reader->close();

    // Fork before opening the reader and writer so they acquire independent file locks.
    int fds[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, fds) == 0);
    const auto child = fork();
    assert(child >= 0);
    if (child == 0) {
        close(fds[0]);
        waitForPeer(fds[1]);
        auto *writer = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
        checkValue(writer, "live");
        exitAfterTruncate = true;
        writer->clearAll();
        _exit(1); // clearAll() must have shrunk the file.
    }
    close(fds[1]);
    reader = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
    checkValue(reader, "live");
    const auto oldCapacity = reader->totalSize();
    notifyPeer(fds[0]);
    close(fds[0]);
    waitForChild(child);
    ChangeHandler handler;
    MMKV::registerHandler(&handler);
    checkNotification(reader, handler);
    assert(reader->totalSize() < oldCapacity);
    assert(reader->count() == 0);
    assert(reader->set("fresh", "keep"));
    checkValue(reader, "fresh");
    reader->close();
    MMKV::unRegisterHandler();
}

static void testRestore(const std::string &root, const std::string &backupDir, const std::string *key, bool cached) {
    const auto id = std::string("restore-") + (key ? "encrypted-" : "plain-") + (cached ? "cached" : "uncached");
    auto *backup = MMKV::mmkvWithID(id, MMKV_SINGLE_PROCESS, key, &backupDir);
    assert(backup && backup->set("snapshot", "keep"));
    backup->sync(MMKV_SYNC);
    backup->close();
    auto *reader = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key, nullptr, 8 * sysconf(_SC_PAGESIZE));
    assert(reader && reader->set("original", "keep"));
    reader->close();

    // Open the reader after fork so the child can exercise either restore path.
    int fds[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, fds) == 0);
    const auto child = fork();
    assert(child >= 0);
    if (child == 0) {
        close(fds[0]);
        waitForPeer(fds[1]);
        if (cached) {
            checkValue(MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key), "original");
        }
        rlimit limit;
        assert(getrlimit(RLIMIT_FSIZE, &limit) == 0);
        const rlimit noWrites = {0, limit.rlim_max};
        assert(signal(SIGXFSZ, SIG_IGN) != SIG_ERR);
        assert(setrlimit(RLIMIT_FSIZE, &noWrites) == 0);
        const bool restored = MMKV::restoreOneFromDirectory(id, backupDir);
        assert(setrlimit(RLIMIT_FSIZE, &limit) == 0 && !restored);
        notifyPeer(fds[1]);
        waitForPeer(fds[1]);
        assert(MMKV::restoreOneFromDirectory(id, backupDir));
        _exit(0);
    }
    close(fds[1]);
    reader = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
    checkValue(reader, "original");
    const auto backupSize = fs::file_size(fs::path(backupDir) / id);
    assert(reader->totalSize() > backupSize);
    auto original = readMeta(root, id);
    auto snapshot = readMeta(backupDir, id);
    ChangeHandler handler;
    MMKV::registerHandler(&handler);
    notifyPeer(fds[0]);
    waitForPeer(fds[0]);
    auto failed = readMeta(root, id);
    ++original.m_sequence;
    assert(memcmp(&failed, &original, sizeof(failed)) == 0);
    checkNotification(reader, handler);
    checkValue(reader, "original");
    notifyPeer(fds[0]);
    close(fds[0]);
    waitForChild(child);
    auto restored = readMeta(root, id);
    snapshot.m_sequence = failed.m_sequence + 1;
    assert(memcmp(&restored, &snapshot, sizeof(restored)) == 0);
    checkNotification(reader, handler);
    assert(reader->totalSize() == backupSize);
    checkValue(reader, "snapshot");
    reader->close();
    MMKV::unRegisterHandler();
}

int main() {
    char directory[] = "mmkv-trim-XXXXXX";
    assert(mkdtemp(directory));
    const auto root = fs::absolute(directory);
    const auto live = (root / "live").string();
    const auto backup = (root / "backup").string();
    MMKV::initializeMMKV(live, MMKVLogWarning);
    std::vector<const std::string *> keys = {nullptr};
#ifndef MMKV_DISABLE_CRYPT
    const std::string key = "trim-test";
    keys.push_back(&key);
#endif
    for (const auto *key : keys) {
        for (bool compacted : {false, true}) {
            testTrim(live, key, compacted);
        }
        testInterruptedClear(key);
        for (bool cached : {false, true}) {
            testRestore(live, backup, key, cached);
        }
    }
    MMKV::onExit();
    fs::remove_all(root);
}
