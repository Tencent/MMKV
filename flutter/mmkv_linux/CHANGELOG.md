# MMKV Platform Linux Change Log
## v2.5.0 / 2026-12-16
* Added `getExpireTimeForKey(key)` to check when a key expires.
* Added `rotateIVOnFirstWrite` for encrypted stores. Enabling it rewrites the store with a fresh initialization vector on the first write after each load.
* `allNonExpiredKeys` and `countNonExpiredKeys` now consistently exclude expired keys.
* Encoding a value in a read-only store now returns `false` and leaves the existing value intact.
* `MMKV.isFileValid(id)` now returns `false` when the default root is unset, fixing a crash.

## v2.4.3 / 2026-10-16
* Keep up with native lib v2.4.3.
* Complete short and interrupted file copies, including Linux `sendfile()` transfers.

## v2.4.2 / 2026-08-21
Keep up with native lib v2.4.2.

## v2.4.1 / 2026-07-30
Keep up with native lib v2.4.1.

## v2.4.0 / 2026-03-18
Keep up with native lib v2.4.0.

## v2.3.0 / 2025-12-03
Keep up with native lib v2.3.0.

## v2.2.4 / 2025-09-25
* Keep up with native lib v2.2.4.

## v2.2.3 / 2025-08-20
The initial release.
