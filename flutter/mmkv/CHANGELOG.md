# MMKV for Flutter Change Log
## v2.5.0 / 2026-12-17
* Raised the minimum deployment targets to iOS 15.0 and macOS 12.0.
* If your app also depends on native MMKV, upgrade it to v2.5.0. Opening a store requires the updated native API even when IV rotation is disabled.
* Set `rotateIVOnFirstWrite: true` to reduce the risk of reusing an initialization vector (IV) after restoring an encrypted snapshot. This option is off by default. It rewrites the entire store with a fresh IV on the first write after each load.
* AES-CFB encryption protects confidentiality. IV rotation does not prevent file tampering or rollback.
* Backups and restores now skip copies when both paths refer to the same file, preventing data loss.
* Added `getExpireTimeForKey(key)` on all platforms. It returns the stored expiration time in Unix seconds without removing expired entries. It returns `0` for missing or non-expiring keys or when expiration is disabled.
* `allNonExpiredKeys` and `countNonExpiredKeys` now consistently exclude expired keys.
* Encoding a value in a read-only store now returns `false` and leaves the existing value intact.

## v2.4.3 / 2026-10-16
* Keep up with MMKV native libraries v2.4.3, including encryption, expiration, import, and file-recovery fixes.
* Android: Prevent a plugin detach crash when the native library is unavailable for the device ABI ([#1687](https://github.com/tencent/mmkv/pull/1687)).
* HarmonyOS NEXT: Validate ArrayBuffer slice bounds and typed-array alignment.

## v2.4.2 / 2026-08-21
* Keep up with MMKV native libraries v2.4.2 and their hotfix/data-safety fixes.
* **Fix:** Corrected the one-year expiration constant.
* **Fix:** Fixed Swift Package Manager linkage and Dart FFI symbol export on iOS/macOS ([#1676](https://github.com/tencent/mmkv/issues/1676)).

## v2.4.1 / 2026-07-30
* Keep up with MMKV native libraries v2.4.1 and their maintenance/data-safety fixes.
* **Feature:** Added Swift Package Manager support for iOS and macOS while retaining CocoaPods as a fallback.
* **Fix:** Improved MMKV instance lifecycle handling and clarified destructive `close()` semantics.
* **Build:** Updated the Android example/plugin tooling to Gradle 8.14.3, Android Gradle Plugin 8.13.1, Kotlin 2.2.20, and compile SDK 36.

## v2.4.0 / 2026-03-18
* **Feature:** Refactored the callback system into a unified `MMKVHandler` interface. Added `onMMKVContentLoadSuccessfully` callback.
* **Feature:** Added `MMKVConfig` for all-in-one instance configuration.
* **Feature:** Added `defaultMMKV(config)` for creating the default instance with full configuration.
* **Fix:** Robust check on encryption mode.
* Android: Fix `fcntl()` OFD lock failure on ashmem.
* iOS: Fixed a memory leak on getting `NameSpace` instance.

## v2.3.0 / 2025-12-03
This release is a **breaking change** and introduces **AES-256 encryption** for enhanced security.
* **Feature:** Added **AES-256 encryption** functionality. To upgrade an existing encrypted MMKV instance to AES-256, first load it using the old key. Then, call the `reKey()` method with the new key and set the `aes256` parameter to `true`, e.g., `reKey(newKey, aes256: true)`. After this, you should use the new key for all future loads of this instance.
* **Fix:** Resolved a crash that occurred when loading an empty file in `ReadOnly` mode.
* **Fix:** Added protection against the `weakly_canonical()` exception caused by an invalid file path.
* **Fix:** Fixed an issue where the file size could change during multi-process loading.
* **Fix:** Corrected a bug where a single key could be overridden incorrectly when upgrading from a v1.1.x version.

## v2.2.4 / 2025-09-25
This is a hotfix release mainly for iOS/macOS CocoaPods users.

* Improve the performance of MMBuffer a little bit in some cases.
* iOS/macOS: Make MMKV and MMKVCore podspec define modules.

## v2.2.3 / 2025-08-20
This is a feature release that brings **full desktop support to Flutter**.
* **Added Full Desktop Support**: MMKV for Flutter now officially supports **Windows**, **macOS**, and **Linux**.
* **Example App**: The example application has been updated to run on all new desktop platforms.

## v2.2.2 / 2025-05-08
This is a hot fix version mainly **for Android platforms**. It’s highly recommended for v2.2.0~v2.2.1 users.
* Improve file lock consistency for Mayfly FD MMKV instances.
* Fix a potential Android ANR on multi-process mode MMKV init/creation.

## v2.2.1 / 2025-4-25
* Add `importFrom()`.
* Fix Android initialize bug.

## v2.2.0 / 2025-04-24
* Add `checkExist()`.
* Add `isFileValid()`.
* Add `groupPath()` for iOS.
* Reduce file descriptor usage by a half and more.
* Improve multi-process access efficiency by about 20%.
* Fix `checkContentChangedByOuterProcess()` not working bug.

## v2.1.1 / 2025-03-06
This is a **critical hotfix** for v2.1.0. It's highly recommended to upgrade as soon as possible.
* Fix a bug that MMKV instance from non-namespace fails to create.

## v2.1.0 / 2025-02-18
* **Breaking change**: Migrate legacy MMKV in a custom directory to normal MMKV. Historically Android/OHOS mistakenly use mmapKey as mmapID, which will be problematic with the `NameSpace` feature. Starting from v2.1.0, MMKV will try to migrate them back to normal when possible.  
  It's highly recommended that you **upgrade to v2.0.2 first** with **forward support** of normal MMKV in a custom directory.
* Improve inter-process locking by using `F_OFD_SETLK` instead of `F_SETLK` in Android/OHOS.
* Improve directory creation on `ReadOnly` mode.
* Add protection from bad disk records of MMKV files.
* Fix FileLock not being unlocked on destruction.

## v2.0.2 / 2024-12-27
* Add version limitation of < v2.1.0 on MMKV platform plugins.

## v2.0.1 / 2024-10-25
* Fix breaking changes on platform interface package.

## v1.3.10 / 2024-10-25
* Rollback some breaking changes on platform interface package.

## v2.0.0 / 2024-10-21
* Support read-only mode.
* Add add log/error/content-change callback for Flutter & ArtTS
* Bump Android minSdkVersion to 23.
* Drop 32-bit arch support.

## v1.3.9 / 2024-07-26
This will be **the last LTS release of MMKV for Flutter**.
* Modify the dependency of native lib in a way that no Dart package update is needed for any LTS release in the future.
* Fix a data corruption bug on an encrypted MMKV with only one key value stored.
* Make encryption more resilient from brute force cracking.
* Fix a bug that pthread_mutex is not being destroyed correctly.
* Android: Use an alternative way to get the process name to avoid potential App review issues.
* Android: Upgrade to NDK 26.3.11579264.

## v1.3.8 / 2024-07-12
* Add support for **HarmonyOS NEXT**.

## v1.3.7 / 2024-07-08
**Sync with Latest Android Native Binary:**

This Long Term Support (LTS) release primarily reintroduces support for the ARMv7 architecture and lowers the minimum SDK version requirement to 21. Please note that only critical bug fixes will be applied to the 1.3.x series. New features will be introduced in version 2.0 and later, which will discontinue support for 32-bit architectures and raise the minimum SDK version requirement to 23.

## v1.3.6 / 2024-07-05
* Android: MMKV will try to load libmmkv.so before Dart code, to reduce the error of loading library in Android.
* Android: Use the latest ashmem API if possible.
* Android: Use the latest API to get the device API level.

## v1.3.5 / 2024-04-24
* Migrate to federated plugins to avoid the iOS rename headache. From now on, no more renaming from `mmkv` to `mmkvflutter` is needed.
* Bump iOS Deployment Target to iOS 12.
* Bump Android minSdkVersion to 23.

## v1.3.4 / 2024-03-15
* Make `trim()` more robust in multi-process mode.

## v1.3.3 / 2024-01-25
* Add `removeStorage()` static method to safely delete underlying files of an MMKV instance.
* Add protection from a potential crash of a multi-process MMKV loading due to the MMKV file not being valid.
* Add back the lazy load feature. It was first introduced in v1.2.16. But it was rollbacked in v1.3.0 of potential ANR & file corruption. Now it's clear that the bug was caused by something else, it's time to bring it back.
* **Optimize loading speed** by using shared inter-process lock unless there's a need to truncate the file size, which is rare.
* Make these two lately added features **more robust**: customizing the initial file size & optimizing write speed when there's only one key inside MMKV.
* On the Xcode 15 build, an App will crash on iOS 14 and below. Previously we have recommended some workarounds (check the v1.3.2 release note for details). Now you can use Xcode 15.1 to fix this issue.

## v1.3.2 / 2023-11-20
Among most of the features added in this version, the credit goes to @kaitian521.

* Add the feature of customizing the **initial file size** of an MMKV instance.
* **Optimize write speed** when there's only one key inside MMKV, the new key is the same as the old one, and MMKV is in `SINGLE_PROCESS_MODE`.
* **Optimize write speed** by overriding from the beginning of the file instead of append in the back, when there's zero key inside MMKV, and MMKV is in `SINGLE_PROCESS_MODE`.
* Add the feature of `clearAll()` with keeping file disk space unchanged, **reducing the need to expand file size** on later insert & update operations. This feature is off by default, you will have to call it with relative params or newly added methods. 
* Add the feature of **comparing values before setting/encoding** on the same key.
* Fix a potential bug that the MMKV file will be invalid state after a successful expansion but a failure `zeroFill()`, will lead to a crash.
* Fix a potential crash due to other module/static lib turn-off **RTTI**, which will cause MMKV to fail to catch `std::exception`.
* Fix several potential crash due to the MMKV file not being valid.
* Android: Use the `-O2` optimization level by default, which will **reduce native lib size** and improve read/write speed a little bit.
* Android: Experimantal use `@fastNative` annotation on `enableCompareBeforeCompare()` to speed up JNI call.
* Turn-off mlock() protection in background on iOS 13+. We have **verified it on WeChat** that the protection is no longer needed from at least iOS 13. Maybe iOS 12 or older is also not needed, but we don't have the chance to verify that because WeChat no longer supports iOS 12.

#### Known Issue
* On Xcode 15 build, App will crash on iOS 14 and below. The bug is introduced by Apple's new linker. The official solutions provided by Apple are either:
  * Drop the support of iOS 14.
  * Add `-Wl,-weak_reference_mismatches,weak` or `-Wl,-ld_classic` options to the `OTHER_LDFLAGS` build setting of Xcode 15. Note that these options are **not recognized** by older versions of Xcode.
  * Use older versions of Xcode, or **wait for Xcode 15.2**.

## v1.3.1 / 2023-8-11
This is a hotfix version. It's **highly recommended** that v1.2.16 & v1.3.0 users upgrade as soon as possible.
* Fix a critical bug that might cause multi-process MMKV corrupt. This bug was introduced in v1.2.16.
* Add the ability to filter expired keys on `count()` & `allKeys()` methods when auto key expiration is turn on.
* Reduce the `msync()` call on newly created MMKV instances.

## v1.3.0 / 2023-06-14
* Add auto key expiration feature. Note that this is a breaking change, once upgrade to auto expiration, the MMKV file is not valid for older versions of MMKV (v1.2.16 and below) to correctly operate.
* Roll back the lazy load optimization due to reported ANR issues. It was introduced in v1.2.16.
* The version is now the same as the MMKV native library.
* Starting from v1.3.0, Flutter for Android will use `com.tencent:mmkv`. Previously it's `com.tencent:mmkv-static`. It's the same as `com.tencent:mmkv` starting from v1.2.11.

## v1.2.17 / 2023-04-20
* Optimization: The actual file content is lazy loaded now, saving time on MMKV instance creation, and avoiding lock waiting when a lot of instances are created at the same time.
* Fix a bug when restoring a loaded MMKV instance the meta file might mistakenly report corrupted.
* Fix a crash on decoding an empty list.
* Remove deprecated dependence.
* Make the script more robust to fix the iOS Flutter plugin name.
* Keep up with MMKV native lib v1.2.16.

## v1.2.16 / 2023-01-12
* Reduce the privacy info needed to obtain android sdkInt, avoid unnecessary risk on Android App Review.
* Log handler now handles all logs from the very beginning, especially the logs in initialization.
* Log handler register method is now deprecated. It's integrated with initialize().
* Keep up with MMKV native lib v1.2.15.

## v1.2.15 / 2022-08-10
* Fix a bug that `MMKV.decodeXXX()` may return invalid results in multi-process mode.
* Upgrade to Flutter 3.0.
* Keep up with MMKV native lib v1.2.14.

## v1.2.14 / 2022-03-30
* Replace the deprecated `device_info` package with `device_info_plus`.
* Keep up with MMKV native lib v1.2.13.

## v1.2.13 / 2022-01-17
* Fix a bug that a subsequential `clearAll()` call may fail to take effect in multi-process mode.
* Hide some OpenSSL symbols to prevent link-time symbol conflict, when an App somehow also static linking OpenSSL.
* Upgrade Android `compileSdkVersion` & `targetSdkVersion` from `30` to `31`.
* Keep up with MMKV native lib v1.2.12.

## v1.2.12 / 2021-10-26
* Add backup & restore ability.
* Keep up with MMKV native lib v1.2.11.

## v1.2.11 / 2021-06-25
* Bug Fixed: When building on iOS, occasionally it will fail on symbol conflict with other libs. We have renamed all public native methods to avoid potential conflict.
* Keep up with MMKV native lib v1.2.10.

## v1.2.10 / 2021-05-26
* Bug Fixed: When calling `MMKV.encodeString()` with an empty string value on Android, `MMKV.decodeString()` will return `null`.
* Bug Fixed: After upgrading from Flutter 1.20+ to 2.0+, calling `MMKV.defaultMMKV()` on Android might fail to load, you can try calling `MMKV.defaultMMKV(cryptKey: '\u{2}U')` instead.
* Keep up with MMKV native lib v1.2.9, which drops the **armeabi** arch on Android.

## v1.2.9 / 2021-05-06
* Support null-safety.
* Upgrade to Flutter 2.0.
* Keep up with MMKV native lib v1.2.8, which migrates the Android Native Lib to Maven Central Repository.
* Fix `MMKV.encodeString()` crash on iOS with an empty string value.

### Known Issue
* When calling `MMKV.encodeString()` with an empty string value on Android, `MMKV.decodeString()` will return `null`. This bug will be fixed in the next version of Android Native Lib. iOS does not have such a bug.

## v1.2.8 / 2020-12-25
* Keep up with MMKV native lib v1.2.7, which fix the `MMKV.sync(false)` not being asynchronous bug.
* Fix `MMKV.defaultMMKV()` crash on iOS simulator.
* Fix `MMKV.defaultMMKV(cryptKey)` not encrypted as expected bug on iOS.

## v1.2.7 / 2020-11-27
Fix iOS symbol not found bug.

## v1.2.6 / 2020-11-27
The first official flutter plugin of MMKV. Most things actually work!
