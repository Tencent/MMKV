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
#include <cerrno>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <sys/file.h>
#include <sys/wait.h>
#include <unistd.h>

// Runs once, while this process waits for an exclusive file lock.
static std::function<void()> whileWaiting;
static int locksToSkip = 0;
extern "C" int __real_flock(int fd, int operation);
extern "C" int __wrap_flock(int fd, int operation) {
    if (whileWaiting && operation == (LOCK_EX | LOCK_NB)) {
        // As if another process has the shared lock too: this process has to let go of its own and wait.
        errno = EWOULDBLOCK;
        return -1;
    }
    if (whileWaiting && operation == LOCK_EX && locksToSkip-- == 0) {
        auto callback = std::move(whileWaiting);
        whileWaiting = nullptr;
        callback();
    }
    return __real_flock(fd, operation);
}

static int changesReported = 0;
class Handler : public mmkv::MMKVHandler {
    void onContentChangedByOuterProcess(const std::string &) override { changesReported++; }
};

// Another process that does its work when run() is called.
class Process {
    pid_t m_pid;
    int m_pipe[2];

public:
    // Fork before opening the store, so that each process has its own file lock.
    explicit Process(const std::function<bool()> &work) {
        assert(pipe(m_pipe) == 0);
        m_pid = fork();
        assert(m_pid >= 0);
        if (m_pid == 0) {
            close(m_pipe[1]);
            char start;
            _exit(read(m_pipe[0], &start, 1) == 1 && work() ? 0 : 1);
        }
        close(m_pipe[0]);
    }

    void run() {
        assert(write(m_pipe[1], "x", 1) == 1);
        close(m_pipe[1]);
        int status = 0;
        assert(waitpid(m_pid, &status, 0) == m_pid);
        assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
    }
};

static MMKV *openStore(const std::string &id, bool encrypted, bool recover = false, size_t capacity = 0) {
    MMKVConfig config;
    config.mode = MMKV_MULTI_PROCESS;
#ifndef MMKV_DISABLE_CRYPT
    static const std::string cryptKey = "first-open-test";
    config.cryptKey = encrypted ? &cryptKey : nullptr;
#endif
    config.expectedCapacity = capacity;
    config.recover = recover ? OnErrorRecover : OnErrorDiscard;
    auto *kv = MMKV::mmkvWithID(id, config);
    assert(kv);
    return kv;
}

static bool save(MMKV *kv, const std::string &key) {
    return kv->set(key, key);
}

static bool hasSaved(MMKV *kv, const std::string &key) {
    std::string value;
    return kv->getString(key, value) && value == key;
}

static void checkNothingLost(MMKV *kv, const std::string &id, bool encrypted) {
    assert(!whileWaiting);
    assert(hasSaved(kv, "other"));
    assert(save(kv, "mine"));
    kv->close();
    kv = openStore(id, encrypted);
    assert(hasSaved(kv, "other") && hasSaved(kv, "mine"));
    kv->close();
}

// Two processes open a new store. The first one has to wait for the data file, the meta file, or the first load.
static void testNewStore(bool encrypted, int lockIndex) {
    const auto id = "new-" + std::to_string(encrypted) + std::to_string(lockIndex);
    Process other([&] { return save(openStore(id, encrypted), "other"); });
    whileWaiting = [&] { other.run(); };
    locksToSkip = lockIndex;
    changesReported = 0;
    auto *kv = openStore(id, encrypted);
    assert(!hasSaved(kv, "mine"));
    // what the first load finds isn't a change
    assert(changesReported == 0);
    checkNothingLost(kv, id, encrypted);
}

// The store is already open here when it's cleared.
static void testClearedStore(bool encrypted) {
    const auto id = "cleared-" + std::to_string(encrypted);
    Process cleaner([&] {
        openStore(id, encrypted)->clearAll();
        return true;
    });
    Process other([&] { return save(openStore(id, encrypted), "other"); });
    auto *kv = openStore(id, encrypted);
    assert(save(kv, "old"));
    cleaner.run();
    whileWaiting = [&] { other.run(); };
    locksToSkip = 0;
    assert(!hasSaved(kv, "old"));
    checkNothingLost(kv, id, encrypted);
}

static void damageStore(const std::string &id) {
    std::fstream meta(MMKV::getRootDir() + "/" + id + ".crc", std::ios::in | std::ios::out | std::ios::binary);
    // the CRC, and the one of the last confirmed state
    for (int offset : {0, 36}) {
        meta.seekg(offset);
        const auto byte = meta.get();
        meta.seekp(offset);
        meta.put(static_cast<char>(byte ^ 1));
    }
    meta.close();
    assert(meta);
}

// Both processes find a wrong CRC, and repair or discard the store.
static void testDamagedStore(bool encrypted, bool recover) {
    const auto id = "damaged-" + std::to_string(encrypted) + std::to_string(recover);
    Process creator([&] {
        auto *kv = openStore(id, encrypted);
        return save(kv, "old") && save(kv, "old2");
    });
    Process other([&] { return save(openStore(id, encrypted, recover), "other"); });
    creator.run();
    damageStore(id);

    auto *kv = openStore(id, encrypted, recover);
    whileWaiting = [&] { other.run(); };
    locksToSkip = 0;
    assert(hasSaved(kv, "old") == recover);
    checkNothingLost(kv, id, encrypted);
}

// The store is already open here when it's damaged, and another process clears it during the repair.
static void testClearedDuringRepair(bool encrypted) {
    const auto id = "cleared-during-repair-" + std::to_string(encrypted);
    Process creator([&] {
        auto *kv = openStore(id, encrypted);
        return save(kv, "old") && save(kv, "old2");
    });
    Process cleaner([&] {
        openStore(id, encrypted, true)->clearAll();
        return true;
    });
    auto *kv = openStore(id, encrypted, true);
    assert(save(kv, "first"));
    creator.run();
    damageStore(id);

    whileWaiting = [&] { cleaner.run(); };
    locksToSkip = 0;
    assert(kv->count() == 0);
    assert(!whileWaiting);
    kv->close();
}

// The file got smaller than this process wants it, and another process grows it first.
static void testGrownFile(bool encrypted) {
    constexpr size_t capacity = 1024 * 1024;
    const auto id = "grown-" + std::to_string(encrypted);
    Process trimmer([&] {
        auto *kv = openStore(id, encrypted);
        const auto saved = save(kv, "other");
        kv->trim();
        return saved;
    });
    Process grower([&] {
        openStore(id, encrypted, false, capacity);
        return true;
    });
    auto *kv = openStore(id, encrypted, false, capacity);
    assert(save(kv, "old"));
    trimmer.run();

    whileWaiting = [&] { grower.run(); };
    locksToSkip = 0;
    assert(hasSaved(kv, "old"));
    checkNothingLost(kv, id, encrypted);
}

int main() {
    char root[] = "mmkv-first-open-XXXXXX";
    assert(mkdtemp(root));
    MMKV::initializeMMKV(std::filesystem::absolute(root).string(), MMKVLogNone);
    Handler handler;
    MMKV::registerHandler(&handler);
    for (bool encrypted : {false, true}) {
#ifdef MMKV_DISABLE_CRYPT
        if (encrypted) {
            continue;
        }
#endif
        for (int lockIndex : {0, 1, 2}) {
            testNewStore(encrypted, lockIndex);
        }
        testClearedStore(encrypted);
        for (bool recover : {false, true}) {
            testDamagedStore(encrypted, recover);
        }
        testClearedDuringRepair(encrypted);
        testGrownFile(encrypted);
    }
    MMKV::onExit();
    std::filesystem::remove_all(root);
}
