# MMKV for HarmonyOS NEXT Change Log
## v2.5.0 / 2026-12-16
* `NativeBuffer.pointer` and `NativeBuffer.size` are now read-only.
* Enable `rotateIVOnFirstWrite` to reduce the risk of reusing an initialization vector (IV) after restoring an encrypted snapshot. This option is off by default. It rewrites the entire store with a fresh IV on the first write after each load.
* AES-CFB encryption protects confidentiality. IV rotation does not prevent file tampering or rollback.
* Backups and restores now skip copies when both paths refer to the same file, preventing data loss.
* Added `getExpireTimeForKey(key)` to read the stored expiration time in Unix seconds. The query leaves expired entries in place.
* Fixed a crash when ArkTS and Flutter code initialize MMKV at the same time.
* `allKeys(true)` and `count(true)` now consistently exclude expired keys.
* Writes to read-only stores now return `false`.

## v2.4.3 / 2026-10-16
* Keep up with MMKV Core v2.4.3 encryption, expiration, import, and file-recovery fixes.
* Validate ArrayBuffer slice ranges, backing-buffer bounds, and typed-array alignment before accessing memory.

## v2.4.2 / 2026-08-21
* Keep up with MMKV Core v2.4.2 hotfix and data-safety fixes.
* **Fix:** Corrected the one-year expiration constant.
* **Change:** Added the package author email to OHPM metadata.

## v2.4.1 / 2026-07-30
* Keep up with MMKV Core v2.4.1 maintenance and data-safety fixes.
* **Fix:** Improved MMKV instance lifecycle handling and clarified destructive `close()` semantics.
* **Change:** Cleaned up project signing/build configuration and removed checked-in Hvigor dependency archives.

## v2.4.0 / 2026-03-18
* **Feature:** Refactored the callback system into a unified `MMKVHandler` interface. Added `onMMKVContentLoadSuccessfully` callback.
* **Feature:** Added `MMKVConfig` for all-in-one instance configuration.
* **Feature:** Added `defaultMMKVWithConfig()` for creating the default instance with full configuration.
* **Fix:** Robust check on encryption mode.
* Merge ashmem size with `expectedCapacity`.

## v2.3.0 / 2025-12-03

This release introduces **AES-256 encryption** for enhanced security.

* **Feature:** Added **AES-256 encryption** functionality. To upgrade an existing encrypted MMKV instance to AES-256, first load it using the old key. Then, call the `reKey()` method with the new key and set the `aes256` parameter to `true`, e.g., `reKey(newKey, true)`. After this, you should use the new key for all future loads of this instance.
* **Fix:** Resolved a crash that occurred when loading an empty file in `ReadOnly` mode.
* **Fix:** Added protection against the `weakly_canonical()` exception caused by an invalid file path.
* **Fix:** Fixed an issue where the file size could change during multi-process loading.
* **Fix:** Corrected a bug where a single key could be overridden incorrectly when upgrading from a v1.1.x version.

## v2.2.4 / 2025-09-25
* Improve the performance of MMBuffer a little bit in some cases.

## v2.2.3 / 2025-08-20
* Keep up with Core library v2.2.3.

## v2.2.2 / 2025-05-08
This is a hot fix version mainly **for Android/Linux platforms**. It’s highly recommended for v2.2.0~v2.2.1 users.
* Improve file lock consistency for Mayfly FD MMKV instances.

## v2.2.1 / 2025-04-25
* Add `importFrom()`.

## v2.2.0 / 2025-04-24
We introduce the **Mayfly FD** (short-lived file descriptor) enhancement, reducing MMKV's fd footprint by half and more. For a single-process mode MMKV instance, the fd footprint is reduced to zero (except Android/OHOS, details below). For a multi-process mode MMKV instance, the fd footprint is reduced by half, for we still need a long-lived fd to inter-process lock the shared memory.
* Add **Mayfly FD** (short-lived file descriptor) enhancement. Reduce the fd footprint by half. For a single-process mode MMKV instance, we still need a long-lived fd to support the **legacy name upgrading**. In the far future, when all legacy names have been upgraded, we might drop the long-lived fd like other platforms.
* Improve multi-process access efficiency by about 20%.
* Add `checkExist()` to check if a MMKV instance exists on disk.
* Drop deprecated armv7 AES hardware acceleration.
* Drop `checkProcessMode()`, it’s never been used.
* Improve obfuscation configuration with relative path.

## v2.1.0 / 2025-02-18
* **Breaking change**: Migrate legacy MMKV in a custom directory to normal MMKV. Historically Android/OHOS mistakenly use mmapKey as mmapID, which will be problematic with the `NameSpace` feature. Starting from v2.1.0, MMKV will try to migrate them back to normal when possible.  
  It's highly recommended that you **upgrade to v2.0.2 first** with **forward support** of normal MMKV in a custom directory.
* Supports using MMKV directly in C++ code.
* Improve inter-process locking by using `F_OFD_SETLK` instead of `F_SETLK`.
* Improve directory creation on `ReadOnly` mode.
* Add *experimental* protection from bad disk records of MMKV files.
* Fix FileLock not being unlocked on destruction.

## v2.0.2 / 2024-12-27
* Obfuscation fully supported.
* Use atomic file rename on OHOS.
* Add forward support for the correct filename with a custom root path.

## v2.0.1 / 2024-11-12
* Fix a bug that MMKV might become dead-locked for other threads after `decodeStringSet()` / `decodeNumberSet` / `decodeBoolSet` or decoding `TypedArray`.

## v2.0.0 / 2024-10-21
* Support obfuscation. For the time being, you will have to manually copy the content of MMKV's [consumer-rules.txt](https://github.com/Tencent/MMKV/blob/master/OpenHarmony/MMKV/consumer-rules.txt) into your App's obfuscation-rules.txt.
* Support read-only mode.
* Add add log/error/content-change callback for Flutter & ArtTS

## v1.3.9 / 2024-07-26
* Fix a data corruption bug on an encrypted MMKV with only one key value stored.
* Make encryption more resilient from brute force cracking.

## v1.3.7 / 2024-07-12
* Add support of Flutter on HarmonyOS NEXT.

## v1.3.6 / 2024-07-05
* Fix a bug that a `String` value might get truncated on encoding.
* MMKV returns `undefined` when a key does not exist, previously a default value of the type (`false` for `boolean`, `0` for `number`, etc) is returned.
* Add the feature to encode/decode a `float` value.
* Add the feature to encode/decode a `TypedArray` value.
* Support encoding a part of an `ArrayBuffer`.

## v1.3.5 / 2024-04-24
Fix a bug in `MMKV.initialize()` that fails to handle the optional parameter _logLevel_.

## v1.3.4 / 2024-04-17

The first official HarmonyOS NEXT package of MMKV. Most things actually work!
