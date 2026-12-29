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
#include <csignal>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <sys/file.h>
#include <sys/sendfile.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

// Runs once, while this process waits for an exclusive file lock.
static std::function<void()> whileWaiting;
static int locksToSkip = 0;
// Runs when this process has to wait for a file lock.
static std::function<void()> whenBlocked;
extern "C" int __real_flock(int fd, int operation);
extern "C" int __wrap_flock(int fd, int operation) {
    if (whenBlocked && (operation == LOCK_EX || operation == LOCK_SH)) {
        if (__real_flock(fd, operation | LOCK_NB) == 0) {
            return 0;
        }
        whenBlocked();
    }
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

// Runs once, right before this process resizes a file.
static std::function<void()> beforeResize;
// Runs once, right after this process began to resize a file and before it has written all the zeros.
static std::function<void()> afterResize;
static void runOnce(std::function<void()> &function) {
    if (function) {
        auto callback = std::move(function);
        function = nullptr;
        callback();
    }
}

extern "C" int __real_ftruncate(int fd, off_t size);
extern "C" int __wrap_ftruncate(int fd, off_t size) {
    runOnce(beforeResize);
    auto ret = __real_ftruncate(fd, size);
    runOnce(afterResize);
    return ret;
}

// Runs once, right before this process copies a file.
static std::function<void()> beforeCopy;
extern "C" ssize_t __real_sendfile(int out, int in, off_t *offset, size_t count);
extern "C" ssize_t __wrap_sendfile(int out, int in, off_t *offset, size_t count) {
    if (beforeCopy) {
        auto callback = std::move(beforeCopy);
        beforeCopy = nullptr;
        callback();
    }
    return __real_sendfile(out, in, offset, count);
}

// As if the disk is full.
static bool failWrites = false;
extern "C" ssize_t __real_write(int fd, const void *data, size_t size);
extern "C" ssize_t __wrap_write(int fd, const void *data, size_t size) {
    if (failWrites) {
        errno = ENOSPC;
        return -1;
    }
    // the zeros make the file larger
    runOnce(beforeResize);
    auto ret = __real_write(fd, data, size);
    runOnce(afterResize);
    return ret;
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

    void start() {
        assert(write(m_pipe[1], "x", 1) == 1);
        close(m_pipe[1]);
    }

    void wait(int signal = 0) {
        int status = 0;
        assert(waitpid(m_pid, &status, 0) == m_pid);
        if (signal) {
            assert(WIFSIGNALED(status) && WTERMSIG(status) == signal);
        } else {
            assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
        }
    }

    void run() {
        start();
        wait();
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

// Two processes open a new store. The first one has to wait for the meta file, or the first load.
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

// This process needs more space while another one resizes the file for its larger expectedCapacity.
static void testBothGrowFile(bool encrypted, size_t capacity, bool openerFirst) {
    const auto id = "both-grow-" + std::to_string(encrypted) + std::to_string(capacity) + std::to_string(openerFirst);
    const std::string big(100 * 1024, 'x');
    int link[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, link) == 0);
    char byte;
    Process opener([&] {
        close(link[0]);
        const auto tellOther = [&] { assert(send(link[1], "x", 1, 0) == 1); };
        beforeResize = [&] {
            tellOther();
            assert(read(link[1], &byte, 1) == 1);
        };
        whenBlocked = tellOther;
        return hasSaved(openStore(id, encrypted, false, capacity), "old");
    });
    close(link[1]);
    auto *kv = openStore(id, encrypted);
    assert(save(kv, "old"));
    // the other process is about to resize the file, or has to wait for this one
    const auto startOpener = [&] {
        opener.start();
        assert(read(link[0], &byte, 1) == 1);
    };
    if (openerFirst) {
        startOpener();
    } else {
        beforeResize = startOpener;
    }

    // the other process goes on once the keys are saved, or once this one has to wait for it
    const auto goOn = [&] { send(link[0], "x", 1, MSG_NOSIGNAL); };
    whenBlocked = goOn;
    assert(kv->set(big, "big") && save(kv, "other"));
    assert(!beforeResize);
    whenBlocked = nullptr;
    goOn();
    opener.wait();
    close(link[0]);

    checkNothingLost(kv, id, encrypted);
    kv = openStore(id, encrypted);
    std::string value;
    assert(hasSaved(kv, "old") && kv->getString("big", value) && value == big);
    kv->close();
}

// Another process has made the file larger. Cutting it fails on Windows while that process has it open.
static void testLargerFileStays(bool encrypted) {
    constexpr size_t capacity = 1024 * 1024;
    const auto id = "larger-" + std::to_string(encrypted);
    Process opener([&] { return hasSaved(openStore(id, encrypted, false, capacity), "old"); });
    auto *kv = openStore(id, encrypted);
    assert(save(kv, "old"));
    opener.run();
    assert(kv->set(std::string(100 * 1024, 'x'), "big") && hasSaved(kv, "old"));
    assert(std::filesystem::file_size(MMKV::getRootDir() + "/" + id) == capacity);
    kv->close();
}

// The disk is full while this process needs more space. Another process still uses the larger file.
static void testDiskFull(bool encrypted) {
    constexpr size_t capacity = 1024 * 1024;
    const auto id = "disk-full-" + std::to_string(encrypted);
    Process opener([&] { return hasSaved(openStore(id, encrypted, false, capacity), "old"); });
    auto *kv = openStore(id, encrypted);
    assert(save(kv, "old"));
    opener.run();
    failWrites = true;
    assert(!kv->set(std::string(2 * capacity, 'x'), "big"));
    assert(std::filesystem::file_size(MMKV::getRootDir() + "/" + id) == capacity);
    // the file is large enough for this already
    assert(kv->set(std::string(100 * 1024, 'x'), "big") && hasSaved(kv, "old"));
    failWrites = false;
    kv->close();
}

// Another process gets killed while it makes the file larger. The file must not be larger than what has been written.
static void testKilledDuringResize(bool encrypted) {
    constexpr size_t capacity = 1024 * 1024;
    const auto id = "killed-" + std::to_string(encrypted);
    const auto path = MMKV::getRootDir() + "/" + id;
    Process opener([&] {
        afterResize = [] { raise(SIGKILL); };
        openStore(id, encrypted, false, capacity);
        return false;
    });
    auto *kv = openStore(id, encrypted);
    assert(save(kv, "old"));
    const auto oldSize = std::filesystem::file_size(path);
    opener.start();
    opener.wait(SIGKILL);
    const auto newSize = std::filesystem::file_size(path);
    assert(newSize > oldSize && newSize < capacity);
    kv->close();

    kv = openStore(id, encrypted, false, capacity);
    assert(std::filesystem::file_size(path) == capacity && hasSaved(kv, "old") && save(kv, "other"));
    checkNothingLost(kv, id, encrypted);
}

// This process opened a large file and saves its first keys while another one resizes the file, which got smaller meanwhile.
static void testSavedDuringResize(bool encrypted) {
    const auto id = "saved-during-resize-" + std::to_string(encrypted);
    const std::string big(100 * 1024, 'x');
    int link[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, link) == 0);
    char byte;
    Process creator([&] { return save(openStore(id, encrypted, false, 1024 * 1024), "old"); });
    Process trimmer([&] {
        openStore(id, encrypted)->trim();
        return true;
    });
    Process opener([&] {
        close(link[0]);
        afterResize = [&] {
            assert(write(link[1], "x", 1) == 1);
            assert(read(link[1], &byte, 1) == 1);
        };
        return hasSaved(openStore(id, encrypted, false, 1024 * 1024), "old") && !afterResize;
    });
    close(link[1]);
    creator.run();
    auto *kv = openStore(id, encrypted, false, 1024 * 1024);
    trimmer.run();
    opener.start();
    assert(read(link[0], &byte, 1) == 1);

    // the other process goes on once the keys are saved, or once this one has to wait for it
    const auto goOn = [&] { send(link[0], "x", 1, MSG_NOSIGNAL); };
    whenBlocked = goOn;
    assert(kv->set(big, "big") && save(kv, "other"));
    whenBlocked = nullptr;
    goOn();
    opener.wait();
    close(link[0]);

    checkNothingLost(kv, id, encrypted);
    kv = openStore(id, encrypted);
    std::string value;
    assert(hasSaved(kv, "old") && kv->getString("big", value) && value == big);
    kv->close();
}

// This process restores the store while another one resizes the file.
static void testRestoreDuringOpen(bool encrypted, bool isOpen, bool openerFirst) {
    const auto id = "restore-" + std::to_string(encrypted) + std::to_string(isOpen) + std::to_string(openerFirst);
    const auto backupDir = MMKV::getRootDir() + "-backup";
    const std::string big(100 * 1024, 'x');
    auto *kv = openStore(id, encrypted);
    assert(kv->set(big, "big") && save(kv, "other"));
    assert(MMKV::backupOneToDirectory(id, backupDir));
    kv->close();
    assert(MMKV::removeStorage(id));

    int link[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, link) == 0);
    char byte;
    Process opener([&] {
        close(link[0]);
        const auto tellOther = [&] { assert(send(link[1], "x", 1, 0) == 1); };
        beforeResize = [&] {
            tellOther();
            assert(read(link[1], &byte, 1) == 1);
        };
        whenBlocked = tellOther;
        openStore(id, encrypted, false, isOpen ? 1024 * 1024 : 0)->count();
        return true;
    });
    close(link[1]);
    if (isOpen) {
        assert(save(openStore(id, encrypted), "old"));
    }
    // the other process is about to resize the file, or has to wait for this one
    const auto startOpener = [&] {
        opener.start();
        assert(read(link[0], &byte, 1) == 1);
    };
    if (openerFirst) {
        startOpener();
    } else {
        beforeCopy = startOpener;
    }

    // the other process goes on once the store is restored, or once this one has to wait for it
    const auto goOn = [&] { send(link[0], "x", 1, MSG_NOSIGNAL); };
    whenBlocked = goOn;
    assert(MMKV::restoreOneFromDirectory(id, backupDir));
    assert(!beforeCopy);
    whenBlocked = nullptr;
    goOn();
    opener.wait();
    close(link[0]);

    kv = openStore(id, encrypted);
    checkNothingLost(kv, id, encrypted);
    kv = openStore(id, encrypted);
    std::string value;
    assert(kv->getString("big", value) && value == big);
    kv->close();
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
        // 1 is the data file, no one can save while this process waits for that
        for (int lockIndex : {0, 2}) {
            testNewStore(encrypted, lockIndex);
        }
        testClearedStore(encrypted);
        for (bool recover : {false, true}) {
            testDamagedStore(encrypted, recover);
        }
        testClearedDuringRepair(encrypted);
        testGrownFile(encrypted);
        testSavedDuringResize(encrypted);
        testLargerFileStays(encrypted);
        testDiskFull(encrypted);
        testKilledDuringResize(encrypted);
        // less and more than this process needs
        for (size_t capacity : {64 * 1024, 1024 * 1024}) {
            for (bool openerFirst : {true, false}) {
                testBothGrowFile(encrypted, capacity, openerFirst);
            }
        }
        for (bool isOpen : {false, true}) {
            for (bool openerFirst : {true, false}) {
                testRestoreDuringOpen(encrypted, isOpen, openerFirst);
            }
        }
    }
    MMKV::onExit();
    std::filesystem::remove_all(root);
    std::filesystem::remove_all(std::string(root) + "-backup");
}
