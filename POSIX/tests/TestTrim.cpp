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
#include <cassert>
#include <csignal>
#include <cstdlib>
#include <filesystem>
#include <string>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

static void notifyPeer(int fd) {
    assert(write(fd, "x", 1) == 1);
}

static void waitForPeer(int fd) {
    char value;
    assert(read(fd, &value, 1) == 1);
}

// One process trims a store while another process has it open, then the other process writes past the new end.
static void testTrimWhileOpenElsewhere(bool encrypted) {
    const std::string id = encrypted ? "trim-encrypted" : "trim-plain";
    const std::string cryptKey = "trim-test";
    const auto *key = encrypted ? &cryptKey : nullptr;
    const std::string value(sysconf(_SC_PAGESIZE) / 4, 'x');
    constexpr int newKeys = 8;

    int fds[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, fds) == 0);
    // Fork before opening the store, so that each process has its own file lock.
    const auto child = fork();
    assert(child >= 0);
    if (child == 0) {
        close(fds[0]);
        waitForPeer(fds[1]);
        auto *kv = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
        std::string result;
        assert(kv && kv->getString("keep", result) && result == value);
        notifyPeer(fds[1]);
        waitForPeer(fds[1]);
        for (int i = 0; i < newKeys; i++) {
            assert(kv->set(value, "new-" + std::to_string(i)));
        }
        _exit(0);
    }
    close(fds[1]);

    auto *kv = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
    assert(kv && kv->set(value, "keep"));
    std::vector<std::string> oldKeys;
    for (int i = 0; i < 64; i++) {
        oldKeys.push_back("old-" + std::to_string(i));
        assert(kv->set(value, oldKeys.back()));
    }
    assert(kv->removeValuesForKeys(oldKeys));
    notifyPeer(fds[0]);
    waitForPeer(fds[0]);

    const auto oldSize = kv->totalSize();
    kv->trim();
    assert(kv->totalSize() < oldSize);
    notifyPeer(fds[0]);
    int status = 0;
    assert(waitpid(child, &status, 0) == child);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
    close(fds[0]);

    for (bool reopen : {false, true}) {
        if (reopen) {
            kv->close();
            kv = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
        }
        assert(kv && kv->count() == newKeys + 1);
        std::string result;
        assert(kv->getString("keep", result) && result == value);
        for (int i = 0; i < newKeys; i++) {
            assert(kv->getString("new-" + std::to_string(i), result) && result == value);
        }
    }
    kv->close();
}

// Nothing has changed since the backup, but another process has made the file larger. Restoring the backup cuts the file.
static void testRestoreWhileOpenElsewhere(bool encrypted, bool isOpen, bool diskFull) {
    const auto id = "restore-" + std::to_string(encrypted) + std::to_string(isOpen) + std::to_string(diskFull);
    const auto backupDir = MMKV::getRootDir() + "-backup";
    const std::string value(100 * 1024, 'x');
    const auto openStore = [&](size_t capacity) {
        const std::string cryptKey = "trim-test";
        MMKVConfig config;
        config.mode = MMKV_MULTI_PROCESS;
#ifndef MMKV_DISABLE_CRYPT
        config.cryptKey = encrypted ? &cryptKey : nullptr;
#endif
        config.expectedCapacity = capacity;
        auto *kv = MMKV::mmkvWithID(id, config);
        assert(kv);
        return kv;
    };

    int fds[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, fds) == 0);
    const auto child = fork();
    assert(child >= 0);
    if (child == 0) {
        close(fds[0]);
        waitForPeer(fds[1]);
        auto *kv = openStore(1024 * 1024);
        std::string result;
        assert(kv->getString("keep", result) && result == "old");
        notifyPeer(fds[1]);
        waitForPeer(fds[1]);
        assert(kv->set(value, "new"));
        _exit(0);
    }
    close(fds[1]);

    auto *kv = openStore(0);
    assert(kv->set("old", "keep"));
    assert(MMKV::backupOneToDirectory(id, backupDir));
    notifyPeer(fds[0]);
    waitForPeer(fds[0]);
    if (!isOpen) {
        kv->close();
    }
    // no file can be written, as if the disk is full
    rlimit oldLimit = {};
    assert(getrlimit(RLIMIT_FSIZE, &oldLimit) == 0);
    if (diskFull) {
        const rlimit noSpace = {0, oldLimit.rlim_max};
        assert(setrlimit(RLIMIT_FSIZE, &noSpace) == 0);
    }
    const auto restored = MMKV::restoreOneFromDirectory(id, backupDir);
    assert(setrlimit(RLIMIT_FSIZE, &oldLimit) == 0);
    assert(restored == !diskFull);
    notifyPeer(fds[0]);
    int status = 0;
    assert(waitpid(child, &status, 0) == child);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
    close(fds[0]);

    kv = openStore(0);
    std::string result;
    assert(kv->count() == 2);
    assert(kv->getString("keep", result) && result == "old");
    assert(kv->getString("new", result) && result == value);
    kv->close();
}

int main() {
    char root[] = "mmkv-trim-XXXXXX";
    assert(mkdtemp(root));
    // writing fails instead of ending the process, see RLIMIT_FSIZE
    signal(SIGXFSZ, SIG_IGN);
    MMKV::initializeMMKV(std::filesystem::absolute(root).string(), MMKVLogWarning);
    for (bool encrypted : {false, true}) {
#ifdef MMKV_DISABLE_CRYPT
        if (encrypted) {
            continue;
        }
#endif
        testTrimWhileOpenElsewhere(encrypted);
        for (bool isOpen : {false, true}) {
            for (bool diskFull : {false, true}) {
                testRestoreWhileOpenElsewhere(encrypted, isOpen, diskFull);
            }
        }
    }
    MMKV::onExit();
    std::filesystem::remove_all(root);
    std::filesystem::remove_all(std::string(root) + "-backup");
}
