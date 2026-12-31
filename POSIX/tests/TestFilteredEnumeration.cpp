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
#include <algorithm>
#include <cassert>
#include <cstdlib>
#include <ctime>
#include <dlfcn.h>
#include <filesystem>
#include <fstream>
#include <functional>
#include <sys/file.h>
#include <sys/wait.h>
#include <utility>
#include <unistd.h>

#ifdef MMKV_APPLE
using namespace mmkv;
#endif

using Keys = std::vector<std::string>;

// Link the static core so these hooks affect only this test executable.
static constexpr std::time_t startTime = 1700000000;
static std::time_t now = startTime;
extern "C" std::time_t time(std::time_t *result) noexcept(noexcept(::time(result))) {
    if (result) {
        *result = now;
    }
    return now;
}

// Commit the peer update at the writer lock boundary, or just after the
// reader's first shared interval. A continuous shared refresh/filter may
// return its earlier snapshot; two separate intervals must not mix snapshots.
static std::function<void()> pendingUpdate;
static int filterLock;

static void updatePeer() {
    auto action = std::move(pendingUpdate);
    pendingUpdate = nullptr;
    action();
}

extern "C" int flock(int fd, int operation) noexcept(noexcept(::flock(fd, operation))) {
    static const auto original = reinterpret_cast<int (*)(int, int)>(dlsym(RTLD_NEXT, "flock"));
    if (pendingUpdate && operation == LOCK_EX && filterLock == LOCK_EX) {
        updatePeer();
    }
    auto result = original(fd, operation);
    if (result == 0 && pendingUpdate && operation == LOCK_UN && filterLock == LOCK_UN) {
        updatePeer();
    }
    return result;
}

static std::string program;

static void writeFromPeer(const std::string &id, bool disableExpiry) {
    auto root = MMKV::getRootDir();
    auto child = fork();
    assert(child >= 0);
    if (child == 0) {
        execl(program.c_str(), program.c_str(), root.c_str(), id.c_str(), disableExpiry ? "disable" : "append",
              static_cast<char *>(nullptr));
        _exit(127);
    }
    int status = 0;
    assert(waitpid(child, &status, 0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

static void expectKeys(Keys actual, const Keys &expected) {
    std::sort(actual.begin(), actual.end());
    assert(actual == expected);
}

static void testEnumeration(bool readOnly, bool countFirst, bool disableExpiry) {
    const std::string id =
        "observe-" + std::to_string(readOnly) + std::to_string(countFirst) + std::to_string(disableExpiry);
    now = startTime;
    auto *kv = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS);
    assert(kv && kv->enableAutoKeyExpire());
    assert(kv->set("session value", "session", 1));
    assert(kv->set("temporary value", "due", 1));
    assert(kv->set("stable value", "stable", 0));
    if (readOnly) {
        kv->close();
        kv = MMKV::mmkvWithID(id, static_cast<MMKVMode>(MMKV_MULTI_PROCESS | MMKV_READ_ONLY));
    }
    assert(kv && kv->count() == 3);
    expectKeys(kv->allKeys(), {"due", "session", "stable"});

    filterLock = readOnly ? LOCK_UN : LOCK_EX;
    pendingUpdate = [&] {
        writeFromPeer(id, disableExpiry);
        now += 2;
    };

    const Keys expected = disableExpiry ? Keys{"peer-a", "stable"}
                                        : Keys{"peer-a", "peer-b", "session", "stable"};
    Keys earlierView;
    // The writer runs at shared unlock. A read-only call may have finished
    // filtering at the earlier time, before either deadline was reached.
    if (readOnly) {
        earlierView = {"due", "session", "stable"};
    }
    if (countFirst) {
        auto count = kv->count(true);
        assert(count == expected.size() || (!earlierView.empty() && count == earlierView.size()));
    } else {
        auto keys = kv->allKeys(true);
        std::sort(keys.begin(), keys.end());
        assert(keys == expected || (!earlierView.empty() && keys == earlierView));
    }
    assert(!pendingUpdate);
    expectKeys(kv->allKeys(true), expected);
    assert(kv->count(true) == expected.size());
    assert(kv->isExpirationEnabled() == !disableExpiry);
    kv->close();

    kv = MMKV::mmkvWithID(id, MMKV_MULTI_PROCESS);
    assert(kv);
    if (disableExpiry) {
        // The peer left two versions of peer-a. Any full writeback compacts
        // them, changing the public actualSize() even if the key set is right.
        std::ifstream input(std::filesystem::path(MMKV::getRootDir()) / "peer-size");
        size_t peerSize = 0;
        assert(input >> peerSize);
        assert(kv->actualSize() == peerSize);
    }
    if (readOnly) {
        expectKeys(kv->allKeys(), {"due", "peer-a", "peer-b", "session", "stable"});
    } else {
        expectKeys(kv->allKeys(), expected);
    }
    kv->close();
}

int main(int argc, char **argv) {
    if (argc == 4) {
        MMKV::initializeMMKV(argv[1], MMKVLogWarning);
        auto *kv = MMKV::mmkvWithID(argv[2], MMKV_MULTI_PROCESS);
        assert(kv);
        now += 2;
        const bool disableExpiry = std::string(argv[3]) == "disable";
        if (disableExpiry) {
            assert(kv->disableAutoKeyExpire());
        } else {
            assert(kv->set("renewed value", "session", 0));
        }
        assert(kv->set("initial value", "peer-a"));
        assert(kv->set("updated value", "peer-a"));
        if (disableExpiry) {
            std::ofstream output(std::filesystem::path(argv[1]) / "peer-size");
            output << kv->actualSize();
            output.close();
            assert(output);
        } else {
            assert(kv->set("second value", "peer-b"));
        }
        kv->close();
        return 0;
    }
    program = std::filesystem::absolute(argv[0]).string();
    char root[] = "mmkv-filtered-XXXXXX";
    assert(mkdtemp(root));
    MMKV::initializeMMKV(std::filesystem::absolute(root).string(), MMKVLogWarning);
    for (bool countFirst : {false, true}) {
        testEnumeration(false, countFirst, false);
        testEnumeration(true, countFirst, false);
        testEnumeration(false, countFirst, true);
    }
    MMKV::onExit();
    std::filesystem::remove_all(root);
}
