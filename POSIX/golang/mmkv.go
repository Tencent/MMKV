//go:build amd64 || arm64 || ppc64 || ppc64le || mips64 || mips64le || s390x || riscv64 || loong64
// +build amd64 arm64 ppc64 ppc64le mips64 mips64le s390x riscv64 loong64

/*
 * Tencent is pleased to support the open source community by making
 * MMKV available.
 *
 * Copyright (C) 2020 THL A29 Limited, a Tencent company.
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

// MMKV is a cross-platform key-value storage framework developed by WeChat.
// MMKV for Go requires a 64-bit architecture (32-bit is not supported since v2.0.0).
package mmkv

// #cgo CXXFLAGS: -D CGO -D FORCE_POSIX -I ${SRCDIR}/../../Core -std=c++17
// #cgo LDFLAGS: -L./lib -lmmkv -lcore -lz -lpthread
/*
#include "golang-bridge.h"
#include <stdlib.h>

typedef void* voidptr_t;

static GoStringWrap_t wrapGoString(_GoString_ str) {
    GoStringWrap_t wrap = { _GoStringPtr(str), _GoStringLen(str) };
    return wrap;
}

static GoStringWrap_t GoStringWrapNil() {
	GoStringWrap_t result = { 0, 0 };
	return result;
}

static GoStringWrap_t wrapGoByteSlice(const void *ptr, size_t len) {
    GoStringWrap_t wrap = { ptr, len };
    return wrap;
}

static void freeStringArray(GoStringWrap_t *a, size_t size) {
    for (size_t i = 0; i < size; i++) {
        free((void*) a[i].ptr);
    }
}
*/
import "C"
import (
	"unsafe"
)
import "math"

const (
	MMKVLogDebug = iota // not available for release/product build
	MMKVLogInfo         // default level
	MMKVLogWarning
	MMKVLogError
	MMKVLogNone // special level used to disable all log messages
)

const (
	MMKV_SINGLE_PROCESS        = 1 << iota
	MMKV_MULTI_PROCESS         = 1 << iota
	context_MODE_MULTI_PROCESS = 1 << iota // not available in golang
	mmkv_ASHMEM                = 1 << iota // not available in golang
	mmkv_BACKUP                = 1 << iota // not available in golang
	MMKV_READ_ONLY             = 1 << iota
)

const (
	MMKV_Expire_Never  = iota
	MMKV_Expire_Minute = 60
	MMKV_Expire_Hour   = 60 * 60
	MMKV_Expire_Day    = 24 * 60 * 60
	MMKV_Expire_Month  = 30 * 24 * 60 * 60
	MMKV_Expire_Year   = 365 * 24 * 60 * 60
)

const (
	MMKV_ON_ERROR_DISCARD = iota
	MMKV_ON_ERROR_RECOVER
)

// MMBuffer a wrapper of native C memory, efficient for simple usage
// must call MMBuffer.Destroy() after no longer usage
type MMBuffer struct {
	ptr    uintptr
	length int
}

// Pointer the address of underlying memory
func (buffer MMBuffer) Pointer() uintptr {
	return buffer.ptr
}

// Length the size of underlying memory
func (buffer MMBuffer) Length() int {
	return buffer.length
}

// ByteSliceView get byte slice view of underlying memory
// the slice is valid as long as MMBuffer.Destroy() not called
func (buffer MMBuffer) ByteSliceView() []byte {
	bytes := (*[1 << 30]byte)(unsafe.Pointer(buffer.ptr))[0:buffer.length:buffer.length]
	return bytes
}

// StringView get string view of underlying memory
// the string is valid as long as MMBuffer.Destroy() not called
func (buffer MMBuffer) StringView() string {
	return *((*string)(unsafe.Pointer(&buffer)))
}

// Destroy must call Destroy() after no longer usage
func (buffer MMBuffer) Destroy() {
	C.free(unsafe.Pointer(buffer.ptr))
}

// Config all-in-one configuration for creating MMKV instance
type Config struct {
	Mode                   int
	Encryption             *EncryptionConfig
	RootPath               string
	ExpectedCapacity       uint64
	Expiration             *ExpirationConfig
	EnableCompareBeforeSet bool
	Recover                int
	ItemSizeLimit          uint32
}

// EncryptionConfig configures AES-CFB encryption for an MMKV instance.
//
// Note: Encryption (AES-CFB) only protects against unauthorized data reading (confidentiality),
// not against intentional tampering, corruption, or rollback by someone with write access to the storage files.
type EncryptionConfig struct {
	Key                  []byte
	AES256               bool
	// RotateIVOnFirstWrite opts in to rotating the IV via a full file rewrite on the first write after load
	// (causes startup write amplification on large stores).
	RotateIVOnFirstWrite bool
}

type ExpirationConfig struct {
	Enabled          bool
	ExpiredInSeconds uint32
}

func configToC(cfg *Config) C.MMKVCreationConfig_t {
	if cfg == nil {
		return C.MMKVCreationConfig_t{}
	}

	var cCfg C.MMKVCreationConfig_t
	cCfg.mode = C.int32_t(cfg.Mode)
	cCfg.expectedCapacity = C.uint64_t(cfg.ExpectedCapacity)
	cCfg.enableCompareBeforeSet = C.bool(cfg.EnableCompareBeforeSet)
	cCfg.itemSizeLimit = C.uint32_t(cfg.ItemSizeLimit)

	if cfg.Encryption != nil {
		if len(cfg.Encryption.Key) > 0 {
			cCfg.cryptKey = C.wrapGoByteSlice(unsafe.Pointer(&cfg.Encryption.Key[0]), C.size_t(len(cfg.Encryption.Key)))
		} else {
			cCfg.cryptKey = C.GoStringWrapNil()
		}
		cCfg.aes256 = C.bool(cfg.Encryption.AES256)
		cCfg.rotateIVOnFirstWrite = C.bool(cfg.Encryption.RotateIVOnFirstWrite)
	} else {
		cCfg.cryptKey = C.GoStringWrapNil()
	}

	if cfg.RootPath != "" {
		cCfg.rootPath = C.wrapGoString(cfg.RootPath)
	} else {
		cCfg.rootPath = C.GoStringWrapNil()
	}

	if cfg.Expiration != nil {
		if cfg.Expiration.Enabled {
			cCfg.enableKeyExpire = 1
		} else {
			cCfg.enableKeyExpire = 0
		}
		cCfg.expiredInSeconds = C.uint32_t(cfg.Expiration.ExpiredInSeconds)
	} else {
		cCfg.enableKeyExpire = -1
	}

	cCfg.recover = C.int32_t(cfg.Recover)

	return cCfg
}

type MMKV interface {
	SetBool(value bool, key string) bool
	SetBoolExpire(value bool, key string, expireDuration uint32) bool
	GetBool(key string) bool
	GetBoolWithDefault(key string, defaultValue bool) bool

	SetInt32(value int32, key string) bool
	SetInt32Expire(value int32, key string, expireDuration uint32) bool
	GetInt32(key string) int32
	GetInt32WithDefault(key string, defaultValue int32) int32

	SetInt64(value int64, key string) bool
	SetInt64Expire(value int64, key string, expireDuration uint32) bool
	GetInt64(key string) int64
	GetInt64WithDefault(key string, defaultValue int64) int64

	SetUInt32(value uint32, key string) bool
	SetUInt32Expire(value uint32, key string, expireDuration uint32) bool
	GetUInt32(key string) uint32
	GetUInt32WithDefault(key string, defaultValue uint32) uint32

	SetUInt64(value uint64, key string) bool
	SetUInt64Expire(value uint64, key string, expireDuration uint32) bool
	GetUInt64(key string) uint64
	GetUInt64WithDefault(key string, defaultValue uint64) uint64

	SetFloat32(value float32, key string) bool
	SetFloat32Expire(value float32, key string, expireDuration uint32) bool
	GetFloat32(key string) float32
	GetFloat32WithDefault(key string, defaultValue float32) float32

	SetFloat64(value float64, key string) bool
	SetFloat64Expire(value float64, key string, expireDuration uint32) bool
	GetFloat64(key string) float64
	GetFloat64WithDefault(key string, defaultValue float64) float64

	// SetString string value should be utf-8 encoded; an empty string ("") stores an empty value.
	SetString(value string, key string) bool
	SetStringExpire(value string, key string, expireDuration uint32) bool
	GetString(key string) string
	// GetStringBuffer get C memory directly (without memcpy), much more efferent for large value
	GetStringBuffer(key string) MMBuffer

	// SetBytes stores value under key. A non-nil empty slice ([]byte{}) stores an empty value;
	// a nil slice removes the key.
	SetBytes(value []byte, key string) bool
	SetBytesExpire(value []byte, key string, expireDuration uint32) bool
	GetBytes(key string) []byte
	// GetBytesBuffer get C memory directly (without memcpy), much more efferent for large value
	GetBytesBuffer(key string) MMBuffer

	RemoveKey(key string)
	RemoveKeys(keys []string)

	// ClearAll clear all key-values
	ClearAll()
	ClearAllKeepSpace()

	// ImportFrom import all key-value items from src
	// Return count of items imported
	ImportFrom(src MMKV) uint64

	// Count return count of keys
	Count() uint64
	// CountNonExpiredKeys same as Count() except that it filters expired keys
	CountNonExpiredKeys() uint64

	AllKeys() []string
	// AllNonExpireKeys same as AllKeys() except that it filters expired keys
	AllNonExpireKeys() []string

	Contains(key string) bool

	// TotalSize total size of the file
	TotalSize() uint64

	// ActualSize actual used size of the file
	ActualSize() uint64

	// MMAP_ID the mmapID of the instance
	MMAP_ID() string

	// Sync Synchronize memory to file. You don't need to call this, really, I mean it. Unless you worry about running out of battery.
	Sync(sync bool)
	// ClearMemoryCache Clear all caches (on memory warning).
	ClearMemoryCache()

	/* Trim the file size to minimal.
	 * MMKV's size won't reduce after deleting key-values.
	 * Call this method after lots of deleting if you care about disk usage.
	 * Note that clearAll() has the similar effect.
	 */
	Trim()

	// Close permanently destroys the native instance.
	// All Go values and other bindings backed by the same native instance become
	// invalid immediately. Close must not race with another operation, and the
	// value-receiver API means repeated Close calls are invalid.
	Close()

	/* ReKey Change encryption key for the MMKV instance.
	 * The cryptKey is 16 bytes limited (or 32 bytes when aes256 is true).
	 * You can transfer a plain-text MMKV into encrypted by setting an non-null, non-empty cryptKey.
	 * Or vice versa by passing cryptKey with null. See also checkReSetCryptKey().
	 *
	 * Note: Encryption (AES-CFB) only protects against unauthorized data reading (confidentiality),
	 * not against intentional tampering, corruption, or rollback by someone with write access to the storage files.
	 */
	ReKey(newKey string, aes256 bool) bool

	// CheckReSetCryptKey Just reset the cryptKey (will not encrypt or decrypt anything).
	// Usually you should call this method after other process reKey() the multi-process mmkv.
	CheckReSetCryptKey(key string, aes256 bool)

	// See also reKey().
	CryptKey() string

	// EnableAutoKeyExpire passing MMKV_Expire_Never (0) means never expire
	EnableAutoKeyExpire(expireDurationInSecond uint32) bool

	DisableAutoKeyExpire() bool

	// GetExpireTimeForKey returns the absolute expiration time in Unix seconds.
	// It returns 0 if expiration is disabled, the key is missing, or it never expires.
	// An expired entry returns its timestamp until removed; this call does not remove it.
	GetExpireTimeForKey(key string) uint32

	EnableCompareBeforeSet() bool
	DisableCompareBeforeSet() bool

	IsMultiProcess() bool
	IsReadOnly() bool
}

type ctorMMKV uintptr

// Version return the version of MMKV
func Version() string {
	version := C.version()
	goStr := C.GoString(version)
	return goStr
}

/*
InitializeMMKV MMKV must be initialized before any usage.
* Generally speaking you should do this inside main():

	func main() {
		mmkv.InitializeMMKV("/path/to/my/working/dir")
		// other logic
	}
*/
func InitializeMMKV(rootDir string) {
	C.mmkvInitialize(C.wrapGoString(rootDir), MMKVLogInfo, C.bool(false))
}

// InitializeMMKVWithLogLevel Same as the function InitializeMMKV() above, except that you can customize MMKV's log level by passing logLevel.
// You can even turnoff logging by passing MMKVLogNone, which we don't recommend doing.
func InitializeMMKVWithLogLevel(rootDir string, logLevel int) {
	C.mmkvInitialize(C.wrapGoString(rootDir), C.int32_t(logLevel), C.bool(false))
}

// Deprecated: Use InitializeMMKVWithLogLevel() + RegisterHandler() instead.
func InitializeMMKVWithLogLevelAndHandler(rootDir string, logLevel int, logHandler func(level int, file string, line int, function string, message string)) {
	C.mmkvInitialize(C.wrapGoString(rootDir), C.int32_t(logLevel), C.bool(false))
	if logHandler != nil {
		RegisterHandler(&logHandlerAdapter{logHandler: logHandler})
	}
}

// logHandlerAdapter wraps a legacy log handler function into the Handler interface.
type logHandlerAdapter struct {
	DefaultHandler
	logHandler func(level int, file string, line int, function string, message string)
}

func (a *logHandlerAdapter) WantLogRedirect() bool { return true }
func (a *logHandlerAdapter) MMKVLog(level int, file string, line int, function string, message string) {
	a.logHandler(level, file, line, function, message)
}

// OnExit Call before App exists, it's just fine not calling it on most case (except when the device shutdown suddenly).
func OnExit() {
	C.onExit()
}

// PageSize return the page size of memory
func PageSize() int32 {
	return int32(C.pageSize())
}

// DefaultMMKV a generic purpose instance in single-process mode.
func DefaultMMKV() MMKV {
	return DefaultMMKVWithConfig(Config{})
}

// DefaultMMKVWithMode a generic purpose instance in single-process or multi-process mode.
func DefaultMMKVWithMode(mode int) MMKV {
	return DefaultMMKVWithConfig(Config{Mode: mode})
}

// DefaultMMKVWithModeAndCryptKey an encrypted generic purpose instance in single-process or multi-process mode.
func DefaultMMKVWithModeAndCryptKey(mode int, cryptKey string, aes256 bool) MMKV {
	return DefaultMMKVWithConfig(Config{Mode: mode, Encryption: &EncryptionConfig{AES256: aes256, Key: []byte(cryptKey)}})
}

// DefaultMMKVWithConfig a generic purpose instance with all-in-one configuration.
func DefaultMMKVWithConfig(config Config) MMKV {
	cfg := configToC(&config)
	mmkv := ctorMMKV(C.getDefaultMMKV(cfg))
	return MMKV(mmkv)
}

// MMKVWithID an instance with specific location ${MMKV Root}/mmapID, in single-process mode.
func MMKVWithID(mmapID string) MMKV {
	return MMKVWithIDAndConfig(mmapID, Config{})
}

func MMKVWithIDAndConfig(mmapID string, config Config) MMKV {
	cfg := configToC(&config)
	mmkv := ctorMMKV(C.getMMKVWithID(C.wrapGoString(mmapID), cfg))
	return MMKV(mmkv)
}

// MMKVWithIDAndExpectedCapacity an instance with specific location ${MMKV Root}/mmapID, in single-process mode.
func MMKVWithIDAndExpectedCapacity(mmapID string, expectedCapacity uint64) MMKV {
	return MMKVWithIDAndConfig(mmapID, Config{ExpectedCapacity: expectedCapacity})
}

// MMKVWithIDAndMode an instance with specific location ${MMKV Root}/mmapID, in single-process or multi-process mode.
func MMKVWithIDAndMode(mmapID string, mode int) MMKV {
	return MMKVWithIDAndConfig(mmapID, Config{Mode: mode})
}

// MMKVWithIDAndModeAndCryptKey an encrypted instance with specific location ${MMKV Root}/mmapID, in single-process or multi-process mode.
func MMKVWithIDAndModeAndCryptKey(mmapID string, mode int, cryptKey string, aes256 bool) MMKV {
	return MMKVWithIDAndConfig(mmapID, Config{Mode: mode, Encryption: &EncryptionConfig{AES256: aes256, Key: []byte(cryptKey)}})
}

// BackupOneToDirectory backup one MMKV instance (from the root dir of MMKV) to dstDir
func BackupOneToDirectory(mmapID string, dstDir string) bool {
	cStrNull := C.GoStringWrapNil()
	ret := C.backupOneToDirectory(C.wrapGoString(mmapID), C.wrapGoString(dstDir), cStrNull)
	return bool(ret)
}

// RestoreOneFromDirectory restore one MMKV instance from srcDir (to the root dir of MMKV)
func RestoreOneFromDirectory(mmapID string, srcDir string) bool {
	cStrNull := C.GoStringWrapNil()
	ret := C.restoreOneFromDirectory(C.wrapGoString(mmapID), C.wrapGoString(srcDir), cStrNull)
	return bool(ret)
}

// BackupAllToDirectory backup all MMKV instance (from the root dir of MMKV) to dstDir
// return count of MMKV successfully backup-ed
func BackupAllToDirectory(dstDir string) uint64 {
	cStrNull := C.GoStringWrapNil()
	ret := C.backupAllToDirectory(C.wrapGoString(dstDir), cStrNull)
	return uint64(ret)
}

// RestoreAllFromDirectory restore all MMKV instance from srcDir (to the root dir of MMKV)
// return count of MMKV successfully restored
func RestoreAllFromDirectory(srcDir string) uint64 {
	cStrNull := C.GoStringWrapNil()
	ret := C.restoreAllFromDirectory(C.wrapGoString(srcDir), cStrNull)
	return uint64(ret)
}

// RemoveStorage Remove the storage of the MMKV, including the data file & meta file (.crc)
// Note: the existing instance (if any) will be closed & destroyed
func RemoveStorage(mmapID string) bool {
	cStrNull := C.GoStringWrapNil()
	ret := C.removeStorage(C.wrapGoString(mmapID), cStrNull)
	return bool(ret)
}

func GetRootDir() string {
	root := C.getRootDir()
	goStr := C.GoString(root)
	return goStr
}

// CheckExist Check the existence of the MMKV
func CheckExist(mmapID string) bool {
	cStrNull := C.GoStringWrapNil()
	ret := C.checkExist(C.wrapGoString(mmapID), cStrNull)
	return bool(ret)
}

// GetNameSpace Get a wrapper of customize root path.
func GetNameSpace(rootDir string) NameSpace {
	if C.getNameSpace(C.wrapGoString(rootDir)) {
		return NameSpace{rootDir: rootDir}
	}
	return NameSpace{}
}

// DefaultNameSpace Identical to MMKV with default root path.
func DefaultNameSpace() NameSpace {
	return NameSpace{rootDir: GetRootDir()}
}

func (kv ctorMMKV) SetBool(value bool, key string) bool {
	ret := C.encodeBool(unsafe.Pointer(kv), C.wrapGoString(key), C.bool(value))
	return bool(ret)
}

func (kv ctorMMKV) SetBoolExpire(value bool, key string, expireDuration uint32) bool {
	ret := C.encodeBool_v2(unsafe.Pointer(kv), C.wrapGoString(key), C.bool(value), C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetBool(key string) bool {
	return kv.GetBoolWithDefault(key, false)
}

func (kv ctorMMKV) GetBoolWithDefault(key string, defaultValue bool) bool {
	value := C.decodeBool(unsafe.Pointer(kv), C.wrapGoString(key), C.bool(defaultValue))
	return bool(value)
}

func (kv ctorMMKV) SetInt32(value int32, key string) bool {
	ret := C.encodeInt32(unsafe.Pointer(kv), C.wrapGoString(key), C.int32_t(value))
	return bool(ret)
}

func (kv ctorMMKV) SetInt32Expire(value int32, key string, expireDuration uint32) bool {
	ret := C.encodeInt32_v2(unsafe.Pointer(kv), C.wrapGoString(key), C.int32_t(value), C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetInt32(key string) int32 {
	return kv.GetInt32WithDefault(key, 0)
}

func (kv ctorMMKV) GetInt32WithDefault(key string, defaultValue int32) int32 {
	value := C.decodeInt32(unsafe.Pointer(kv), C.wrapGoString(key), C.int32_t(defaultValue))
	return int32(value)
}

func (kv ctorMMKV) SetUInt32(value uint32, key string) bool {
	ret := C.encodeUInt32(unsafe.Pointer(kv), C.wrapGoString(key), C.uint32_t(value))
	return bool(ret)
}

func (kv ctorMMKV) SetUInt32Expire(value uint32, key string, expireDuration uint32) bool {
	ret := C.encodeUInt32_v2(unsafe.Pointer(kv), C.wrapGoString(key), C.uint32_t(value), C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetUInt32(key string) uint32 {
	return kv.GetUInt32WithDefault(key, 0)
}

func (kv ctorMMKV) GetUInt32WithDefault(key string, defaultValue uint32) uint32 {
	value := C.decodeUInt32(unsafe.Pointer(kv), C.wrapGoString(key), C.uint32_t(defaultValue))
	return uint32(value)
}

func (kv ctorMMKV) SetInt64(value int64, key string) bool {
	ret := C.encodeInt64(unsafe.Pointer(kv), C.wrapGoString(key), C.int64_t(value))
	return bool(ret)
}

func (kv ctorMMKV) SetInt64Expire(value int64, key string, expireDuration uint32) bool {
	ret := C.encodeInt64_v2(unsafe.Pointer(kv), C.wrapGoString(key), C.int64_t(value), C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetInt64(key string) int64 {
	return kv.GetInt64WithDefault(key, 0)
}

func (kv ctorMMKV) GetInt64WithDefault(key string, defaultValue int64) int64 {
	value := C.decodeInt64(unsafe.Pointer(kv), C.wrapGoString(key), C.int64_t(defaultValue))
	return int64(value)
}

func (kv ctorMMKV) SetUInt64(value uint64, key string) bool {
	ret := C.encodeUInt64(unsafe.Pointer(kv), C.wrapGoString(key), C.uint64_t(value))
	return bool(ret)
}

func (kv ctorMMKV) SetUInt64Expire(value uint64, key string, expireDuration uint32) bool {
	ret := C.encodeUInt64_v2(unsafe.Pointer(kv), C.wrapGoString(key), C.uint64_t(value), C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetUInt64(key string) uint64 {
	return kv.GetUInt64WithDefault(key, 0)
}

func (kv ctorMMKV) GetUInt64WithDefault(key string, defaultValue uint64) uint64 {
	value := C.decodeUInt64(unsafe.Pointer(kv), C.wrapGoString(key), C.uint64_t(defaultValue))
	return uint64(value)
}

func (kv ctorMMKV) SetFloat32(value float32, key string) bool {
	ret := C.encodeFloat(unsafe.Pointer(kv), C.wrapGoString(key), C.float(value))
	return bool(ret)
}

func (kv ctorMMKV) SetFloat32Expire(value float32, key string, expireDuration uint32) bool {
	ret := C.encodeFloat_v2(unsafe.Pointer(kv), C.wrapGoString(key), C.float(value), C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetFloat32(key string) float32 {
	return kv.GetFloat32WithDefault(key, 0)
}

func (kv ctorMMKV) GetFloat32WithDefault(key string, defaultValue float32) float32 {
	value := C.decodeFloat(unsafe.Pointer(kv), C.wrapGoString(key), C.float(defaultValue))
	return float32(value)
}

func (kv ctorMMKV) SetFloat64(value float64, key string) bool {
	ret := C.encodeDouble(unsafe.Pointer(kv), C.wrapGoString(key), C.double(value))
	return bool(ret)
}

func (kv ctorMMKV) SetFloat64Expire(value float64, key string, expireDuration uint32) bool {
	ret := C.encodeDouble_v2(unsafe.Pointer(kv), C.wrapGoString(key), C.double(value), C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetFloat64(key string) float64 {
	return kv.GetFloat64WithDefault(key, 0)
}

func (kv ctorMMKV) GetFloat64WithDefault(key string, defaultValue float64) float64 {
	value := C.decodeDouble(unsafe.Pointer(kv), C.wrapGoString(key), C.double(defaultValue))
	return float64(value)
}

// emptyValueByte provides a non-nil pointer for empty (non-nil) strings and byte slices
// without allocating on the heap per call. encodeBytes/encodeBytes_v2 treat a null pointer
// as "remove the key", whereas a non-nil pointer with length 0 stores an empty value.
var emptyValueByte byte

func wrapStringValue(value string) C.GoStringWrap_t {
	if len(value) == 0 {
		return C.wrapGoByteSlice(unsafe.Pointer(&emptyValueByte), 0)
	}
	return C.wrapGoString(value)
}

func wrapBytesValue(value []byte) C.GoStringWrap_t {
	if value == nil {
		return C.GoStringWrapNil()
	}
	if len(value) == 0 {
		return C.wrapGoByteSlice(unsafe.Pointer(&emptyValueByte), 0)
	}
	return C.wrapGoByteSlice(unsafe.Pointer(&value[0]), C.size_t(len(value)))
}

func (kv ctorMMKV) SetString(value string, key string) bool {
	cValue := wrapStringValue(value)
	ret := C.encodeBytes(unsafe.Pointer(kv), C.wrapGoString(key), cValue)
	return bool(ret)
}

func (kv ctorMMKV) SetStringExpire(value string, key string, expireDuration uint32) bool {
	cValue := wrapStringValue(value)
	ret := C.encodeBytes_v2(unsafe.Pointer(kv), C.wrapGoString(key), cValue, C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetString(key string) string {
	var length uint64

	cValue := C.decodeBytes(unsafe.Pointer(kv), C.wrapGoString(key), (*C.uint64_t)(&length))
	value := C.GoStringN((*C.char)(cValue), C.int(length))

	C.free(unsafe.Pointer(cValue))
	return value
}

func (kv ctorMMKV) GetStringBuffer(key string) MMBuffer {
	return kv.GetBytesBuffer(key)
}

func (kv ctorMMKV) SetBytes(value []byte, key string) bool {
	cValue := wrapBytesValue(value)
	ret := C.encodeBytes(unsafe.Pointer(kv), C.wrapGoString(key), cValue)
	return bool(ret)
}

func (kv ctorMMKV) SetBytesExpire(value []byte, key string, expireDuration uint32) bool {
	cValue := wrapBytesValue(value)
	ret := C.encodeBytes_v2(unsafe.Pointer(kv), C.wrapGoString(key), cValue, C.uint32_t(expireDuration))
	return bool(ret)
}

func (kv ctorMMKV) GetBytes(key string) []byte {
	var length uint64

	cValue := C.decodeBytes(unsafe.Pointer(kv), C.wrapGoString(key), (*C.uint64_t)(&length))
	value := C.GoBytes(unsafe.Pointer(cValue), C.int(length))

	C.free(unsafe.Pointer(cValue))
	return value
}

func (kv ctorMMKV) GetBytesBuffer(key string) MMBuffer {
	var length uint64

	cValue := C.decodeBytes(unsafe.Pointer(kv), C.wrapGoString(key), (*C.uint64_t)(&length))
	value := MMBuffer{uintptr(cValue), int(length)}

	return value
}

func (kv ctorMMKV) RemoveKey(key string) {
	C.removeValueForKey(unsafe.Pointer(kv), C.wrapGoString(key))
}

func (kv ctorMMKV) RemoveKeys(keys []string) {
	if len(keys) == 0 {
		return
	}
	// A []string can't be passed to C: its elements point to Go memory, which cgo forbids.
	// Copy the keys into C memory instead.
	count := len(keys)
	keyArray := (*C.struct_GoStringWrap)(C.calloc(C.size_t(count), C.size_t(unsafe.Sizeof(C.struct_GoStringWrap{}))))
	if keyArray == nil {
		return
	}
	cKeys := (*[math.MaxInt32 / unsafe.Sizeof(C.struct_GoStringWrap{})]C.struct_GoStringWrap)(unsafe.Pointer(keyArray))[0:count:count]
	for index, key := range keys {
		cKeys[index].ptr = C.CString(key)
		cKeys[index].length = C.int64_t(len(key))
	}

	C.removeValuesForKeys(unsafe.Pointer(kv), keyArray, C.uint64_t(count))

	C.freeStringArray(keyArray, C.size_t(count))
	C.free(unsafe.Pointer(keyArray))
}

func (kv ctorMMKV) Count() uint64 {
	return uint64(C.count(unsafe.Pointer(kv), C.bool(false)))
}

func (kv ctorMMKV) CountNonExpiredKeys() uint64 {
	return uint64(C.count(unsafe.Pointer(kv), C.bool(true)))
}

func (kv ctorMMKV) allKeys(filterExpire bool) []string {
	count := uint64(0)
	keyArray := C.allKeys(unsafe.Pointer(kv), (*C.uint64_t)(&count), C.bool(filterExpire))
	if keyArray == nil || count == 0 {
		return []string{}
	}
	// turn C array into go slice with offset(0), length(count) & capacity(count)
	keys := (*[math.MaxInt32 / unsafe.Sizeof(C.struct_GoStringWrap{})]C.struct_GoStringWrap)(unsafe.Pointer(keyArray))[0:count:count]

	// Actually the keys IS a go string slice, but we need to COPY the elements for the caller to use.
	// Too bad go doesn't has destructors, hence we can't simply TRANSFER ownership of C memory.
	result := make([]string, count)
	for index := uint64(0); index < count; index++ {
		key := keys[index]
		result[index] = C.GoStringN(key.ptr, C.int(key.length))
	}

	C.freeStringArray(keyArray, C.size_t(count))
	C.free(unsafe.Pointer(keyArray))
	return result
}

func (kv ctorMMKV) AllKeys() []string {
	return kv.allKeys(false)
}

func (kv ctorMMKV) AllNonExpireKeys() []string {
	return kv.allKeys(true)
}

func (kv ctorMMKV) Contains(key string) bool {
	ret := C.containsKey(unsafe.Pointer(kv), C.wrapGoString(key))
	return bool(ret)
}

func (kv ctorMMKV) ClearAll() {
	C.clearAll(unsafe.Pointer(kv), false)
}

func (kv ctorMMKV) ClearAllKeepSpace() {
	C.clearAll(unsafe.Pointer(kv), true)
}

func (kv ctorMMKV) TotalSize() uint64 {
	return uint64(C.totalSize(unsafe.Pointer(kv)))
}

func (kv ctorMMKV) ActualSize() uint64 {
	return uint64(C.actualSize(unsafe.Pointer(kv)))
}

func (kv ctorMMKV) MMAP_ID() string {
	cStr := C.mmapID(unsafe.Pointer(kv))
	return C.GoString(cStr)
}

func (kv ctorMMKV) Sync(sync bool) {
	C.mmkvSync(unsafe.Pointer(kv), C.bool(sync))
}

func (kv ctorMMKV) ClearMemoryCache() {
	C.clearMemoryCache(unsafe.Pointer(kv))
}

func (kv ctorMMKV) Trim() {
	C.trim(unsafe.Pointer(kv))
}

func (kv ctorMMKV) ImportFrom(src MMKV) uint64 {
	srcCtor, ok := src.(ctorMMKV)
	if !ok {
		return 0
	}
	return uint64(C.importFrom(unsafe.Pointer(kv), unsafe.Pointer(srcCtor)))
}

func (kv ctorMMKV) Close() {
	C.mmkvClose(unsafe.Pointer(kv))
}

func (kv ctorMMKV) ReKey(newKey string, aes256 bool) bool {
	ret := C.reKey(unsafe.Pointer(kv), C.wrapGoString(newKey), C.bool(aes256))
	return bool(ret)
}

func (kv ctorMMKV) CheckReSetCryptKey(key string, aes256 bool) {
	C.checkReSetCryptKey(unsafe.Pointer(kv), C.wrapGoString(key), C.bool(aes256))
}

func (kv ctorMMKV) CryptKey() string {
	var cLen C.uint32_t
	cStr := C.cryptKey(unsafe.Pointer(kv), &cLen)
	if cStr == nil || cLen == 0 {
		return ""
	}
	result := C.GoStringN((*C.char)(cStr), C.int(cLen))
	C.free(unsafe.Pointer(cStr))
	return result
}

func (kv ctorMMKV) EnableAutoKeyExpire(expireDurationInSecond uint32) bool {
	ret := C.enableAutoExpire(unsafe.Pointer(kv), C.uint32_t(expireDurationInSecond))
	return bool(ret)
}

func (kv ctorMMKV) DisableAutoKeyExpire() bool {
	ret := C.disableAutoExpire(unsafe.Pointer(kv))
	return bool(ret)
}

func (kv ctorMMKV) GetExpireTimeForKey(key string) uint32 {
	return uint32(C.getExpireTimeForKey(unsafe.Pointer(kv), C.wrapGoString(key)))
}

func (kv ctorMMKV) EnableCompareBeforeSet() bool {
	ret := C.enableCompareBeforeSet(unsafe.Pointer(kv))
	return bool(ret)
}

func (kv ctorMMKV) DisableCompareBeforeSet() bool {
	ret := C.disableCompareBeforeSet(unsafe.Pointer(kv))
	return bool(ret)
}

func (kv ctorMMKV) IsMultiProcess() bool {
	ret := C.isMultiProcess(unsafe.Pointer(kv))
	return bool(ret)
}

func (kv ctorMMKV) IsReadOnly() bool {
	ret := C.isReadOnly(unsafe.Pointer(kv))
	return bool(ret)
}

type NameSpace struct {
	rootDir string
}

func (ns *NameSpace) GetRootDir() string {
	return ns.rootDir
}

// MMKVWithID an instance with specific location ${NameSpace Root}/mmapID, in single-process mode.
func (ns *NameSpace) MMKVWithID(mmapID string) MMKV {
	cfg := configToC(&Config{RootPath: ns.rootDir})
	mmkv := ctorMMKV(C.getMMKVWithID(C.wrapGoString(mmapID), cfg))
	return MMKV(mmkv)
}

func (ns *NameSpace) MMKVWithIDAndConfig(mmapID string, config Config) MMKV {
	config.RootPath = ns.rootDir
	cfg := configToC(&config)
	mmkv := ctorMMKV(C.getMMKVWithID(C.wrapGoString(mmapID), cfg))
	return MMKV(mmkv)
}

// MMKVWithIDAndExpectedCapacity an instance with specific location ${NameSpace Root}/mmapID, in single-process mode.
func (ns *NameSpace) MMKVWithIDAndExpectedCapacity(mmapID string, expectedCapacity uint64) MMKV {
	cfg := configToC(&Config{RootPath: ns.rootDir, ExpectedCapacity: expectedCapacity})
	mmkv := ctorMMKV(C.getMMKVWithID(C.wrapGoString(mmapID), cfg))
	return MMKV(mmkv)
}

// MMKVWithIDAndMode an instance with specific location ${NameSpace Root}/mmapID, in single-process or multi-process mode.
func (ns *NameSpace) MMKVWithIDAndMode(mmapID string, mode int) MMKV {
	cfg := configToC(&Config{Mode: mode, RootPath: ns.rootDir})
	mmkv := ctorMMKV(C.getMMKVWithID(C.wrapGoString(mmapID), cfg))
	return MMKV(mmkv)
}

// MMKVWithIDAndModeAndCryptKey an encrypted instance with specific location ${NameSpace Root}/mmapID, in single-process or multi-process mode.
func (ns *NameSpace) MMKVWithIDAndModeAndCryptKey(mmapID string, mode int, cryptKey string, aes256 bool) MMKV {
	cfg := configToC(&Config{Mode: mode, RootPath: ns.rootDir, Encryption: &EncryptionConfig{AES256: aes256, Key: []byte(cryptKey)}})
	mmkv := ctorMMKV(C.getMMKVWithID(C.wrapGoString(mmapID), cfg))
	return MMKV(mmkv)
}

// BackupOneToDirectory backup one MMKV instance (from the root dir of NameSpace) to dstDir
func (ns *NameSpace) BackupOneToDirectory(mmapID string, dstDir string) bool {
	root := C.wrapGoString(ns.rootDir)
	ret := C.backupOneToDirectory(C.wrapGoString(mmapID), C.wrapGoString(dstDir), root)
	return bool(ret)
}

// RestoreOneFromDirectory restore one MMKV instance from srcDir (to the root dir of NameSpace)
func (ns *NameSpace) RestoreOneFromDirectory(mmapID string, srcDir string) bool {
	root := C.wrapGoString(ns.rootDir)
	ret := C.restoreOneFromDirectory(C.wrapGoString(mmapID), C.wrapGoString(srcDir), root)
	return bool(ret)
}

// BackupAllToDirectory backup all MMKV instance (from the root dir of NameSpace) to dstDir
// return count of MMKV successfully backup-ed
func (ns *NameSpace) BackupAllToDirectory(dstDir string) uint64 {
	root := C.wrapGoString(ns.rootDir)
	ret := C.backupAllToDirectory(C.wrapGoString(dstDir), root)
	return uint64(ret)
}

// RestoreAllFromDirectory restore all MMKV instance from srcDir (to the root dir of NameSpace)
// return count of MMKV successfully restored
func (ns *NameSpace) RestoreAllFromDirectory(srcDir string) uint64 {
	root := C.wrapGoString(ns.rootDir)
	ret := C.restoreAllFromDirectory(C.wrapGoString(srcDir), root)
	return uint64(ret)
}

// RemoveStorage Remove the storage of the MMKV inside NameSpace, including the data file & meta file (.crc)
// Note: the existing instance (if any) will be closed & destroyed
func (ns *NameSpace) RemoveStorage(mmapID string) bool {
	root := C.wrapGoString(ns.rootDir)
	ret := C.removeStorage(C.wrapGoString(mmapID), root)
	return bool(ret)
}

// CheckExist Check the existence of the MMKV inside NameSpace
func (ns *NameSpace) CheckExist(mmapID string) bool {
	root := C.wrapGoString(ns.rootDir)
	ret := C.checkExist(C.wrapGoString(mmapID), root)
	return bool(ret)
}
