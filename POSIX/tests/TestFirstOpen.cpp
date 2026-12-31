// Copyright (C) 2026 THL A29 Limited, a Tencent company.
// SPDX-License-Identifier: BSD-3-Clause

#include <MMKV/MMKV.h>
#include "MMKVMetaInfo.hpp"
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

namespace fs = std::filesystem;
using mmkv::MMKVMetaInfo;

static void check(bool ok, const char *expression, int line) {
    if (!ok) {
        std::fprintf(stderr, "line %d: %s\n", line, expression);
        std::exit(1);
    }
}
#define CHECK(expr) check(static_cast<bool>(expr), #expr, __LINE__)

// Link the static core so this hook can interrupt a zero-fill partway through.
enum class WriteFault { None, Exit, Fail };
static WriteFault writeFault = WriteFault::None;
static int writesBeforeFault = 0;

extern "C" ssize_t write(int fd, const void *data, size_t size) {
    static const auto original = reinterpret_cast<ssize_t (*)(int, const void *, size_t)>(dlsym(RTLD_NEXT, "write"));
    if (writeFault != WriteFault::None && writesBeforeFault-- == 0) {
        if (writeFault == WriteFault::Exit) {
            _exit(0);
        }
        writeFault = WriteFault::None;
        errno = ENOSPC;
        return -1;
    }
    return original(fd, data, size);
}

static int exclusiveLocks = 0;
static std::function<void()> onExclusiveLock;

extern "C" int flock(int fd, int operation) noexcept(noexcept(::flock(fd, operation))) {
    static const auto original = reinterpret_cast<int (*)(int, int)>(dlsym(RTLD_NEXT, "flock"));
    if ((operation & LOCK_EX) != 0) {
        ++exclusiveLocks;
        if (onExclusiveLock) {
            auto callback = std::move(onExclusiveLock);
            onExclusiveLock = nullptr;
            callback();
        }
    }
    return original(fd, operation);
}

// Fail the disk check of one file until recovery deletes it.
static std::string damagedPath;
static std::function<void()> onDamagedFileDeleted;

extern "C" ssize_t read(int fd, void *data, size_t size) {
    static const auto original = reinterpret_cast<ssize_t (*)(int, void *, size_t)>(dlsym(RTLD_NEXT, "read"));
    struct stat file {}, damaged {};
    if (!damagedPath.empty() && fstat(fd, &file) == 0 && stat(damagedPath.c_str(), &damaged) == 0 &&
        file.st_dev == damaged.st_dev && file.st_ino == damaged.st_ino) {
        errno = EIO;
        return -1;
    }
    return original(fd, data, size);
}

extern "C" int unlink(const char *path) noexcept(noexcept(::unlink(path))) {
    static const auto original = reinterpret_cast<int (*)(const char *)>(dlsym(RTLD_NEXT, "unlink"));
    if (!damagedPath.empty() && damagedPath == path) {
        damagedPath.clear();
        onDamagedFileDeleted();
    }
    return original(path);
}

// A separate open file description conflicts with any lock MMKV really holds.
static bool isExclusivelyLocked(const fs::path &crcPath) {
    const int fd = open(crcPath.c_str(), O_RDWR);
    CHECK(fd >= 0);
    const bool locked = flock(fd, LOCK_SH | LOCK_NB) != 0;
    close(fd);
    return locked;
}

static MMKVMetaInfo readMetaInfo(const fs::path &crcPath) {
    MMKVMetaInfo info;
    std::ifstream input(crcPath, std::ios::binary);
    CHECK(input.read(reinterpret_cast<char *>(&info), sizeof(info)));
    return info;
}

static void writeMetaInfo(const fs::path &crcPath, const MMKVMetaInfo &info) {
    std::fstream output(crcPath, std::ios::binary | std::ios::in | std::ios::out);
    CHECK(output.write(reinterpret_cast<const char *>(&info), sizeof(info)));
    output.flush();
    CHECK(output.good());
}

static void testFirstOpenAndGrow(const fs::path &root, size_t pageSize, const std::string *key) {
    const std::string id = key ? "encrypted" : "plain";
    const std::string growID = id + "-grow";
    const size_t capacity = 64 * pageSize;
    const auto openStore = [&](const std::string &name, size_t requested = 0) {
        auto *kv = MMKV::mmkvWithID(name, MMKV_MULTI_PROCESS, key, nullptr, requested);
        CHECK(kv);
        return kv;
    };

    int sockets[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, sockets) == 0);
    const pid_t child = fork();
    CHECK(child >= 0);
    const bool peer = child == 0;
    const int fd = sockets[peer ? 1 : 0];
    close(sockets[peer ? 0 : 1]);

    char signal = 'r';
    const auto rendezvous = [&] {
        CHECK(write(fd, &signal, 1) == 1);
        CHECK(read(fd, &signal, 1) == 1);
    };
    rendezvous();
    auto *kv = openStore(id, peer ? capacity : 0);
    rendezvous(); // Both first-open handles are live before either process saves.
    CHECK(kv->set(true, peer ? "peer" : "owner"));
    kv->sync();
    kv->close();

    if (peer) {
        CHECK(read(fd, &signal, 1) == 1);
        kv = openStore(growID, capacity);
        CHECK(kv->getBool("seed"));
        kv->close();
        _exit(0);
    }

    // Keep this handle open across the peer's capacity request.
    auto *owner = openStore(growID);
    CHECK(owner->set(true, "seed"));
    const std::string payload(fs::file_size(root / growID) + pageSize, 'v');
    CHECK(payload.size() < capacity);
    CHECK(write(fd, &signal, 1) == 1);
    close(fd);
    int status = 0;
    CHECK(waitpid(child, &status, 0) == child);
    CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 0);

    const auto reserved = fs::file_size(root / growID);
    CHECK(reserved >= capacity);
    CHECK(owner->set(payload, "payload"));
    owner->sync();
    owner->close();
    CHECK(fs::file_size(root / growID) >= reserved);

    kv = openStore(growID);
    std::string saved;
    CHECK(kv->getBool("seed"));
    CHECK(kv->getString("payload", saved) && saved == payload);
    kv->close();

    CHECK(fs::file_size(root / id) >= capacity);
    kv = openStore(id);
    CHECK(kv->getBool("owner"));
    CHECK(kv->getBool("peer"));
    kv->close();
}

// Peers trust the file size, so an interrupted growth must not publish space it has not filled.
static void testInterruptedGrowth(const fs::path &root, size_t pageSize, const std::string *key, bool onOpen,
                                  WriteFault fault) {
    const std::string id = std::string(key ? "encrypted" : "plain") + (onOpen ? "-open" : "-save") +
                           (fault == WriteFault::Exit ? "-exit" : "-fail");
    const size_t capacity = 64 * pageSize;
    const std::string payload(capacity, 'v');
    const auto openStore = [&](size_t requested = 0) {
        auto *kv = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key, nullptr, requested);
        CHECK(kv);
        return kv;
    };
    auto *kv = openStore();
    CHECK(kv->set(true, "seed"));
    kv->close();
    const auto originalSize = fs::file_size(root / id);
    CHECK(originalSize < capacity);

    const pid_t child = fork();
    CHECK(child >= 0);
    if (child == 0) {
        if (!onOpen) {
            kv = openStore();
            CHECK(kv->getBool("seed"));
        }
        writesBeforeFault = 1;
        writeFault = fault;
        if (onOpen) {
            kv = openStore(capacity);
        } else {
            CHECK(!kv->set(payload, "payload"));
        }
        CHECK(fault == WriteFault::Fail && writeFault == WriteFault::None);
        CHECK(fs::file_size(root / id) == originalSize);
        CHECK(kv->getBool("seed"));
        _exit(0);
    }
    int status = 0;
    CHECK(waitpid(child, &status, 0) == child);
    CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 0);
    if (fault == WriteFault::Exit) {
        const auto partialSize = fs::file_size(root / id);
        CHECK(partialSize > originalSize && partialSize < capacity);
    }

    kv = openStore(capacity);
    std::string saved;
    CHECK(kv->getBool("seed"));
    CHECK(kv->set(payload, "payload"));
    CHECK(kv->getString("payload", saved) && saved == payload);
    kv->close();
    CHECK(fs::file_size(root / id) >= capacity);
}

static void testEmptyLoadAndMetaRepair(const fs::path &root, const std::string *key) {
    const std::string id = std::string(key ? "encrypted" : "plain") + "-empty-meta";
    const auto crcPath = root / (id + ".crc");
    const auto openStore = [&] {
        auto *kv = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
        CHECK(kv);
        return kv;
    };

    auto *kv = openStore();
    CHECK(kv->count() == 0);
    kv->sync(MMKV_SYNC);
    kv->close();

    // Reading an already-initialized empty store must stay on the shared lock.
    exclusiveLocks = 0;
    onExclusiveLock = nullptr;
    kv = openStore();
    CHECK(kv->count() == 0);
    CHECK(!kv->containsKey("missing"));
    CHECK(exclusiveLocks == 0);
    kv->close();

    const auto baseline = readMetaInfo(crcPath);
    for (uint32_t badVersion : {mmkv::MMKVVersionHolder, mmkv::MMKVVersionActualSize}) {
        MMKVMetaInfo corrupted = baseline;
        corrupted.m_version = badVersion;
        corrupted.m_flags = 1;
        writeMetaInfo(crcPath, corrupted);

        bool checkedBeforeLock = false;
        exclusiveLocks = 0;
        onExclusiveLock = [&] {
            const auto onDisk = readMetaInfo(crcPath);
            CHECK(std::memcmp(&onDisk, &corrupted, sizeof(onDisk)) == 0);
            checkedBeforeLock = true;
        };
        kv = openStore();
        CHECK(kv->count() == 0);
        CHECK(checkedBeforeLock);
        CHECK(exclusiveLocks > 0);
        kv->close();

        const auto repaired = readMetaInfo(crcPath);
        CHECK(repaired.m_version < mmkv::MMKVVersionHolder);
        CHECK(repaired.m_flags == 0);
    }
}

class LoadHandler : public mmkv::MMKVHandler {
public:
    std::function<void()> onLoaded;

    void onMMKVContentLoadSuccessfully(const std::string &) override {
        if (onLoaded) {
            onLoaded();
        }
    }
};

static void testDiskErrorRecovery(const fs::path &root, const std::string *key, bool damageMeta, bool writeFirst) {
    const std::string id = std::string(key ? "encrypted" : "plain") + (damageMeta ? "-bad-meta" : "-bad-data") +
                           (writeFirst ? "-write" : "-read");
    const auto crcPath = root / (id + ".crc");
    const auto openStore = [&] {
        auto *kv = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS, key);
        CHECK(kv);
        return kv;
    };
    auto *kv = openStore();
    CHECK(kv->set(true, "seed"));
    kv->close();

    kv = openStore();
    bool deleted = false, loaded = false;
    int occupiedFD = -1;
    onDamagedFileDeleted = [&] {
        // The lock lives on the meta file, so only the data file can be deleted under it.
        CHECK(damageMeta || isExclusivelyLocked(crcPath));
        if (damageMeta) {
            // Claim the just-closed fd so reloadFromFile() opens the replacement on a new fd.
            occupiedFD = open("/dev/null", O_RDONLY);
            CHECK(occupiedFD >= 0);
        }
        deleted = true;
    };
    LoadHandler handler;
    handler.onLoaded = [&] {
        CHECK(deleted && isExclusivelyLocked(crcPath));
        loaded = true;
    };
    MMKV::registerHandler(&handler);
    damagedPath = damageMeta ? crcPath.string() : (root / id).string();
    if (writeFirst) {
        CHECK(kv->set(true, "fresh"));
    } else {
        kv->count();
    }
    CHECK(deleted && loaded);
    MMKV::unRegisterHandler();
    onDamagedFileDeleted = nullptr;

    CHECK(!isExclusivelyLocked(crcPath));
    if (occupiedFD >= 0) {
        close(occupiedFD);
    }
    if (!writeFirst) {
        CHECK(kv->set(true, "fresh"));
    }
    kv->close();
    kv = openStore();
    CHECK(kv->getBool("fresh"));
    kv->close();
}

int main() {
    const long pageSize = sysconf(_SC_PAGESIZE);
    CHECK(pageSize > 0);
    char directory[] = "mmkv-first-open-XXXXXX";
    CHECK(mkdtemp(directory));
    const auto root = fs::canonical(directory); // The unlink hook compares full paths.
    MMKV::initializeMMKV(root.string());
    const auto testAll = [&](const std::string *key) {
        testFirstOpenAndGrow(root, pageSize, key);
        for (bool onOpen : {true, false}) {
            for (auto fault : {WriteFault::Exit, WriteFault::Fail}) {
                testInterruptedGrowth(root, pageSize, key, onOpen, fault);
            }
        }
        testEmptyLoadAndMetaRepair(root, key);
        for (bool damageMeta : {true, false}) {
            for (bool writeFirst : {false, true}) {
                testDiskErrorRecovery(root, key, damageMeta, writeFirst);
            }
        }
    };
    testAll(nullptr);
#ifndef MMKV_DISABLE_CRYPT
    const std::string key = "first-open-test";
    testAll(&key);
#endif
    fs::remove_all(root);
}
