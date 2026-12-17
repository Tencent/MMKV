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

package com.tencent.mmkv.kmp

import kotlinx.cinterop.*
import kotlin.concurrent.Volatile
import mmkv.*
import platform.Foundation.NSDocumentDirectory
import platform.Foundation.NSSearchPathForDirectoriesInDomains
import platform.Foundation.NSUserDomainMask
import platform.posix.memcpy

private var darwinGroupRootDir: String? = null

// region Platform-specific initialization (Darwin doesn't need Context)

/**
 * Initialize MMKV with customize settings.
 * Call this in main thread, before calling any other MMKV methods.
 *
 * @param rootDir The root dir of MMKV, passing null defaults to {NSDocumentDirectory}/mmkv.
 * @param logLevel MMKVLogInfo by default, MMKVLogNone to disable all logging.
 * @param handler The unified callback handler for MMKV.
 * @return Root dir of MMKV.
 */
@OptIn(ExperimentalForeignApi::class)
fun MMKV.Companion.initialize(
    rootDir: String? = null,
    logLevel: MMKVLogLevel = MMKVLogLevel.Info,
    handler: MMKVHandler? = null,
): String {
    darwinGroupRootDir = null
    return initializeDarwin(rootDir, logLevel, handler)
}

@OptIn(ExperimentalForeignApi::class)
private fun initializeDarwin(
    rootDir: String?,
    logLevel: MMKVLogLevel,
    handler: MMKVHandler?,
): String {
    val effectiveRootDir = rootDir ?: defaultDarwinRootDir()
    DarwinMMKVHandlerHolder.handler = handler
    if (handler != null) {
        mmkv_initialize_with_handler(effectiveRootDir, logLevel.toNativeLevel(), darwinCallbacks())
    } else {
        mmkv_initialize(effectiveRootDir, logLevel.toNativeLevel())
    }
    return mmkv_root_dir()?.toKString() ?: ""
}

/**
 * Initialize MMKV with a group directory for multi-process access.
 *
 * @param rootDir The root dir of MMKV, passing null defaults to {NSDocumentDirectory}/mmkv.
 * @param groupDir The root dir of multi-process MMKV.
 * @param logLevel MMKVLogInfo by default.
 * @param handler The unified callback handler for MMKV.
 * @return Root dir of MMKV.
 */
@OptIn(ExperimentalForeignApi::class)
fun MMKV.Companion.initialize(
    rootDir: String? = null,
    groupDir: String,
    logLevel: MMKVLogLevel = MMKVLogLevel.Info,
    handler: MMKVHandler? = null,
): String {
    darwinGroupRootDir = groupDir.trimEnd('/') + "/mmkv"
    return initializeDarwin(rootDir, logLevel, handler)
}

// endregion

@OptIn(ExperimentalForeignApi::class)
actual class MMKV internal constructor(handle: COpaquePointer) {

    private var nativeHandle: COpaquePointer? = handle
    private val handle: COpaquePointer
        get() = checkNotNull(nativeHandle) { "MMKV instance has been closed" }

    actual companion object {
        actual fun onExit() {
            mmkv_on_exit()
        }

        actual fun setLogLevel(level: MMKVLogLevel) {
            mmkv_set_log_level(level.toNativeLevel())
        }

        actual fun defaultMMKV(): MMKV {
            val config = buildDefaultNativeConfig()
            return MMKV(mmkv_default(config)!!)
        }

        actual fun defaultMMKV(config: MMKVConfig): MMKV {
            return withNativeConfig(config.withDarwinGroupRootIfNeeded()) { cfg ->
                MMKV(mmkv_default(cfg)!!)
            }
        }

        actual fun mmkvWithID(mmapID: String): MMKV {
            val config = buildDefaultNativeConfig()
            return MMKV(mmkv_with_id(mmapID, config)!!)
        }

        actual fun mmkvWithID(mmapID: String, config: MMKVConfig): MMKV {
            return withNativeConfig(config.withDarwinGroupRootIfNeeded()) { cfg ->
                MMKV(mmkv_with_id(mmapID, cfg)!!)
            }
        }

        actual fun pageSize(): Int {
            return mmkv_page_size()
        }

        actual fun version(): String {
            return mmkv_version()?.toKString() ?: ""
        }

        actual fun rootDir(): String {
            return mmkv_root_dir()?.toKString() ?: ""
        }

        actual fun backupOneToDirectory(mmapID: String, dstDir: String, rootPath: String?): Boolean {
            return mmkv_backup_one(mmapID, dstDir, rootPath)
        }

        actual fun restoreOneFromDirectory(mmapID: String, srcDir: String, rootPath: String?): Boolean {
            return mmkv_restore_one(mmapID, srcDir, rootPath)
        }

        actual fun backupAllToDirectory(dstDir: String): Long {
            return mmkv_backup_all(dstDir, null).toLong()
        }

        actual fun restoreAllFromDirectory(srcDir: String): Long {
            return mmkv_restore_all(srcDir, null).toLong()
        }

        actual fun isFileValid(mmapID: String, rootPath: String?): Boolean {
            return mmkv_is_file_valid(mmapID, rootPath)
        }

        actual fun removeStorage(mmapID: String, rootPath: String?): Boolean {
            return mmkv_remove_storage(mmapID, rootPath)
        }

        actual fun checkExist(mmapID: String, rootPath: String?): Boolean {
            return mmkv_check_exist(mmapID, rootPath)
        }

        actual fun registerHandler(handler: MMKVHandler) {
            DarwinMMKVHandlerHolder.handler = handler
            mmkv_register_handler(darwinCallbacks())
        }

        actual fun unRegisterHandler() {
            DarwinMMKVHandlerHolder.handler = null
            mmkv_unregister_handler()
        }
    }

    // region Properties

    actual val mmapID: String
        get() = mmkv_mmap_id(handle)?.toKString() ?: ""

    actual val isMultiProcess: Boolean
        get() = mmkv_is_multi_process(handle)

    actual val isReadOnly: Boolean
        get() = mmkv_is_read_only(handle)

    actual val totalSize: Long
        get() = mmkv_total_size(handle).toLong()

    actual val actualSize: Long
        get() = mmkv_actual_size(handle).toLong()

    actual val count: Long
        get() = mmkv_count(handle, false).toLong()

    actual val allKeys: List<String>
        get() = memScoped {
            val lengthPtr = alloc<ULongVar>()
            val keys = mmkv_all_keys(handle, lengthPtr.ptr, false) ?: return@memScoped emptyList()
            val count = lengthPtr.value.toInt()
            val result = (0 until count).map { i ->
                keys[i]?.toKString() ?: ""
            }
            for (i in 0 until count) {
                mmkv_free(keys[i])
            }
            mmkv_free(keys)
            result
        }

    actual val cryptKey: String?
        get() {
            memScoped {
                val lengthPtr = alloc<UIntVar>()
                val ptr = mmkv_crypt_key(handle, lengthPtr.ptr) ?: return null
                val length = lengthPtr.value.toInt()
                if (length == 0) {
                    mmkv_free(ptr)
                    return null
                }
                val bytes = ByteArray(length)
                bytes.usePinned { pinned ->
                    memcpy(pinned.addressOf(0), ptr, length.toULong())
                }
                mmkv_free(ptr)
                return bytes.decodeToString()
            }
        }

    // endregion

    // region Encode

    actual fun encodeBool(key: String, value: Boolean): Boolean =
        mmkv_encode_bool(handle, key.requireValidMMKVKey(), value)
    actual fun encodeBool(key: String, value: Boolean, expireDuration: UInt): Boolean =
        mmkv_encode_bool_v2(handle, key.requireValidMMKVKey(), value, expireDuration)
    actual fun encodeInt(key: String, value: Int): Boolean =
        mmkv_encode_int32(handle, key.requireValidMMKVKey(), value)
    actual fun encodeInt(key: String, value: Int, expireDuration: UInt): Boolean =
        mmkv_encode_int32_v2(handle, key.requireValidMMKVKey(), value, expireDuration)
    actual fun encodeLong(key: String, value: Long): Boolean =
        mmkv_encode_int64(handle, key.requireValidMMKVKey(), value)
    actual fun encodeLong(key: String, value: Long, expireDuration: UInt): Boolean =
        mmkv_encode_int64_v2(handle, key.requireValidMMKVKey(), value, expireDuration)
    actual fun encodeFloat(key: String, value: Float): Boolean =
        mmkv_encode_float(handle, key.requireValidMMKVKey(), value)
    actual fun encodeFloat(key: String, value: Float, expireDuration: UInt): Boolean =
        mmkv_encode_float_v2(handle, key.requireValidMMKVKey(), value, expireDuration)
    actual fun encodeDouble(key: String, value: Double): Boolean =
        mmkv_encode_double(handle, key.requireValidMMKVKey(), value)
    actual fun encodeDouble(key: String, value: Double, expireDuration: UInt): Boolean =
        mmkv_encode_double_v2(handle, key.requireValidMMKVKey(), value, expireDuration)
    // Core stores strings and bytes identically; the byte bridge preserves embedded NUL characters.
    actual fun encodeString(key: String, value: String): Boolean = encodeBytes(key, value.encodeToByteArray())
    actual fun encodeString(key: String, value: String, expireDuration: UInt): Boolean =
        encodeBytes(key, value.encodeToByteArray(), expireDuration)

    actual fun encodeBytes(key: String, value: ByteArray): Boolean {
        val validKey = key.requireValidMMKVKey()
        if (value.isEmpty()) {
            return memScoped {
                val sentinel = alloc<ByteVar>()
                mmkv_encode_bytes(handle, validKey, sentinel.ptr, 0)
            }
        }
        return value.usePinned { pinned ->
            mmkv_encode_bytes(handle, validKey, pinned.addressOf(0), value.size.toLong())
        }
    }

    actual fun encodeBytes(key: String, value: ByteArray, expireDuration: UInt): Boolean {
        val validKey = key.requireValidMMKVKey()
        if (value.isEmpty()) {
            return memScoped {
                val sentinel = alloc<ByteVar>()
                mmkv_encode_bytes_v2(handle, validKey, sentinel.ptr, 0, expireDuration)
            }
        }
        return value.usePinned { pinned ->
            mmkv_encode_bytes_v2(handle, validKey, pinned.addressOf(0), value.size.toLong(), expireDuration)
        }
    }

    // endregion

    // region Decode

    actual fun decodeBool(key: String, defaultValue: Boolean): Boolean =
        mmkv_decode_bool(handle, key.requireValidMMKVKey(), defaultValue)
    actual fun decodeInt(key: String, defaultValue: Int): Int =
        mmkv_decode_int32(handle, key.requireValidMMKVKey(), defaultValue)
    actual fun decodeLong(key: String, defaultValue: Long): Long =
        mmkv_decode_int64(handle, key.requireValidMMKVKey(), defaultValue)
    actual fun decodeFloat(key: String, defaultValue: Float): Float =
        mmkv_decode_float(handle, key.requireValidMMKVKey(), defaultValue)
    actual fun decodeDouble(key: String, defaultValue: Double): Double =
        mmkv_decode_double(handle, key.requireValidMMKVKey(), defaultValue)
    actual fun decodeString(key: String, defaultValue: String?): String? =
        decodeBytes(key)?.decodeToString() ?: defaultValue

    actual fun decodeBytes(key: String): ByteArray? {
        val validKey = key.requireValidMMKVKey()
        memScoped {
            val lengthPtr = alloc<ULongVar>()
            val ptr = mmkv_decode_bytes(handle, validKey, lengthPtr.ptr) ?: return null
            val length = lengthPtr.value.toInt()
            if (length == 0) {
                mmkv_free(ptr)
                return ByteArray(0)
            }
            val bytes = ByteArray(length)
            bytes.usePinned { pinned ->
                memcpy(pinned.addressOf(0), ptr, length.toULong())
            }
            mmkv_free(ptr)
            return bytes
        }
    }

    // endregion

    // region Key management

    actual fun containsKey(key: String): Boolean = mmkv_contains_key(handle, key.requireValidMMKVKey())

    actual fun getExpireTimeForKey(key: String): UInt = mmkv_get_expire_time_for_key(handle, key.requireValidMMKVKey())

    actual fun countNonExpiredKeys(): Long = mmkv_count(handle, true).toLong()

    actual fun allNonExpiredKeys(): List<String> {
        memScoped {
            val lengthPtr = alloc<ULongVar>()
            val keys = mmkv_all_keys(handle, lengthPtr.ptr, true) ?: return emptyList()
            val count = lengthPtr.value.toInt()
            val result = (0 until count).map { i ->
                keys[i]?.toKString() ?: ""
            }
            for (i in 0 until count) {
                mmkv_free(keys[i])
            }
            mmkv_free(keys)
            return result
        }
    }

    actual fun removeValueForKey(key: String) = mmkv_remove_value(handle, key.requireValidMMKVKey())

    actual fun removeValuesForKeys(keys: List<String>) {
        val validKeys = keys.requireValidMMKVKeys()
        if (validKeys.isEmpty()) return
        memScoped {
            val cArray = allocArray<CPointerVar<ByteVar>>(validKeys.size)
            validKeys.forEachIndexed { index, key ->
                cArray[index] = key.cstr.getPointer(this)
            }
            mmkv_remove_values(handle, cArray, validKeys.size.toULong())
        }
    }

    actual fun clearAll() = mmkv_clear_all(handle, false)

    actual fun clearAllKeepSpace() = mmkv_clear_all(handle, true)

    // endregion

    // region Encryption

    actual fun reKey(newKey: String?, aes256: Boolean): Boolean = mmkv_rekey(handle, newKey, aes256)

    actual fun checkReSetCryptKey(cryptKey: String?, aes256: Boolean) = mmkv_check_reset_crypt_key(handle, cryptKey, aes256)

    // endregion

    // region Utility

    actual fun sync() = mmkv_sync(handle, true)
    actual fun async() = mmkv_sync(handle, false)
    actual fun trim() = mmkv_trim(handle)
    actual fun close() {
        val current = nativeHandle ?: return
        memScoped {
            val handleVar = alloc<COpaquePointerVar>()
            handleVar.value = current
            mmkv_close_handle(handleVar.ptr)
        }
        nativeHandle = null
    }
    actual fun clearMemoryCache() = mmkv_clear_memory_cache(handle, false)

    actual fun importFrom(source: MMKV): Long = mmkv_import_from(handle, source.handle).toLong()

    actual fun enableAutoKeyExpire(expiredInSeconds: UInt): Boolean = mmkv_enable_auto_expire(handle, expiredInSeconds)
    actual fun disableAutoKeyExpire(): Boolean = mmkv_disable_auto_expire(handle)

    actual fun enableCompareBeforeSet(): Boolean = mmkv_enable_compare_before_set(handle)
    actual fun disableCompareBeforeSet(): Boolean = mmkv_disable_compare_before_set(handle)

    actual fun checkContentChanged() = mmkv_check_content_changed(handle)

    actual fun getValueSize(key: String, actualSize: Boolean): Long =
        mmkv_get_value_size(handle, key.requireValidMMKVKey(), actualSize).toLong()

    actual fun writeValueToBuffer(key: String, buffer: ByteArray): Int {
        val validKey = key.requireValidMMKVKey()
        if (buffer.isEmpty()) return -1
        return buffer.usePinned { pinned ->
            mmkv_write_value_to_buffer(handle, validKey, pinned.addressOf(0), buffer.size)
        }
    }

    actual fun lock() = mmkv_lock(handle)
    actual fun unlock() = mmkv_unlock(handle)
    actual fun tryLock(): Boolean = mmkv_try_lock(handle)

    actual val isExpirationEnabled: Boolean get() = mmkv_is_expiration_enabled(handle)
    actual val isEncryptionEnabled: Boolean get() = mmkv_is_encryption_enabled(handle)
    actual val isCompareBeforeSetEnabled: Boolean get() = mmkv_is_compare_before_set_enabled(handle)

    // endregion
}

// region Helper functions

private fun MMKVLogLevel.toNativeLevel(): Int = when (this) {
    MMKVLogLevel.Debug -> 0
    MMKVLogLevel.Info -> 1
    MMKVLogLevel.Warning -> 2
    MMKVLogLevel.Error -> 3
    MMKVLogLevel.None -> 4
}

private fun nativeLogLevelToCommon(level: Int): MMKVLogLevel = when (level) {
    0 -> MMKVLogLevel.Debug
    1 -> MMKVLogLevel.Info
    2 -> MMKVLogLevel.Warning
    3 -> MMKVLogLevel.Error
    4 -> MMKVLogLevel.None
    else -> MMKVLogLevel.Info
}

private fun defaultDarwinRootDir(): String {
    val paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, true)
    val documentDir = paths.firstOrNull() as? String
        ?: error("Unable to resolve NSDocumentDirectory for MMKV root")
    return documentDir.trimEnd('/') + "/mmkv"
}

private fun MMKVConfig.withDarwinGroupRootIfNeeded(): MMKVConfig {
    val groupRoot = darwinGroupRootDir
    return if (rootPath == null && (mode and MMKVMode.MULTI_PROCESS) != 0 && groupRoot != null) {
        copy(rootPath = groupRoot)
    } else {
        this
    }
}

@OptIn(ExperimentalForeignApi::class)
private fun buildDefaultNativeConfig(): CValue<MMKVConfig_t> = cValue {
    mode = MMKVMode.SINGLE_PROCESS
    cryptKey = null
    aes256 = false
    rootPath = null
    expectedCapacity = 0u
    enableKeyExpire = -1
    expiredInSeconds = 0u
    enableCompareBeforeSet = false
    recover = -1
    itemSizeLimit = 0u
    rotateIVOnFirstWrite = false
}

@OptIn(ExperimentalForeignApi::class)
internal inline fun <R> withNativeConfig(config: MMKVConfig, block: (CValue<MMKVConfig_t>) -> R): R = memScoped {
    val cfg = alloc<MMKVConfig_t>()
    cfg.mode = config.mode
    cfg.cryptKey = config.cryptKey?.cstr?.getPointer(this)
    cfg.aes256 = config.aes256
    cfg.rootPath = config.rootPath?.cstr?.getPointer(this)
    cfg.expectedCapacity = config.expectedCapacity.toULong()
    cfg.enableKeyExpire = when (config.enableKeyExpire) {
        null -> -1
        false -> 0
        true -> 1
    }
    cfg.expiredInSeconds = config.expiredInSeconds
    cfg.enableCompareBeforeSet = config.enableCompareBeforeSet
    cfg.recover = when (config.recover) {
        null -> -1
        MMKVRecoverStrategic.OnErrorDiscard -> 0
        MMKVRecoverStrategic.OnErrorRecover -> 1
    }
    cfg.itemSizeLimit = config.itemSizeLimit
    cfg.rotateIVOnFirstWrite = config.rotateIVOnFirstWrite
    block(cfg.readValue())
}

@OptIn(ExperimentalForeignApi::class)
private fun darwinCallbacks(): CValue<MMKVHandler_t> = cValue {
    log = DarwinMMKVHandlerHolder.logCallback
    error = DarwinMMKVHandlerHolder.errorCallback
    contentChange = DarwinMMKVHandlerHolder.contentChangeCallback
    contentLoad = DarwinMMKVHandlerHolder.contentLoadCallback
}

// endregion

// region Handler holder with static C function callbacks

@OptIn(ExperimentalForeignApi::class)
private object DarwinMMKVHandlerHolder {
    @Volatile
    var handler: MMKVHandler? = null

    val logCallback: mmkv_log_callback_t = staticCFunction { level, file, line, function, message ->
        val commonLevel = nativeLogLevelToCommon(level)
        val fileName = file?.toKString() ?: ""
        val functionName = function?.toKString() ?: ""
        val text = message?.toKString() ?: ""
        val handler = DarwinMMKVHandlerHolder.handler
        if (handler?.wantLogRedirect() == true) {
            handler.mmkvLog(commonLevel, fileName, line, functionName, text)
        } else {
            println("[MMKV/${commonLevel.name}] <$fileName:$line::$functionName> $text")
        }
    }

    val errorCallback: mmkv_error_callback_t = staticCFunction { mmapID, error ->
        val result = when (error) {
            0 -> DarwinMMKVHandlerHolder.handler?.onMMKVCRCCheckFail(mmapID?.toKString() ?: "")
            else -> DarwinMMKVHandlerHolder.handler?.onMMKVFileLengthError(mmapID?.toKString() ?: "")
        }
        when (result) {
            MMKVRecoverStrategic.OnErrorRecover -> 1
            else -> 0
        }
    }

    val contentChangeCallback: mmkv_content_change_callback_t = staticCFunction { mmapID ->
        val handler = DarwinMMKVHandlerHolder.handler
        if (handler?.wantContentChangeNotification() == true) {
            handler.onContentChangedByOuterProcess(mmapID?.toKString() ?: "")
        }
    }

    val contentLoadCallback: mmkv_content_load_callback_t = staticCFunction { mmapID ->
        DarwinMMKVHandlerHolder.handler?.onMMKVContentLoadSuccessfully(mmapID?.toKString() ?: "")
    }
}

// endregion
