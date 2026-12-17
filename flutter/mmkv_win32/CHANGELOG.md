# MMKV Platform Windows Change Log
## v2.5.0 / 2026-12-17
* Added `getExpireTimeForKey(key)` to check when a key expires.
* Added `rotateIVOnFirstWrite` for encrypted stores. Enabling it rewrites the store with a fresh initialization vector on the first write after each load.
* Restores now work when another process has the destination file mapped.
* Fixed a crash on subsequent writes if Windows failed to expand or shrink a store.
* Fixed a failure when copying files of 2 GiB or larger.
* Drive roots such as `C:\` now work as namespace roots and backup destinations.

## v2.4.3 / 2026-10-16
* Keep up with native lib v2.4.3.
* Require complete whole-file reads and zero-fill writes in the native library.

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
