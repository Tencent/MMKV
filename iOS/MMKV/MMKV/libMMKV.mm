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

#import "MMKV.h"
#import <MMKVCore/MMKV.h>
#import <MMKVCore/MMKVLog.h>
#import <MMKVCore/ScopedLock.hpp>
#import <MMKVCore/ThreadLock.h>
#import <CommonCrypto/CommonDigest.h>
#import <TargetConditionals.h>
#import "AutoCleanInfo.hpp"

#if defined(MMKV_IOS) && !defined(MMKV_IOS_EXTENSION) && !(TARGET_OS_MACCATALYST)
#import <UIKit/UIKit.h>
#endif

#if __has_feature(objc_arc)
#error This file must be compiled with MRC. Use -fno-objc-arc flag.
#endif

using namespace std;

static NSMutableDictionary *g_instanceDic = nil;
static mmkv::ThreadLock *g_lock;
static id<MMKVHandler> g_callbackHandler = nil;
static bool g_isLogRedirecting = false;
static NSString *g_basePath = nil;
static NSString *g_groupPath = nil;

#if defined(MMKV_IOS) && !defined(MMKV_IOS_EXTENSION) && !(TARGET_OS_MACCATALYST)
static BOOL g_isRunningInAppExtension = NO;
#endif

#pragma makr - callbacks

// C++ adapter class that bridges mmkv::MMKVHandler to Objective-C MMKVHandler protocol
class ObjCMMKVHandler : public mmkv::MMKVHandler {
public:
    void mmkvLog(mmkv::MMKVLogLevel level, const char *file, int line, const char *function, MMKVLog_t message) override {
        if (g_callbackHandler && [g_callbackHandler respondsToSelector:@selector(mmkvLogWithLevel:file:line:func:message:)]) {
            [g_callbackHandler mmkvLogWithLevel:(MMKVLogLevel) level file:file line:line func:function message:message];
        }
    }

    mmkv::MMKVRecoverStrategic onMMKVCRCCheckFail(const std::string &mmapID) override {
        if ([g_callbackHandler respondsToSelector:@selector(onMMKVCRCCheckFail:)]) {
            auto ret = [g_callbackHandler onMMKVCRCCheckFail:[NSString stringWithUTF8String:mmapID.c_str()]];
            return (mmkv::MMKVRecoverStrategic) ret;
        }
        return mmkv::OnErrorDiscard;
    }

    mmkv::MMKVRecoverStrategic onMMKVFileLengthError(const std::string &mmapID) override {
        if ([g_callbackHandler respondsToSelector:@selector(onMMKVFileLengthError:)]) {
            auto ret = [g_callbackHandler onMMKVFileLengthError:[NSString stringWithUTF8String:mmapID.c_str()]];
            return (mmkv::MMKVRecoverStrategic) ret;
        }
        return mmkv::OnErrorDiscard;
    }

    void onContentChangedByOuterProcess(const std::string &mmapID) override {
        if ([g_callbackHandler respondsToSelector:@selector(onMMKVContentChange:)]) {
            [g_callbackHandler onMMKVContentChange:[NSString stringWithUTF8String:mmapID.c_str()]];
        }
    }

    void onMMKVContentLoadSuccessfully(const std::string &mmapID) override {
        if ([g_callbackHandler respondsToSelector:@selector(onMMKVContentLoadSuccessfully:)]) {
            [g_callbackHandler onMMKVContentLoadSuccessfully:[NSString stringWithUTF8String:mmapID.c_str()]];
        }
    }
};

static ObjCMMKVHandler g_cppHandler;

@interface MMKVNameSpace ()

- (instancetype) initWith:(NSString *)path;

@end

@implementation MMKV {
    NSString *m_mmapID;
    NSString *m_mmapKey;
    mmkv::MMKV *m_mmkv;
    uint64_t m_lastAccessTime;
}

#pragma mark - init

+ (NSString *)initializeMMKV:(nullable NSString *)rootDir {
    return [MMKV initializeMMKV:rootDir logLevel:MMKVLogInfo handler:nil];
}

+ (NSString *)initializeMMKV:(nullable NSString *)rootDir logLevel:(MMKVLogLevel)logLevel {
    return [MMKV initializeMMKV:rootDir logLevel:logLevel handler:nil];
}

+ (void)initialize {
    if (self == MMKV.class) {
        g_instanceDic = [[NSMutableDictionary alloc] init];
        g_lock = new mmkv::ThreadLock();
        g_lock->initialize();
    }
}

static BOOL g_hasCalledInitializeMMKV = NO;

+ (NSString *)initializeMMKV:(nullable NSString *)rootDir logLevel:(MMKVLogLevel)logLevel handler:(id<MMKVHandler>)handler {
    if (g_hasCalledInitializeMMKV) {
        MMKVWarning("already called +initializeMMKV before, ignore this request");
        return [self mmkvBasePath];
    }
    [g_callbackHandler release];
    g_callbackHandler = [handler retain];
    mmkv::MMKVHandler *cppHandler = nullptr;
    if (g_callbackHandler) {
        if ([g_callbackHandler respondsToSelector:@selector(mmkvLogWithLevel:file:line:func:message:)]) {
            g_isLogRedirecting = true;
        }
        cppHandler = &g_cppHandler;
    }

    if (rootDir != nil) {
        [g_basePath release];
        g_basePath = [rootDir retain];
    } else {
        [self mmkvBasePath];
    }
    NSAssert(g_basePath.length > 0, @"MMKV not initialized properly, must not call +initializeMMKV: before -application:didFinishLaunchingWithOptions:");
    mmkv::MMKV::initializeMMKV(g_basePath.UTF8String, (mmkv::MMKVLogLevel) logLevel, cppHandler);

    if (g_callbackHandler) {
        mmkv::MMKV::registerHandler(&g_cppHandler);
    }
    
#if defined(MMKV_IOS) && !defined(MMKV_IOS_EXTENSION) && !(TARGET_OS_MACCATALYST)
    // just in case someone forget to set the MMKV_IOS_EXTENSION macro
    if ([[[NSBundle mainBundle] bundlePath] hasSuffix:@".appex"]) {
        g_isRunningInAppExtension = YES;
    }
    if (!g_isRunningInAppExtension) {
        auto appState = [UIApplication sharedApplication].applicationState;
        auto isInBackground = (appState == UIApplicationStateBackground);
        mmkv::MMKV::setIsInBackground(isInBackground);
        MMKVInfo("appState:%ld", (long) appState);

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(didEnterBackground) name:UIApplicationDidEnterBackgroundNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(didBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    }
#endif

    g_hasCalledInitializeMMKV = YES;

    return [self mmkvBasePath];
}

+ (NSString *)initializeMMKV:(nullable NSString *)rootDir groupDir:(NSString *)groupDir logLevel:(MMKVLogLevel)logLevel {
    auto ret = [MMKV initializeMMKV:rootDir logLevel:logLevel handler:nil];

    g_groupPath = [[groupDir stringByAppendingPathComponent:@"mmkv"] retain];
    MMKVInfo("groupDir: %@", g_groupPath);

    return ret;
}

+ (NSString *)initializeMMKV:(nullable NSString *)rootDir groupDir:(NSString *)groupDir logLevel:(MMKVLogLevel)logLevel handler:(nullable id<MMKVHandler>)handler {
    auto ret = [MMKV initializeMMKV:rootDir logLevel:logLevel handler:handler];

    g_groupPath = [[groupDir stringByAppendingPathComponent:@"mmkv"] retain];
    MMKVInfo("groupDir: %@", g_groupPath);

    return ret;
}

// a generic purpose instance
+ (instancetype)defaultMMKV {
    return [MMKV mmkvWithID:(@"" DEFAULT_MMAP_ID) cryptKey:nil aes256:NO rootPath:nil mode:MMKVSingleProcess expectedCapacity:0];
}

+ (nullable instancetype)defaultMMKVWithConfig:(MMKVConfig)config {
    return [MMKV mmkvWithID:(@"" DEFAULT_MMAP_ID) config:config];
}

+ (nullable instancetype)defaultMMKVWithCryptKey:(nullable NSData *)cryptKey {
    return [MMKV mmkvWithID:(@"" DEFAULT_MMAP_ID) cryptKey:cryptKey aes256:NO rootPath:nil mode:MMKVSingleProcess expectedCapacity:0];
}

+ (nullable instancetype)defaultMMKVWithCryptKey:(nullable NSData *)cryptKey aes256:(BOOL)aes256 {
    return [MMKV mmkvWithID:(@"" DEFAULT_MMAP_ID) cryptKey:cryptKey aes256:aes256 rootPath:nil mode:MMKVSingleProcess expectedCapacity:0];
}

// any unique ID (com.tencent.xin.pay, etc)
+ (instancetype)mmkvWithID:(NSString *)mmapID {
    return [MMKV mmkvWithID:mmapID cryptKey:nil aes256:NO rootPath:nil mode:MMKVSingleProcess expectedCapacity:0];
}

+ (nullable instancetype)mmkvWithID:(NSString *)mmapID config:(MMKVConfig)config {
    if (config.rootPath == nil) {
        if (config.mode & MMKVMultiProcess) {
            config.rootPath = g_groupPath;
        }
    }
    return [MMKV doGetWithID:mmapID config:config];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID expectedCapacity:(size_t)expectedCapacity {
    return [MMKV mmkvWithID:mmapID
                   cryptKey:nil
                     aes256:NO
                   rootPath:nil
                       mode:MMKVSingleProcess
           expectedCapacity:expectedCapacity];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID mode:(MMKVMode)mode {
    auto rootPath = (mode & MMKVSingleProcess) ? nil : g_groupPath;
    return [MMKV mmkvWithID:mmapID cryptKey:nil aes256:NO rootPath:rootPath mode:mode expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:nil mode:MMKVSingleProcess expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey aes256:(BOOL)aes256 {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:aes256 rootPath:nil mode:MMKVSingleProcess expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey expectedCapacity:(size_t)expectedCapacity {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:nil mode:MMKVSingleProcess expectedCapacity:expectedCapacity];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey aes256:(BOOL)aes256 expectedCapacity:(size_t)expectedCapacity {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:aes256 rootPath:nil mode:MMKVSingleProcess expectedCapacity:expectedCapacity];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(nullable NSData *)cryptKey mode:(MMKVMode)mode {
    auto rootPath = (mode & MMKVSingleProcess) ? nil : g_groupPath;
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:rootPath mode:mode expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(nullable NSData *)cryptKey aes256:(BOOL)aes256 mode:(MMKVMode)mode {
    auto rootPath = (mode & MMKVSingleProcess) ? nil : g_groupPath;
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:aes256 rootPath:rootPath mode:mode expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID rootPath:(nullable NSString *)rootPath {
    return [MMKV mmkvWithID:mmapID cryptKey:nil aes256:NO rootPath:rootPath mode:MMKVSingleProcess expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID rootPath:(nullable NSString *)rootPath expectedCapacity:(size_t)expectedCapacity {
    return [MMKV mmkvWithID:mmapID cryptKey:nil aes256:NO rootPath:rootPath mode:MMKVSingleProcess expectedCapacity:expectedCapacity];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey rootPath:(nullable NSString *)rootPath {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:rootPath mode:MMKVSingleProcess expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey aes256:(BOOL)aes256 rootPath:(nullable NSString *)rootPath {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:aes256 rootPath:rootPath mode:MMKVSingleProcess expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(nullable NSData *)cryptKey rootPath:(nullable NSString *)rootPath expectedCapacity:(size_t)expectedCapacity {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:rootPath mode:MMKVSingleProcess expectedCapacity:expectedCapacity];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey rootPath:(nullable NSString *)rootPath mode:(MMKVMode)mode {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:rootPath mode:mode expectedCapacity:0];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey rootPath:(nullable NSString *)rootPath mode:(MMKVMode)mode expectedCapacity:(size_t)expectedCapacity {
    return [MMKV mmkvWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:rootPath mode:mode expectedCapacity:expectedCapacity];
}

+ (instancetype)mmkvWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey aes256:(BOOL)aes256 rootPath:(nullable NSString *)rootPath mode:(MMKVMode)mode expectedCapacity:(size_t)expectedCapacity {
    NSAssert(g_hasCalledInitializeMMKV, @"MMKV not initialized properly, must call +initializeMMKV: in main thread before calling any other MMKV methods");
    if (mode & MMKVMultiProcess) {
        if (!rootPath) {
            rootPath = g_groupPath;
        }
        if (!rootPath) {
            MMKVError("Getting a multi-process MMKV [%@] without setting groupDir makes no sense", mmapID);
            MMKV_ASSERT(0);
        }
    }
    return [self doGetWithID:mmapID cryptKey:cryptKey aes256:aes256 rootPath:rootPath mode:mode expectedCapacity:expectedCapacity];
}

+ (instancetype)doGetWithID:(NSString *)mmapID cryptKey:(NSData *)cryptKey aes256:(BOOL)aes256 rootPath:(nullable NSString *)rootPath mode:(MMKVMode)mode expectedCapacity:(size_t)expectedCapacity {
    auto config = MMKVConfigDefault();
    config.mode = mode;
    config.aes256 = aes256;
    config.cryptKey = cryptKey;
    config.rootPath = rootPath;
    config.expectedCapacity = expectedCapacity;

    return [MMKV doGetWithID:mmapID config:config];
}

+ (instancetype)doGetWithID:(NSString *)mmapID config:(const MMKVConfig&)config {
    if (mmapID.length <= 0) {
        return nil;
    }
    SCOPED_LOCK(g_lock);

    NSString *kvKey = [MMKV mmapKeyWithMMapID:mmapID rootPath:config.rootPath];
    MMKV *kv = [g_instanceDic objectForKey:kvKey];
    if (kv == nil) {
        kv = [[MMKV alloc] initWithMMapID:mmapID config:config];
        if (!kv->m_mmkv) {
            [kv release];
            return nil;
        }
        kv->m_mmapKey = kvKey;
        [g_instanceDic setObject:kv forKey:kvKey];
        [kv release];
    }
    kv->m_lastAccessTime = llround([NSDate timeIntervalSinceReferenceDate] * 1000);
    // g_instanceDic owns kv while g_lock is held. Establish an autoreleased
    // ownership handoff before releasing the lock so auto cleanup cannot
    // deallocate the wrapper before an ARC caller retains the return value.
    return [[kv retain] autorelease];
}

- (instancetype)initWithMMapID:(NSString *)mmapID config:(const MMKVConfig&)config {
    if (self = [super init]) {
        mmkv::MMKVConfig cppConfig;
        cppConfig.mode = (mmkv::MMKVMode) config.mode;
        cppConfig.aes256 = config.aes256;

        auto rootPath = config.rootPath;
        string pathTmp;
        if (rootPath.length > 0) {
            pathTmp = rootPath.UTF8String;
        }
        string cryptKeyTmp;
        auto cryptKey = config.cryptKey;
        if (cryptKey.length > 0) {
            cryptKeyTmp = string((char *) cryptKey.bytes, cryptKey.length);
        }
        cppConfig.rootPath = pathTmp.empty() ? nullptr : &pathTmp;
        cppConfig.cryptKey = cryptKeyTmp.empty() ? nullptr : &cryptKeyTmp;

        cppConfig.expectedCapacity = config.expectedCapacity;

        if (config.enableKeyExpire != nil) {
            cppConfig.enableKeyExpire = (config.enableKeyExpire.boolValue == YES);
        }
        cppConfig.expiredInSeconds = config.expiredInSeconds;
        cppConfig.enableCompareBeforeSet = (config.enableCompareBeforeSet == YES);

        if (config.recover != MMKVOnErrorNotSet) {
            cppConfig.recover = (mmkv::MMKVRecoverStrategic) config.recover;
        }

        cppConfig.itemSizeLimit = config.itemSizeLimit;
        cppConfig.rotateIVOnFirstWrite = (config.rotateIVOnFirstWrite == YES);

        m_mmkv = mmkv::MMKV::mmkvWithID(mmapID.UTF8String, cppConfig);
        if (!m_mmkv) {
            return self;
        }
        m_mmapID = [[NSString alloc] initWithUTF8String:m_mmkv->mmapID().c_str()];

#if defined(MMKV_IOS) && !defined(MMKV_IOS_EXTENSION) && !(TARGET_OS_MACCATALYST)
        if (!g_isRunningInAppExtension) {
            [[NSNotificationCenter defaultCenter] addObserver:self
                                                     selector:@selector(onMemoryWarning)
                                                         name:UIApplicationDidReceiveMemoryWarningNotification
                                                       object:nil];
        }
#endif
    }
    return self;
}

- (void)dealloc {
    [self clearMemoryCache];

    [[NSNotificationCenter defaultCenter] removeObserver:self];

    MMKVInfo("dealloc %@", m_mmapID);
    [m_mmapID release];

    if (m_mmkv) {
        m_mmkv->close();
        m_mmkv = nullptr;
    }

    [super dealloc];
}

- (NSString *)mmapID {
    return m_mmapID;
}

#pragma mark - Application state

#if defined(MMKV_IOS) && !defined(MMKV_IOS_EXTENSION) && !(TARGET_OS_MACCATALYST)
- (void)onMemoryWarning {
    MMKVInfo("cleaning on memory warning %@", m_mmapID);

    [self clearMemoryCache];
}

+ (void)didEnterBackground {
    mmkv::MMKV::setIsInBackground(true);
    MMKVInfo("isInBackground:%d", true);
}

+ (void)didBecomeActive {
    mmkv::MMKV::setIsInBackground(false);
    MMKVInfo("isInBackground:%d", false);
}
#endif

- (void)clearAll {
    m_mmkv->clearAll();
}

- (void)clearAllWithKeepingSpace {
    m_mmkv->clearAll(true);
}

- (void)clearMemoryCache {
    if (m_mmkv) {
        m_mmkv->clearMemoryCache();
    }
}

- (void)close {
    // Keep the wrapper alive while removing the dictionary's retain.
    [self retain];
    mmkv::MMKV *kv = nullptr;
    {
        SCOPED_LOCK(g_lock);
        MMKVInfo("closing %@", m_mmapID);

        if ([g_instanceDic objectForKey:m_mmapKey] == self) {
            [g_instanceDic removeObjectForKey:m_mmapKey];
        }
        kv = m_mmkv;
        m_mmkv = nullptr;
    }
    if (kv) {
        kv->close();
    }
    [self release];
}

- (void)trim {
    m_mmkv->trim();
}

- (size_t)importFrom:(MMKV *)src {
    if (!src) {
        return 0;
    }
    return m_mmkv->importFrom(src->m_mmkv);
}

#pragma mark - encryption & decryption

#ifndef MMKV_DISABLE_CRYPT

- (nullable NSData *)cryptKey {
    auto str = m_mmkv->cryptKey();
    if (str.length() > 0) {
        return [NSData dataWithBytes:str.data() length:str.length()];
    }
    return nil;
}

- (BOOL)reKey:(nullable NSData *)newKey {
    return [self reKey:newKey aes256:NO];
}

- (BOOL)reKey:(nullable NSData *)newKey aes256:(BOOL)aes256 {
    string key;
    if (newKey.length > 0) {
        key = string((char *) newKey.bytes, newKey.length);
    }
    return m_mmkv->reKey(key, aes256);
}

- (void)checkReSetCryptKey:(nullable NSData *)cryptKey {
    [self  checkReSetCryptKey:cryptKey aes256:NO];
}

- (void)checkReSetCryptKey:(nullable NSData *)cryptKey aes256:(BOOL)aes256 {
    if (cryptKey.length > 0) {
        string key = string((char *) cryptKey.bytes, cryptKey.length);
        m_mmkv->checkReSetCryptKey(&key, aes256);
    } else {
        m_mmkv->checkReSetCryptKey(nullptr, aes256);
    }
}

#else

- (nullable NSData *)cryptKey {
    return nil;
}

- (BOOL)reKey:(nullable NSData *)newKey {
    return NO;
}

- (BOOL)reKey:(nullable NSData *)newKey aes256:(BOOL)aes256 {
    return NO;
}

- (void)checkReSetCryptKey:(nullable NSData *)cryptKey {
}

- (void)checkReSetCryptKey:(nullable NSData *)cryptKey aes256:(BOOL)aes256 {
}

#endif // MMKV_DISABLE_CRYPT

#pragma mark - set & get

- (BOOL)setObject:(nullable NSObject<NSCoding> *)object forKey:(NSString *)key {
    return m_mmkv->set(object, key);
}

- (BOOL)setObject:(nullable NSObject<NSCoding> *)object forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return m_mmkv->set(object, key, seconds);
}

- (BOOL)setBool:(BOOL)value forKey:(NSString *)key {
    return m_mmkv->set((bool) value, key);
}

- (BOOL)setBool:(BOOL)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return m_mmkv->set((bool) value, key, seconds);
}

- (BOOL)setInt32:(int32_t)value forKey:(NSString *)key {
    return m_mmkv->set(value, key);
}

- (BOOL)setInt32:(int32_t)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return m_mmkv->set(value, key, seconds);
}

- (BOOL)setUInt32:(uint32_t)value forKey:(NSString *)key {
    return m_mmkv->set(value, key);
}

- (BOOL)setUInt32:(uint32_t)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return m_mmkv->set(value, key, seconds);
}

- (BOOL)setInt64:(int64_t)value forKey:(NSString *)key {
    return m_mmkv->set(value, key);
}

- (BOOL)setInt64:(int64_t)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return m_mmkv->set(value, key, seconds);
}

- (BOOL)setUInt64:(uint64_t)value forKey:(NSString *)key {
    return m_mmkv->set(value, key);
}

- (BOOL)setUInt64:(uint64_t)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return m_mmkv->set(value, key, seconds);
}

- (BOOL)setFloat:(float)value forKey:(NSString *)key {
    return m_mmkv->set(value, key);
}

- (BOOL)setFloat:(float)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return m_mmkv->set(value, key, seconds);
}

- (BOOL)setDouble:(double)value forKey:(NSString *)key {
    return m_mmkv->set(value, key);
}

- (BOOL)setDouble:(double)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return m_mmkv->set(value, key, seconds);
}

- (BOOL)setString:(NSString *)value forKey:(NSString *)key {
    return [self setObject:value forKey:key];
}

- (BOOL)setString:(NSString *)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return [self setObject:value forKey:key expireDuration:seconds];
}

- (BOOL)setDate:(NSDate *)value forKey:(NSString *)key {
    return [self setObject:value forKey:key];
}

- (BOOL)setDate:(NSDate *)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return [self setObject:value forKey:key expireDuration:seconds];
}

- (BOOL)setData:(NSData *)value forKey:(NSString *)key {
    return [self setObject:value forKey:key];
}

- (BOOL)setData:(NSData *)value forKey:(NSString *)key expireDuration:(uint32_t)seconds {
    return [self setObject:value forKey:key expireDuration:seconds];
}

- (id)getObjectOfClass:(Class)cls forKey:(NSString *)key {
    return m_mmkv->getObject(key, cls);
}

- (BOOL)getBoolForKey:(NSString *)key {
    return [self getBoolForKey:key defaultValue:FALSE hasValue:nil];
}
- (BOOL)getBoolForKey:(NSString *)key defaultValue:(BOOL)defaultValue {
    return [self getBoolForKey:key defaultValue:defaultValue hasValue:nil];
}
- (BOOL)getBoolForKey:(NSString *)key defaultValue:(BOOL)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    return m_mmkv->getBool(key, defaultValue, (bool *) hasValue);
}

- (int32_t)getInt32ForKey:(NSString *)key {
    return [self getInt32ForKey:key defaultValue:0 hasValue:nil];
}
- (int32_t)getInt32ForKey:(NSString *)key defaultValue:(int32_t)defaultValue {
    return [self getInt32ForKey:key defaultValue:defaultValue hasValue:nil];
}
- (int32_t)getInt32ForKey:(NSString *)key defaultValue:(int32_t)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    return m_mmkv->getInt32(key, defaultValue, (bool *) hasValue);
}

- (uint32_t)getUInt32ForKey:(NSString *)key {
    return [self getUInt32ForKey:key defaultValue:0 hasValue:nil];
}
- (uint32_t)getUInt32ForKey:(NSString *)key defaultValue:(uint32_t)defaultValue {
    return [self getUInt32ForKey:key defaultValue:defaultValue hasValue:nil];
}
- (uint32_t)getUInt32ForKey:(NSString *)key defaultValue:(uint32_t)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    return m_mmkv->getUInt32(key, defaultValue, (bool *) hasValue);
}

- (int64_t)getInt64ForKey:(NSString *)key {
    return [self getInt64ForKey:key defaultValue:0 hasValue:nil];
}
- (int64_t)getInt64ForKey:(NSString *)key defaultValue:(int64_t)defaultValue {
    return [self getInt64ForKey:key defaultValue:defaultValue hasValue:nil];
}
- (int64_t)getInt64ForKey:(NSString *)key defaultValue:(int64_t)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    return m_mmkv->getInt64(key, defaultValue, (bool *) hasValue);
}

- (uint64_t)getUInt64ForKey:(NSString *)key {
    return [self getUInt64ForKey:key defaultValue:0 hasValue:nil];
}
- (uint64_t)getUInt64ForKey:(NSString *)key defaultValue:(uint64_t)defaultValue {
    return [self getUInt64ForKey:key defaultValue:defaultValue hasValue:nil];
}
- (uint64_t)getUInt64ForKey:(NSString *)key defaultValue:(uint64_t)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    return m_mmkv->getUInt64(key, defaultValue, (bool *) hasValue);
}

- (float)getFloatForKey:(NSString *)key {
    return [self getFloatForKey:key defaultValue:0 hasValue:nil];
}
- (float)getFloatForKey:(NSString *)key defaultValue:(float)defaultValue {
    return [self getFloatForKey:key defaultValue:defaultValue hasValue:nil];
}
- (float)getFloatForKey:(NSString *)key defaultValue:(float)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    return m_mmkv->getFloat(key, defaultValue, (bool *) hasValue);
}

- (double)getDoubleForKey:(NSString *)key {
    return [self getDoubleForKey:key defaultValue:0 hasValue:nil];
}
- (double)getDoubleForKey:(NSString *)key defaultValue:(double)defaultValue {
    return [self getDoubleForKey:key defaultValue:defaultValue hasValue:nil];
}
- (double)getDoubleForKey:(NSString *)key defaultValue:(double)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    return m_mmkv->getDouble(key, defaultValue, (bool *) hasValue);
}

- (nullable NSString *)getStringForKey:(NSString *)key {
    return [self getStringForKey:key defaultValue:nil hasValue:nil];
}
- (nullable NSString *)getStringForKey:(NSString *)key defaultValue:(nullable NSString *)defaultValue {
    return [self getStringForKey:key defaultValue:defaultValue hasValue:nil];
}
- (nullable NSString *)getStringForKey:(NSString *)key defaultValue:(nullable NSString *)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    if (key.length <= 0) {
        if (hasValue != nil) {
            *hasValue = false;
        }
        return defaultValue;
    }
    NSString *valueString = [self getObjectOfClass:NSString.class forKey:key];
    if (!valueString) {
        if (hasValue != nil) {
            *hasValue = false;
        }
        valueString = defaultValue;
    } else if (hasValue != nil) {
        *hasValue = true;
    }
    return valueString;
}

- (nullable NSDate *)getDateForKey:(NSString *)key {
    return [self getDateForKey:key defaultValue:nil hasValue:nil];
}
- (nullable NSDate *)getDateForKey:(NSString *)key defaultValue:(nullable NSDate *)defaultValue {
    return [self getDateForKey:key defaultValue:defaultValue hasValue:nil];
}
- (nullable NSDate *)getDateForKey:(NSString *)key defaultValue:(nullable NSDate *)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    if (key.length <= 0) {
        if (hasValue != nil) {
            *hasValue = false;
        }
        return defaultValue;
    }
    NSDate *valueDate = [self getObjectOfClass:NSDate.class forKey:key];
    if (!valueDate) {
        if (hasValue != nil) {
            *hasValue = false;
        }
        valueDate = defaultValue;
    } else if (hasValue != nil) {
        *hasValue = true;
    }
    return valueDate;
}

- (nullable NSData *)getDataForKey:(NSString *)key {
    return [self getDataForKey:key defaultValue:nil];
}
- (nullable NSData *)getDataForKey:(NSString *)key defaultValue:(nullable NSData *)defaultValue {
    return [self getDataForKey:key defaultValue:defaultValue hasValue:nil];
}
- (nullable NSData *)getDataForKey:(NSString *)key defaultValue:(nullable NSData *)defaultValue hasValue:(MMKV_OUT BOOL *)hasValue {
    if (key.length <= 0) {
        if (hasValue != nil) {
            *hasValue = false;
        }
        return defaultValue;
    }
    NSData *valueData = [self getObjectOfClass:NSData.class forKey:key];
    if (!valueData) {
        if (hasValue != nil) {
            *hasValue = false;
        }
        valueData = defaultValue;
    } else if (hasValue != nil) {
        *hasValue = true;
    }
    return valueData;
}

- (size_t)getValueSizeForKey:(NSString *)key actualSize:(BOOL)actualSize {
    return m_mmkv->getValueSize(key, actualSize);
}

- (int32_t)writeValueForKey:(NSString *)key toBuffer:(NSMutableData *)buffer {
    return m_mmkv->writeValueToBuffer(key, buffer.mutableBytes, static_cast<int32_t>(buffer.length));
}

#pragma mark - enumerate

- (BOOL)containsKey:(NSString *)key {
    return m_mmkv->containsKey(key);
}

- (size_t)count {
    return m_mmkv->count();
}

- (size_t)totalSize {
    return m_mmkv->totalSize();
}

- (size_t)actualSize {
    return m_mmkv->actualSize();
}

+ (size_t)pageSize {
    return mmkv::DEFAULT_MMAP_SIZE;
}

+ (NSString *)version {
    return [NSString stringWithCString:MMKV_VERSION encoding:NSASCIIStringEncoding];
}

- (void)enumerateKeys:(void (^)(NSString *key, BOOL *stop))block {
    m_mmkv->enumerateKeys(block);
}

- (void)enumerateNonExpiredKeys:(void (^)(NSString *key, BOOL *stop))block {
    m_mmkv->enumerateKeys(block, true);
}

- (NSArray *)allKeys {
    return m_mmkv->allKeysObjC();
}

- (size_t)countNonExpiredKeys {
    return m_mmkv->count(true);
}

- (NSArray *)allNonExpiredKeys {
    return m_mmkv->allKeysObjC(true);
}

- (BOOL)enableAutoKeyExpire:(uint32_t)expiredInSeconds {
    if (m_mmkv->isCompareBeforeSetEnabled()) {
        MMKVWarning("enableCompareBeforeSet will be invalid when Expiration is on");
#if DEBUG
        MMKV_ASSERT(0);
#endif
    }
    return m_mmkv->enableAutoKeyExpire(expiredInSeconds);
}

- (BOOL)disableAutoKeyExpire {
    return m_mmkv->disableAutoKeyExpire();
}

- (uint32_t)getExpireTimeForKey:(NSString *)key {
    return m_mmkv->getExpireTimeForKey(key);
}

- (BOOL)enableCompareBeforeSet {
    if (m_mmkv->isExpirationEnabled()) {
        MMKVWarning("enableCompareBeforeSet is invalid when Expiration is on");
#if DEBUG
        MMKV_ASSERT(0);
#endif
        return NO;
    }
    if (m_mmkv->isEncryptionEnabled()) {
        MMKVWarning("enableCompareBeforeSet is invalid when key encryption is on");
#if DEBUG
        MMKV_ASSERT(0);
#endif
        return NO;
    }

    return m_mmkv->enableCompareBeforeSet();
}

- (BOOL)disableCompareBeforeSet {
    return m_mmkv->disableCompareBeforeSet();
}

- (void)removeValueForKey:(NSString *)key {
    m_mmkv->removeValueForKey(key);
}

- (void)removeValuesForKeys:(NSArray *)arrKeys {
    m_mmkv->removeValuesForKeys(arrKeys);
}

- (void)sync {
    m_mmkv->sync(mmkv::MMKV_SYNC);
}

- (void)async {
    m_mmkv->sync(mmkv::MMKV_ASYNC);
}

- (void)checkContentChanged {
    m_mmkv->checkContentChanged();
}

- (BOOL)isMultiProcess {
    return m_mmkv->isMultiProcess();
}

- (BOOL)isReadOnly {
    return m_mmkv->isReadOnly();
}

- (mmkv::MMKV *)cppInstance {
    return m_mmkv;
}

+ (void)onAppTerminate {
    g_lock->lock();

    // make sure no further call will go into m_mmkv
    [g_instanceDic enumerateKeysAndObjectsUsingBlock:^(id _Nonnull key, MMKV *_Nonnull mmkv, BOOL *_Nonnull stop) {
        mmkv->m_mmkv = nullptr;
    }];
    [g_instanceDic release];
    g_instanceDic = nil;

    [g_basePath release];
    g_basePath = nil;

    [g_groupPath release];
    g_groupPath = nil;

    mmkv::MMKV::onExit();

    g_lock->unlock();
    delete g_lock;
    g_lock = nullptr;
}

static bool g_isAutoCleanUpEnabled = false;
static uint32_t g_maxIdleMS = 0;
constexpr int DoCleanUpDurationMS = 2 * 1000;
static dispatch_source_t g_autoCleanUpTimer = nullptr;
static AutoCleanInfoQueue_t g_cleanQueue = {};

+ (void)enableAutoCleanUp:(uint32_t)maxIdleMinutes {
    MMKVInfo("enable auto clean up with maxIdleMinutes:%zu", maxIdleMinutes);
    SCOPED_LOCK(g_lock);

    g_isAutoCleanUpEnabled = true;
    g_maxIdleMS = maxIdleMinutes * 60 * 1000;

    if (!g_autoCleanUpTimer) {
        g_autoCleanUpTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
        dispatch_source_set_event_handler(g_autoCleanUpTimer, ^{
            [MMKV tryAutoCleanUpInstances];
        });
    } else {
        dispatch_suspend(g_autoCleanUpTimer);
    }
    dispatch_source_set_timer(g_autoCleanUpTimer,
                              dispatch_time(DISPATCH_TIME_NOW, g_maxIdleMS * NSEC_PER_MSEC),
                              g_maxIdleMS * NSEC_PER_MSEC,
                              0);
    dispatch_resume(g_autoCleanUpTimer);
}

+ (void)disableAutoCleanUp {
    MMKVInfo("disable auto clean up");
    SCOPED_LOCK(g_lock);

    g_isAutoCleanUpEnabled = false;
    g_maxIdleMS = 0;

    if (g_autoCleanUpTimer) {
        dispatch_source_cancel(g_autoCleanUpTimer);
        dispatch_release(g_autoCleanUpTimer);
        g_autoCleanUpTimer = nullptr;
    }
}

/// clean up mmkv instance that not been access lately
///   There are two phases of auto clean:
///   1. check-cleanup phase with longer duration: CleanUpDurationMS
///   2. do-cleanup phase with faster duration: DoCleanUpDurationSecends
+ (void)tryAutoCleanUpInstances {
    SCOPED_LOCK(g_lock);

#if defined(MMKV_IOS) && !(TARGET_OS_MACCATALYST)
    if (mmkv::MMKV::isInBackground()) {
        MMKVInfo("don't cleanup in background, might just wakeup from suspend");
        return;
    }
#endif

    const uint64_t now = llround([NSDate timeIntervalSinceReferenceDate] * 1000);

    // mark that we were once in do-cleanup phase and maybe needs reset timer
    bool inDoCleanupPhase = !g_cleanQueue.empty();
    while (!g_cleanQueue.empty()) {
        auto &info = g_cleanQueue.top();
        auto mmkv = (MMKV *) [g_instanceDic objectForKey:info.m_key];
        if (mmkv) {
            if (mmkv->m_mmkv->try_lock_thread()) {
                // check m_lastAccessTime again
                if (mmkv->m_lastAccessTime + g_maxIdleMS <= now && mmkv.retainCount == 1) {
                    // clean one at a time, prevent from holding g_lock for too long
                    @autoreleasepool {
                        MMKVInfo("auto cleanup mmkv [%@], m_time: %llu", info.m_key, info.m_time);
                        [g_instanceDic removeObjectForKey:info.m_key];
                        g_cleanQueue.pop();
                        // enumerate & check again if hit the bottom
                        if (g_cleanQueue.empty()) {
                            break;
                        }
                        return;
                    }
                }
                MMKVInfo("ignore auto cleanup mmkv [%@], m_lastAccessTime: %llu", info.m_key, mmkv->m_lastAccessTime);
                mmkv->m_mmkv->unlock_thread();
            }
            // if we reach here, it's must have been access by someone, ignore it
            g_cleanQueue.pop();
        } else {
            // someone else has closed it
            MMKVInfo("ignore already closed mmkv [%@]", info.m_key);
            g_cleanQueue.pop();
        }
    }

    [g_instanceDic enumerateKeysAndObjectsUsingBlock:^(id _Nonnull key, id _Nonnull obj, BOOL *_Nonnull stop) {
        auto mmkv = (MMKV *) obj;
        if (mmkv->m_lastAccessTime + g_maxIdleMS <= now && mmkv.retainCount == 1) {
            MMKVInfo("adding to cleanup queue mmkv [%@], m_lastAccessTime: %llu", key, mmkv->m_lastAccessTime);
            g_cleanQueue.emplace((NSString *) key, mmkv->m_lastAccessTime);
        }
    }];

    if (g_autoCleanUpTimer) {
        if (!inDoCleanupPhase && !g_cleanQueue.empty()) {
            MMKVInfo("switch to do-cleanup phase with faster duration");
            dispatch_source_set_timer(g_autoCleanUpTimer,
                                      dispatch_time(DISPATCH_TIME_NOW, DoCleanUpDurationMS * NSEC_PER_MSEC),
                                      DoCleanUpDurationMS * NSEC_PER_MSEC,
                                      60 * NSEC_PER_SEC);
        } else if (inDoCleanupPhase && g_cleanQueue.empty()) {
            MMKVInfo("switch back to check-cleanup phase with longer duration");
            dispatch_source_set_timer(g_autoCleanUpTimer,
                                      dispatch_time(DISPATCH_TIME_NOW, g_maxIdleMS * NSEC_PER_MSEC),
                                      g_maxIdleMS * NSEC_PER_MSEC,
                                      60 * NSEC_PER_SEC);
        }
    }
}

+ (NSString *)mmkvBasePath {
    if (g_basePath.length > 0) {
        return g_basePath;
    }

#if TARGET_OS_TV
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
#else
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
#endif
    NSString *documentPath = (NSString *) [paths firstObject];
    if ([documentPath length] > 0) {
        g_basePath = [[documentPath stringByAppendingPathComponent:@"mmkv"] retain];
        return g_basePath;
    } else {
        return @"";
    }
}

+ (void)setMMKVBasePath:(NSString *)basePath {
    if (basePath.length > 0) {
        [g_basePath release];
        g_basePath = [basePath retain];
        [MMKV initializeMMKV:basePath];

        // still warn about it
        g_hasCalledInitializeMMKV = NO;

        MMKVInfo("set MMKV base path to: %@", g_basePath);
    }
}

+ (NSString *)mmkvGroupPath {
    return g_groupPath;
}

- (void)setValue:(nullable id)value forKey:(NSString *)key {
    [super setValue:value forKey:key];
}

- (void)setValue:(nullable id)value forKeyPath:(NSString *)keyPath {
    [super setValue:value forKeyPath:keyPath];
}

static NSString *md5(NSString *value) {
    uint8_t md[CC_MD5_DIGEST_LENGTH] = {};
    char tmp[3] = {}, buf[33] = {};
    auto data = [value dataUsingEncoding:NSUTF8StringEncoding];
    CC_MD5((uint8_t *) data.bytes, data.length, md);
    for (auto ch : md) {
        snprintf(tmp, sizeof(tmp), "%2.2x", ch);
        strcat(buf, tmp);
    }
    return [NSString stringWithCString:buf encoding:NSASCIIStringEncoding];
}

+ (NSString *)mmapKeyWithMMapID:(NSString *)mmapID rootPath:(nullable NSString *)rootPath {
    NSString *string = nil;
    if ([rootPath length] > 0 && [rootPath isEqualToString:[MMKV mmkvBasePath]] == NO) {
        string = md5([rootPath stringByAppendingPathComponent:mmapID]);
    } else {
        string = mmapID;
    }
    MMKVDebug("mmapKey: %@", string);
    return string;
}

+ (BOOL)isFileValid:(NSString *)mmapID {
    return [self isFileValid:mmapID rootPath:nil];
}

+ (BOOL)isFileValid:(NSString *)mmapID rootPath:(nullable NSString *)path {
    if (mmapID.length > 0) {
        if (path.length > 0) {
            string rootPath(path.UTF8String);
            return mmkv::MMKV::isFileValid(mmapID.UTF8String, &rootPath);
        } else {
            return mmkv::MMKV::isFileValid(mmapID.UTF8String, nullptr);
        }
    }
    return NO;
}

#pragma mark - backup & restore

+ (BOOL)backupOneMMKV:(NSString *)mmapID rootPath:(nullable NSString *)path toDirectory:(NSString *)dstDir {
    if (path.length > 0) {
        string rootPath(path.UTF8String);
        return mmkv::MMKV::backupOneToDirectory(mmapID.UTF8String, dstDir.UTF8String, &rootPath);
    }
    return mmkv::MMKV::backupOneToDirectory(mmapID.UTF8String, dstDir.UTF8String);
}

+ (BOOL)restoreOneMMKV:(NSString *)mmapID rootPath:(nullable NSString *)path fromDirectory:(NSString *)srcDir {
    if (path.length > 0) {
        string rootPath(path.UTF8String);
        return mmkv::MMKV::restoreOneFromDirectory(mmapID.UTF8String, srcDir.UTF8String, &rootPath);
    }
    return mmkv::MMKV::restoreOneFromDirectory(mmapID.UTF8String, srcDir.UTF8String);
}

+ (size_t)backupAll:(nullable NSString *)path toDirectory:(NSString *)dstDir {
    if (path.length > 0) {
        string rootPath(path.UTF8String);
        return mmkv::MMKV::backupAllToDirectory(dstDir.UTF8String, &rootPath);
    }
    return mmkv::MMKV::backupAllToDirectory(dstDir.UTF8String);
}

+ (size_t)restoreAll:(nullable NSString *)path fromDirectory:(NSString *)srcDir {
    if (path.length > 0) {
        string rootPath(path.UTF8String);
        return mmkv::MMKV::restoreAllFromDirectory(srcDir.UTF8String, &rootPath);
    }
    return mmkv::MMKV::restoreAllFromDirectory(srcDir.UTF8String);
}

+ (BOOL)backupMultiProcessMMKV:(NSString *)mmapID toDirectory:(NSString *)dstDir {
    if (!g_groupPath) {
        MMKVError("Backup a multi-process MMKV [%@] without setting groupDir makes no sense", mmapID);
        MMKV_ASSERT(0);
    }
    return [MMKV backupOneMMKV:mmapID rootPath:g_groupPath toDirectory:dstDir];
}

+ (BOOL)restoreMultiProcessMMKV:(NSString *)mmapID fromDirectory:(NSString *)srcDir {
    if (!g_groupPath) {
        MMKVError("Restore a multi-process MMKV [%@] without setting groupDir makes no sense", mmapID);
        MMKV_ASSERT(0);
    }
    return [MMKV restoreOneMMKV:mmapID rootPath:g_groupPath fromDirectory:srcDir];
}

+ (size_t)backupAllMultiProcessToDirectory:(NSString *)dstDir {
    if (!g_groupPath) {
        MMKVError("Backup multi-process MMKV without setting groupDir makes no sense.");
        MMKV_ASSERT(0);
    }
    return [MMKV backupAll:g_groupPath toDirectory:dstDir];
}

+ (size_t)restoreAllMultiProcessFromDirectory:(NSString *)srcDir {
    if (!g_groupPath) {
        MMKVError("Restore multi-process MMKV without setting groupDir makes no sense.");
        MMKV_ASSERT(0);
    }
    return [MMKV restoreAll:g_groupPath fromDirectory:srcDir];
}

#pragma mark - handler

+ (void)registerHandler:(id<MMKVHandler>)handler {
    SCOPED_LOCK(g_lock);
    [g_callbackHandler release];
    g_callbackHandler = [handler retain];

    if (g_callbackHandler) {
        if ([g_callbackHandler respondsToSelector:@selector(mmkvLogWithLevel:file:line:func:message:)]) {
            g_isLogRedirecting = true;
        }
        mmkv::MMKV::registerHandler(&g_cppHandler);
    } else {
        g_isLogRedirecting = false;
        mmkv::MMKV::unRegisterHandler();
    }
}

+ (void)unregisterHandler {
    SCOPED_LOCK(g_lock);

    g_isLogRedirecting = false;
    [g_callbackHandler release];
    g_callbackHandler = nil;

    mmkv::MMKV::unRegisterHandler();
}

+ (void)unregiserHandler {
    // Kept for backward compatibility; delegates to the correctly-spelled
    // +unregisterHandler introduced in v2.4.1.
    [MMKV unregisterHandler];
}

+ (void)setLogLevel:(MMKVLogLevel)logLevel {
    mmkv::MMKV::setLogLevel((mmkv::MMKVLogLevel) logLevel);
}

- (uint64_t)migrateFromUserDefaultsDictionaryRepresentation:(NSDictionary *)dic {
    if (dic.count <= 0) {
        MMKVInfo("migrate data fail, dic is nil or empty");
        return 0;
    }
    @autoreleasepool {
        __block uint64_t count = 0;
        [dic enumerateKeysAndObjectsUsingBlock:^(id _Nonnull key, id _Nonnull obj, BOOL *_Nonnull stop) {
            if ([key isKindOfClass:[NSString class]]) {
                NSString *stringKey = key;
                if ([MMKV tranlateData:obj key:stringKey kv:self]) {
                    count++;
                }
            } else {
                MMKVWarning("unknown type of key:%@", key);
            }
        }];
        return count;
    }
}

+ (BOOL)tranlateData:(id)obj key:(NSString *)key kv:(MMKV *)kv {
    if ([obj isKindOfClass:[NSString class]]) {
        return [kv setString:obj forKey:key];
    } else if ([obj isKindOfClass:[NSData class]]) {
        return [kv setData:obj forKey:key];
    } else if ([obj isKindOfClass:[NSDate class]]) {
        return [kv setDate:obj forKey:key];
    } else if ([obj isKindOfClass:[NSNumber class]]) {
        NSNumber *num = obj;
        CFNumberType numberType = CFNumberGetType((CFNumberRef) obj);
        switch (numberType) {
            case kCFNumberCharType:
            case kCFNumberSInt8Type:
            case kCFNumberSInt16Type:
            case kCFNumberSInt32Type:
            case kCFNumberIntType:
            case kCFNumberShortType:
                return [kv setInt32:num.intValue forKey:key];
            case kCFNumberSInt64Type:
            case kCFNumberLongType:
            case kCFNumberNSIntegerType:
            case kCFNumberLongLongType:
                return [kv setInt64:num.longLongValue forKey:key];
            case kCFNumberFloat32Type:
                return [kv setFloat:num.floatValue forKey:key];
            case kCFNumberFloat64Type:
            case kCFNumberDoubleType:
                return [kv setDouble:num.doubleValue forKey:key];
            default:
                MMKVWarning("unknown number type:%ld, key:%@", (long) numberType, key);
                return NO;
        }
    } else if ([obj isKindOfClass:[NSArray class]] || [obj isKindOfClass:[NSDictionary class]]) {
        return [kv setObject:obj forKey:key];
    } else {
        MMKVWarning("unknown type of key:%@", key);
    }
    return NO;
}

+ (BOOL)removeStorage:(NSString *)mmapID rootPath:(nullable NSString *)path NS_SWIFT_NAME(removeStorage(for:rootPath:)) {
    SCOPED_LOCK(g_lock);
    NSString *kvKey = [MMKV mmapKeyWithMMapID:mmapID rootPath:path];
    MMKV *kv = [[g_instanceDic objectForKey:kvKey] retain];
    if (kv != nil) {
        [g_instanceDic removeObjectForKey:kvKey];
        if (kv.retainCount > 1) {
            MMKVWarning("There's still reference on this kv: %@", mmapID);
            // we can't wait for dealloc
            kv->m_mmkv = nullptr;
        }
        [kv release];
    }

    if (mmapID.length > 0) {
        if (path.length > 0) {
            string rootPath(path.UTF8String);
            return mmkv::MMKV::removeStorage(mmapID.UTF8String, &rootPath);
        } else {
            return mmkv::MMKV::removeStorage(mmapID.UTF8String, nullptr);
        }
    }
    return NO;
}

+ (BOOL)removeStorage:(NSString *)mmapID mode:(MMKVMode)mode NS_SWIFT_NAME(removeStorage(for:mode:)) {
    auto rootPath = (mode & MMKVSingleProcess) ? nil : g_groupPath;
    return [self removeStorage:mmapID rootPath:rootPath];
}

+ (BOOL)checkExist:(NSString *)mmapID rootPath:(nullable NSString *)path NS_SWIFT_NAME(checkExist(for:rootPath:)) {
    if (mmapID.length > 0) {
        if (path.length > 0) {
            string rootPath(path.UTF8String);
            return mmkv::MMKV::checkExist(mmapID.UTF8String, &rootPath);
        } else {
            return mmkv::MMKV::checkExist(mmapID.UTF8String, nullptr);
        }
    }
    return NO;
}

+ (BOOL)checkExist:(NSString *)mmapID mode:(MMKVMode)mode NS_SWIFT_NAME(checkExist(for:mode:)) {
    auto rootPath = (mode & MMKVSingleProcess) ? nil : g_groupPath;
    return [self checkExist:mmapID rootPath:rootPath];
}

+ (MMKVNameSpace *)nameSpace:(NSString *)rootPath {
    mmkv::MMKV::nameSpace(rootPath.UTF8String);
    return [[[MMKVNameSpace alloc] initWith:rootPath] autorelease];
}

+ (MMKVNameSpace *)defaultNameSpace {
    if (!g_hasCalledInitializeMMKV) {
        MMKVWarning("MMKV not initialized properly, must call +initializeMMKV: in main thread before calling any other MMKV methods");
        return nil;
    }
    return [[[MMKVNameSpace alloc] initWith:[self mmkvBasePath]] autorelease];
}

@end

#pragma  mark - MMKVNameSpace

@implementation MMKVNameSpace {
    NSString *_rootPath;
    string *m_rootPath;
}

- (instancetype)initWith:(NSString *)path {
    if (self = [super init]) {
        _rootPath = [path retain];
        m_rootPath = nullptr;
    }
    return self;
}

- (void) dealloc {
    [_rootPath release];
    _rootPath = nil;

    delete m_rootPath;
    m_rootPath = nullptr;

    [super dealloc];
}

- (NSString *)rootPath {
    return _rootPath;
}

- (string *)strRootPath {
    if (!m_rootPath) {
        m_rootPath = new string(_rootPath.UTF8String);
    }
    return m_rootPath;
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID {
    return [MMKV doGetWithID:mmapID cryptKey:nil aes256:NO rootPath:_rootPath mode:MMKVSingleProcess expectedCapacity:0];
}

- (nullable MMKV *)mmkvWithID:(NSString *)mmapID config:(MMKVConfig)config NS_SWIFT_NAME(init(mmapID:config:)) {
    config.rootPath = _rootPath;
    return [MMKV doGetWithID:mmapID config:config];
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID cryptKey:(nullable NSData *)cryptKey {
    return [MMKV doGetWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:_rootPath mode:MMKVSingleProcess expectedCapacity:0];
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID cryptKey:(nullable NSData *)cryptKey aes256:(BOOL)aes256 {
    return [MMKV doGetWithID:mmapID cryptKey:cryptKey aes256:aes256 rootPath:_rootPath mode:MMKVSingleProcess expectedCapacity:0];
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID mode:(MMKVMode)mode {
    return [MMKV doGetWithID:mmapID cryptKey:nil aes256:NO rootPath:_rootPath mode:mode expectedCapacity:0];
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID cryptKey:(nullable NSData *)cryptKey mode:(MMKVMode)mode {
    return [MMKV doGetWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:_rootPath mode:mode expectedCapacity:0];
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID cryptKey:(nullable NSData *)cryptKey aes256:(BOOL)aes256 mode:(MMKVMode)mode {
    return [MMKV doGetWithID:mmapID cryptKey:cryptKey aes256:aes256 rootPath:_rootPath mode:mode expectedCapacity:0];
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID expectedCapacity:(size_t)expectedCapacity {
    return [MMKV doGetWithID:mmapID cryptKey:nil aes256:NO rootPath:_rootPath mode:MMKVSingleProcess expectedCapacity:expectedCapacity];
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID cryptKey:(nullable NSData *)cryptKey expectedCapacity:(size_t)expectedCapacity {
    return [MMKV doGetWithID:mmapID cryptKey:cryptKey aes256:NO rootPath:_rootPath mode:MMKVSingleProcess expectedCapacity:expectedCapacity];
}

- (nullable MMKV *)mmkvWithID:(nonnull NSString *)mmapID cryptKey:(nullable NSData *)cryptKey aes256:(BOOL)aes256 expectedCapacity:(size_t)expectedCapacity {
    return [MMKV doGetWithID:mmapID cryptKey:cryptKey aes256:aes256 rootPath:_rootPath mode:MMKVSingleProcess expectedCapacity:expectedCapacity];
}

- (BOOL)backupOneMMKV:(NSString *)mmapID toDirectory:(NSString *)dstDir {
    return mmkv::MMKV::backupOneToDirectory(mmapID.UTF8String, dstDir.UTF8String, [self strRootPath]);
}

- (BOOL)restoreOneMMKV:(NSString *)mmapID fromDirectory:(NSString *)srcDir {
    return mmkv::MMKV::restoreOneFromDirectory(mmapID.UTF8String, srcDir.UTF8String, [self strRootPath]);
}

- (size_t)backupAllToDirectory:(NSString *)dstDir {
    return mmkv::MMKV::backupAllToDirectory(dstDir.UTF8String, [self strRootPath]);
}

- (size_t)restoreAllFromDirectory:(NSString *)srcDir {
    return mmkv::MMKV::restoreAllFromDirectory(srcDir.UTF8String, [self strRootPath]);
}

- (BOOL)isFileValid:(NSString *)mmapID {
    return mmkv::MMKV::isFileValid(mmapID.UTF8String, [self strRootPath]);
}

- (BOOL)removeStorage:(NSString *)mmapID {
    return mmkv::MMKV::removeStorage(mmapID.UTF8String, [self strRootPath]);
}

- (BOOL)checkExist:(NSString *)mmapID {
    return mmkv::MMKV::checkExist(mmapID.UTF8String, [self strRootPath]);
}

@end
