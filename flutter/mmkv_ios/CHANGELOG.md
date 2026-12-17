# MMKV Platform iOS Change Log
## v2.5.0 / 2026-12-17
* Raised the minimum deployment targets to iOS 15.0 and macOS 12.0.
* Added `getExpireTimeForKey(key)` on iOS and macOS.
* Added `rotateIVOnFirstWrite` for encrypted stores. Enabling it rewrites the store with a fresh initialization vector on the first write after each load.
* Fixed key corruption when writing to separate encrypted stores concurrently.
* Fixed a conflict that could cause simultaneous backups to fail.

## v2.4.3 / 2026-10-16
* Keep up with native lib v2.4.3 encryption, expiration, import, and file-recovery fixes.

## v2.4.2 / 2026-08-21
* Keep up with native lib v2.4.2.
* Fix Swift Package Manager linkage and Dart FFI symbol export ([#1676](https://github.com/tencent/mmkv/issues/1676)).

## v2.4.1 / 2026-07-30
Keep up with native lib v2.4.1.

## v2.4.0 / 2026-03-18
Keep up with native lib v2.4.0.

## v2.3.0 / 2025-12-03
Keep up with native lib v2.3.0.

## v2.2.4 / 2025-09-25
* Keep up with native lib v2.2.4.

## v2.2.3 / 2025-08-20
* Support macOS.
* Keep up with native lib v2.2.3.

## v2.2.2 / 2025-05-08
Keep up with native lib v2.2.2.

## v2.2.1 / 2025-04-25
Keep up with native lib v2.2.1.

## v2.2.0 / 2025-04-24
Keep up with native lib v2.2.0.

## v2.1.0 / 2025-02-18
Keep up with native lib v2.1.0.

## v2.0.0 / 2024-10-25
Bump to 2.0 to setup a breaking change version.

## v1.0.8 / 2024-10-24
Rollback native lib to v1.3.x.

## v1.0.7 / 2024-10-21
Fix a compile error on setting wrong public headers.

## v1.0.6 / 2024-10-21
Keep up with native lib v2.0.0.

## v1.0.5 / 2024-07-26
Keep up with native lib v1.3.9.

## v1.0.4 / 2024-07-12
Lower Dart to 2.17 to avoid OHOS conflict.

## v1.0.3 / 2024-07-08
Keep up with native lib v1.3.7.

## v1.0.2 / 2024-07-05
Keep up with native lib v1.3.6.

## v1.0.1 / 2024-04-24
Keep up with native lib v1.3.5.

## v1.0.0 / 2024-04-19
The initial release.
