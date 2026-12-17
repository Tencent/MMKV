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
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <unistd.h>

namespace fs = std::filesystem;

int main() {
    char directory[] = "mmkv-namespace-XXXXXX";
    assert(mkdtemp(directory));
    const auto root = fs::absolute(directory);
    const auto cold = root.string();
    const auto named = (root / "named").string();
    const auto global = (root / "default").string();
    const auto backup = (root / "backup").string();
    const std::string id = "same-id";

    // Even same-directory shortcuts must respect initialization.
    std::ofstream(root / id) << "untouched";
    assert(!MMKV::isFileValid(id, &cold));
    assert(!MMKV::checkExist(id, &cold));
    assert(!MMKV::backupOneToDirectory(id, cold, &cold));
    assert(MMKV::backupAllToDirectory(cold, &cold) == 0);
    assert(!MMKV::restoreOneFromDirectory(id, cold, &cold));
    assert(MMKV::restoreAllFromDirectory(cold, &cold) == 0);
    assert(!MMKV::backupOneToDirectory(id, backup, &cold));
    assert(MMKV::backupAllToDirectory(backup, &cold) == 0);
    assert(!MMKV::restoreOneFromDirectory(id, cold, &named));
    assert(MMKV::restoreAllFromDirectory(cold, &named) == 0);
    assert(!fs::exists(backup) && !fs::exists(named));
    assert(!MMKV::removeStorage(id, &cold));
    assert(fs::exists(root / id));
    assert(!MMKV::mmkvWithID(id, MMKV_SINGLE_PROCESS, nullptr, &cold));
    assert(!MMKV::isFileValid(id));
    auto ns = MMKV::nameSpace(named);
    auto kv = ns.mmkvWithID(id);
    assert(kv && kv->set(true, "named"));
    kv->sync(MMKV_SYNC);
    assert(ns.isFileValid(id) && MMKV::isFileValid(id, &named));

    // Minimal initialization for a named store doesn't establish a default root.
    assert(!MMKV::isFileValid(id));
    assert(!MMKV::checkExist(id));
    assert(!MMKV::removeStorage(id));
    assert(!MMKV::mmkvWithID(id));
    assert(!MMKV::backupOneToDirectory(id, backup));
    assert(MMKV::backupAllToDirectory(backup) == 0);
    assert(!fs::exists(backup));
    assert(!MMKV::restoreOneFromDirectory(id, named));
    assert(MMKV::restoreAllFromDirectory(named) == 0);
    auto unavailable = MMKV::defaultNameSpace();
    assert(unavailable.getRootDir().empty());
    assert(!unavailable.mmkvWithID(id));
    assert(!unavailable.isFileValid(id));
    assert(ns.checkExist(id) && kv->getBool("named"));

    // Named backups and restores work before a default root is configured.
    assert(ns.backupOneToDirectory(id, backup));
    assert(kv->set(false, "named"));
    assert(ns.restoreOneFromDirectory(id, backup) && kv->getBool("named"));
    assert(ns.backupAllToDirectory(backup) == 1);
    assert(kv->set(false, "named"));
    assert(ns.restoreAllFromDirectory(backup) == 1 && kv->getBool("named"));

    // A removed working directory makes relative paths unresolvable. Allow a retry.
    const auto cwd = fs::current_path();
    const auto transient = root / "transient";
    assert(fs::create_directory(transient));
    fs::current_path(transient);
    assert(fs::remove(transient));
    const auto relative = (fs::path(directory) / "relative").string();
    assert(MMKV::nameSpace(relative).getRootDir().empty());
    assert(!MMKV::isFileValid(id, &relative));
    assert(!ns.backupOneToDirectory(id, relative));
    MMKV::initializeMMKV(relative);
    assert(MMKV::getRootDir().empty());
    fs::current_path(cwd);
    assert(MMKV::nameSpace(relative).getRootDir() == fs::weakly_canonical(root / "relative"));

    const std::string empty;
    MMKV::initializeMMKV(empty);
    assert(MMKV::getRootDir().empty() && !MMKV::mmkvWithID(id));
    MMKV::initializeMMKV(global);
    assert(!MMKV::checkExist(id));
    auto other = MMKV::mmkvWithID(id);
    assert(other && other != kv && other->set(true, "default"));
    other->sync(MMKV_SYNC);
    assert(MMKV::isFileValid(id) && MMKV::defaultNameSpace().checkExist(id));
    assert(!other->containsKey("named") && !kv->containsKey("default"));
    assert(MMKV::backupOneToDirectory(id, backup));
    assert(other->set(false, "default"));
    assert(MMKV::restoreOneFromDirectory(id, backup) && other->getBool("default"));

    // An unavailable namespace must never silently switch to the new default.
    assert(!unavailable.removeStorage(id));
    assert(!MMKV::nameSpace(empty).mmkvWithID(id));
    assert(!MMKV::isFileValid(id, &empty));
    assert(!MMKV::removeStorage(id, &empty));
    assert(MMKV::checkExist(id));
    other->close();
    assert(MMKV::removeStorage(id));
    assert(ns.isFileValid(id) && ns.checkExist(id));
    kv->close();
    assert(ns.removeStorage(id));
    fs::remove_all(root);
}
