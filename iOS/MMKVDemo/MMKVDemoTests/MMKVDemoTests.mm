/*
 * Tencent is pleased to support the open source community by making
 * MMKV available.
 *
 * Copyright (C) 2018 THL A29 Limited, a Tencent company.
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

#import <MMKV/MMKV.h>
#import <XCTest/XCTest.h>
#import <numeric>

using namespace std;

#define KeyNotExist @"KeyNotExist"

@interface MMKV (AutoCleanupTesting)
+ (void)tryAutoCleanUpInstances;
@end

@interface MockNSCoding : NSObject <NSCoding>
@property NSString *string1;
@property NSString *string2;
@property NSUInteger integer;
@property NSSet *set;

- (BOOL)isEqualToObject:(MockNSCoding *)object;
@end

@implementation MockNSCoding

#pragma mark - NSCoding

- (id)initWithCoder:(NSCoder *)decoder {
    self = [super init];
    if (!self) {
        return nil;
    }

    self.string1 = [decoder decodeObjectForKey:@"string1"];
    self.string2 = [decoder decodeObjectForKey:@"string2"];
    self.integer = [decoder decodeIntegerForKey:@"integer"];
    self.set = [decoder decodeObjectForKey:@"set"];

    return self;
}

- (void)encodeWithCoder:(NSCoder *)encoder {
    [encoder encodeObject:self.string1 forKey:@"string1"];
    [encoder encodeObject:self.string2 forKey:@"string2"];
    [encoder encodeInteger:self.integer forKey:@"integer"];
    [encoder encodeObject:self.set forKey:@"set"];
}

- (BOOL)isEqualToObject:(MockNSCoding *)object {
    return [self.string1 isEqualToString:object.string1] &&
           [self.string2 isEqualToString:object.string2] &&
           self.integer == object.integer &&
           [self.set isEqualToSet:object.set];
}

@end

@interface MMKVDemoTests : XCTestCase

@end

@implementation MMKVDemoTests {
    MMKV *mmkv;
}

+ (void)setUp {
    [super setUp];
    [MMKV initializeMMKV:nil];
}

- (void)setUp {
    [super setUp];

    mmkv = [MMKV mmkvWithID:@"unit_test"];
}

- (void)tearDown {
    mmkv = nil;

    [super tearDown];
}

- (void)testBool {
    // This is an example of a functional test case.
    // Use XCTAssert and related functions to verify your tests produce the correct results.
    BOOL ret = [mmkv setBool:YES forKey:@"bool"];
    XCTAssertEqual(ret, YES);

    BOOL value = [mmkv getBoolForKey:@"bool"];
    XCTAssertEqual(value, YES);

    value = [mmkv getBoolForKey:KeyNotExist];
    XCTAssertEqual(value, NO);

    value = [mmkv getBoolForKey:KeyNotExist defaultValue:YES];
    XCTAssertEqual(value, YES);
}

- (void)testInt32 {
    // This is an example of a functional test case.
    // Use XCTAssert and related functions to verify your tests produce the correct results.
    BOOL ret = [mmkv setInt32:numeric_limits<int32_t>::max() forKey:@"int32"];
    XCTAssertEqual(ret, YES);

    int32_t value = [mmkv getInt32ForKey:@"int32"];
    XCTAssertEqual(value, numeric_limits<int32_t>::max());

    value = [mmkv getInt32ForKey:KeyNotExist];
    XCTAssertEqual(value, 0);

    value = [mmkv getInt32ForKey:KeyNotExist defaultValue:-1];
    XCTAssertEqual(value, -1);
}

- (void)testInt64 {
    // This is an example of a functional test case.
    // Use XCTAssert and related functions to verify your tests produce the correct results.
    BOOL ret = [mmkv setInt64:numeric_limits<int64_t>::max() forKey:@"int64"];
    XCTAssertEqual(ret, YES);

    int64_t value = [mmkv getInt64ForKey:@"int64"];
    XCTAssertEqual(value, numeric_limits<int64_t>::max());

    value = [mmkv getInt64ForKey:KeyNotExist];
    XCTAssertEqual(value, 0);

    value = [mmkv getInt64ForKey:KeyNotExist defaultValue:-1];
    XCTAssertEqual(value, -1);
}

- (void)testUInt32 {
    // This is an example of a functional test case.
    // Use XCTAssert and related functions to verify your tests produce the correct results.
    BOOL ret = [mmkv setUInt32:numeric_limits<uint32_t>::max() forKey:@"uint32"];
    XCTAssertEqual(ret, YES);

    uint32_t value = [mmkv getUInt32ForKey:@"uint32"];
    XCTAssertEqual(value, numeric_limits<uint32_t>::max());

    value = [mmkv getUInt32ForKey:KeyNotExist];
    XCTAssertEqual(value, 0);

    value = [mmkv getUInt32ForKey:KeyNotExist defaultValue:-1];
    XCTAssertEqual(value, -1);
}

- (void)testUInt64 {
    // This is an example of a functional test case.
    // Use XCTAssert and related functions to verify your tests produce the correct results.
    BOOL ret = [mmkv setUInt64:numeric_limits<uint64_t>::max() forKey:@"uint64"];
    XCTAssertEqual(ret, YES);

    uint64_t value = [mmkv getUInt64ForKey:@"uint64"];
    XCTAssertEqual(value, numeric_limits<uint64_t>::max());

    value = [mmkv getUInt64ForKey:KeyNotExist];
    XCTAssertEqual(value, 0);

    value = [mmkv getUInt64ForKey:KeyNotExist defaultValue:1024];
    XCTAssertEqual(value, 1024);
}

- (void)testFloat {
    // This is an example of a functional test case.
    // Use XCTAssert and related functions to verify your tests produce the correct results.
    BOOL ret = [mmkv setFloat:numeric_limits<float>::max() forKey:@"float"];
    XCTAssertEqual(ret, YES);

    float value = [mmkv getFloatForKey:@"float"];
    XCTAssertEqualWithAccuracy(value, numeric_limits<float>::max(), 0.001);

    value = [mmkv getFloatForKey:KeyNotExist];
    XCTAssertEqualWithAccuracy(value, 0, 0.001);

    value = [mmkv getFloatForKey:KeyNotExist defaultValue:-1];
    XCTAssertEqualWithAccuracy(value, -1, 0.001);
}

- (void)testDouble {
    // This is an example of a functional test case.
    // Use XCTAssert and related functions to verify your tests produce the correct results.
    BOOL ret = [mmkv setDouble:numeric_limits<double>::max() forKey:@"double"];
    XCTAssertEqual(ret, YES);

    double value = [mmkv getDoubleForKey:@"double"];
    XCTAssertEqualWithAccuracy(value, numeric_limits<double>::max(), 0.001);

    value = [mmkv getDoubleForKey:KeyNotExist];
    XCTAssertEqualWithAccuracy(value, 0, 0.001);

    value = [mmkv getDoubleForKey:KeyNotExist defaultValue:-1];
    XCTAssertEqualWithAccuracy(value, -1, 0.001);
}

- (void)testNSString {
    NSString *str = @"Hello 2018 world cup 世界杯";
    BOOL ret = [mmkv setObject:str forKey:@"string"];
    XCTAssertEqual(ret, YES);

    NSString *value = [mmkv getObjectOfClass:NSString.class forKey:@"string"];
    XCTAssertEqualObjects(value, str);

    value = [mmkv getObjectOfClass:NSString.class forKey:KeyNotExist];
    XCTAssertEqualObjects(value, nil);
}

- (void)testNSStringForNewGetSet {
    NSString *str = @"Hello 2018 world cup 世界杯";
    BOOL ret = [mmkv setString:str forKey:@"string"];
    XCTAssertEqual(ret, YES);

    NSString *value = [mmkv getStringForKey:@"string"];
    XCTAssertEqualObjects(value, str);

    value = [mmkv getStringForKey:KeyNotExist];
    XCTAssertEqualObjects(value, nil);
}

- (void)testNSData {
    NSString *str = @"Hello 2018 world cup 世界杯";
    NSData *data = [str dataUsingEncoding:NSUTF8StringEncoding];
    BOOL ret = [mmkv setObject:data forKey:@"data"];
    XCTAssertEqual(ret, YES);

    NSData *value = [mmkv getObjectOfClass:NSData.class forKey:@"data"];
    XCTAssertEqualObjects(value, data);

    value = [mmkv getObjectOfClass:NSData.class forKey:KeyNotExist];
    XCTAssertEqualObjects(value, nil);
}

- (void)testNSDataForNewGetSet {
    NSString *str = @"Hello 2018 world cup 世界杯";
    NSData *data = [str dataUsingEncoding:NSUTF8StringEncoding];
    BOOL ret = [mmkv setData:data forKey:@"data"];
    XCTAssertEqual(ret, YES);

    NSData *value = [mmkv getDataForKey:@"data"];
    XCTAssertEqualObjects(value, data);

    value = [mmkv getDataForKey:KeyNotExist];
    XCTAssertEqualObjects(value, nil);
}

- (void)testNSDate {
    NSDate *date = [NSDate date];
    BOOL ret = [mmkv setObject:date forKey:@"date"];
    XCTAssertEqual(ret, YES);

    NSDate *value = [mmkv getObjectOfClass:NSDate.class forKey:@"date"];
    [self compareDate:date withDate:value];

    value = [mmkv getObjectOfClass:NSDate.class forKey:KeyNotExist];
    XCTAssertEqualObjects(value, nil);
}

- (void)testNSDateForNewGetSet {
    NSDate *date = [NSDate date];
    BOOL ret = [mmkv setDate:date forKey:@"date"];
    XCTAssertEqual(ret, YES);

    NSDate *value = [mmkv getDateForKey:@"date"];
    [self compareDate:date withDate:value];

    value = [mmkv getObjectOfClass:NSDate.class forKey:KeyNotExist];
    XCTAssertEqualObjects(value, nil);
}

- (void)testObjectGettersHasValue {
    XCTAssertTrue([mmkv setString:@"string" forKey:@"hasValueString"]);
    XCTAssertTrue([mmkv setDate:[NSDate date] forKey:@"hasValueDate"]);
    XCTAssertTrue([mmkv setData:[@"data" dataUsingEncoding:NSUTF8StringEncoding] forKey:@"hasValueData"]);

    BOOL hasValue = NO;
    XCTAssertNotNil([mmkv getStringForKey:@"hasValueString" defaultValue:nil hasValue:&hasValue]);
    XCTAssertTrue(hasValue);
    hasValue = NO;
    XCTAssertNotNil([mmkv getDateForKey:@"hasValueDate" defaultValue:nil hasValue:&hasValue]);
    XCTAssertTrue(hasValue);
    hasValue = NO;
    XCTAssertNotNil([mmkv getDataForKey:@"hasValueData" defaultValue:nil hasValue:&hasValue]);
    XCTAssertTrue(hasValue);

    hasValue = YES;
    XCTAssertNil([mmkv getStringForKey:KeyNotExist defaultValue:nil hasValue:&hasValue]);
    XCTAssertFalse(hasValue);
    hasValue = YES;
    XCTAssertNil([mmkv getDateForKey:KeyNotExist defaultValue:nil hasValue:&hasValue]);
    XCTAssertFalse(hasValue);
    hasValue = YES;
    XCTAssertNil([mmkv getDataForKey:KeyNotExist defaultValue:nil hasValue:&hasValue]);
    XCTAssertFalse(hasValue);

    hasValue = YES;
    XCTAssertNil([mmkv getStringForKey:@"" defaultValue:nil hasValue:&hasValue]);
    XCTAssertFalse(hasValue);
}

- (void)testNSDictionary {
    NSDictionary *dic = @{@"key1" : @"value1",
                          @"key2" : @(2)};
    BOOL ret = [mmkv setObject:dic forKey:@"dictionary"];
    XCTAssertTrue(ret);

    NSDictionary *value = [mmkv getObjectOfClass:[NSDictionary class] forKey:@"dictionary"];
    XCTAssertTrue([@"value1" isEqualToString:value[@"key1"]]);
    XCTAssertTrue(2 == [value[@"key2"] intValue]);
}

- (void)testNSMutableDictionary {
    NSMutableDictionary *dic = [@{@"key1" : @"value1",
                                  @"key2" : @(2)} mutableCopy];
    BOOL ret = [mmkv setObject:dic forKey:@"dictionary"];
    XCTAssertTrue(ret);

    NSDictionary *value = [mmkv getObjectOfClass:[NSDictionary class] forKey:@"dictionary"];
    XCTAssertTrue([@"value1" isEqualToString:value[@"key1"]]);
    XCTAssertTrue(2 == [value[@"key2"] intValue]);
}

- (void)testNSArray {
    NSArray *array = @[ @"0", @"1", @"2" ];
    BOOL ret = [mmkv setObject:array forKey:@"array"];
    XCTAssertTrue(ret);

    NSArray *value = [mmkv getObjectOfClass:[NSDictionary class] forKey:@"array"];
    XCTAssertTrue([@"0" isEqualToString:value[0]]);
    XCTAssertTrue([@"1" isEqualToString:value[1]]);
    XCTAssertTrue([@"2" isEqualToString:value[2]]);
}

- (void)testNSMutableArray {
    NSMutableArray *array = [@[ @"0", @"1", @"2" ] copy];
    BOOL ret = [mmkv setObject:array forKey:@"array"];
    XCTAssertTrue(ret);

    NSArray *value = [mmkv getObjectOfClass:[NSDictionary class] forKey:@"array"];
    XCTAssertTrue([@"0" isEqualToString:value[0]]);
    XCTAssertTrue([@"1" isEqualToString:value[1]]);
    XCTAssertTrue([@"2" isEqualToString:value[2]]);
}

- (void)testNSSet {
    NSSet *set = [NSSet setWithObjects:@1, @2, @3, @4, @4, nil];
    BOOL ret = [mmkv setObject:set forKey:@"set"];
    XCTAssertTrue(ret);

    NSSet *value = [mmkv getObjectOfClass:[NSSet class] forKey:@"set"];
    XCTAssertTrue([value isEqualToSet:set]);
}

- (void)testNSMutableSet {
    NSMutableSet *set = [NSMutableSet setWithObjects:@1, @2, @3, @4, @4, nil];
    BOOL ret = [mmkv setObject:set forKey:@"set"];
    XCTAssertTrue(ret);

    NSSet *value = [mmkv getObjectOfClass:[NSSet class] forKey:@"set"];
    XCTAssertTrue([value isEqualToSet:set]);
}

- (void)testCustomNSCodingObject {
    MockNSCoding *object = [[MockNSCoding alloc] init];
    object.string1 = @"hello";
    object.string2 = @"world";
    object.integer = 1024;
    object.set = [NSSet setWithObjects:@1, @2, @3, @4, @4, nil];

    BOOL ret = [mmkv setObject:object forKey:@"MockNSCoding"];
    XCTAssertTrue(ret);

    MockNSCoding *value = [mmkv getObjectOfClass:[MockNSCoding class] forKey:@"MockNSCoding"];
    XCTAssertTrue([value isEqualToObject:object]);
}

- (void)testCustomNSCodingObjectInArray {
    MockNSCoding *object1 = [[MockNSCoding alloc] init];
    object1.string1 = @"hello";
    object1.string2 = @"world";
    object1.integer = 1024;
    object1.set = [NSSet setWithObjects:@1, @2, @3, @4, @4, nil];

    MockNSCoding *object2 = [[MockNSCoding alloc] init];
    object2.string1 = @"hello";
    object2.string2 = @"100mango";
    object2.integer = 1023;
    object2.set = [NSSet setWithObjects:@1, @2, @3, @4, @4, nil];

    MockNSCoding *object3 = [[MockNSCoding alloc] init];
    object3.string1 = @"hello";
    object3.string2 = @"apple";
    object3.integer = 1023;
    object3.set = [NSSet setWithObjects:@1, @2, @3, @4, @4, nil];

    BOOL ret = [mmkv setObject:@[ object1, object2, object3 ] forKey:@"MockNSCoding"];
    XCTAssertTrue(ret);

    NSArray *value = [mmkv getObjectOfClass:[NSArray class] forKey:@"MockNSCoding"];
    XCTAssertTrue([value[0] isEqualToObject:object1]);
    XCTAssertTrue([value[1] isEqualToObject:object2]);
    XCTAssertTrue([value[2] isEqualToObject:object3]);
}

- (void)testRemove {
    BOOL ret = [mmkv setBool:YES forKey:@"bool_1"];
    ret &= [mmkv setInt32:numeric_limits<int32_t>::max() forKey:@"int_1"];
    ret &= [mmkv setInt64:numeric_limits<int64_t>::max() forKey:@"long_1"];
    ret &= [mmkv setFloat:numeric_limits<float>::min() forKey:@"float_1"];
    ret &= [mmkv setDouble:numeric_limits<double>::min() forKey:@"double_1"];
    ret &= [mmkv setObject:@"hello" forKey:@"string_1"];
    ret &= [mmkv setObject:@{@"key" : @"value"} forKey:@"dictionary"];
    XCTAssertEqual(ret, YES);

    {
        long count = mmkv.count;

        [mmkv removeValueForKey:@"bool_1"];
        [mmkv removeValuesForKeys:@[ @"int_1", @"long_1" ]];

        long newCount = mmkv.count;
        XCTAssertEqual(count, newCount + 3);
    }

    BOOL bValue = [mmkv getBoolForKey:@"bool_1"];
    XCTAssertEqual(bValue, NO);

    int32_t iValue = [mmkv getInt32ForKey:@"int_1"];
    XCTAssertEqual(iValue, 0);

    int64_t lValue = [mmkv getInt64ForKey:@"long_1"];
    XCTAssertEqual(lValue, 0);

    float fValue = [mmkv getFloatForKey:@"float_1"];
    XCTAssertEqualWithAccuracy(fValue, numeric_limits<float>::min(), 0.001);

    double dValue = [mmkv getDoubleForKey:@"double_1"];
    XCTAssertEqualWithAccuracy(dValue, numeric_limits<double>::min(), 0.001);

    NSString *sValue = [mmkv getObjectOfClass:NSString.class forKey:@"string_1"];
    XCTAssertEqualObjects(sValue, @"hello");
}

- (void)checkEnumerationWithCryptKey:(NSData *)cryptKey
            expireDuringEnumeration:(BOOL)expireDuringEnumeration
                     nonExpiredOnly:(BOOL)nonExpiredOnly {
    NSString *mmapID = [@"enumeration_expiration_" stringByAppendingString:NSUUID.UUID.UUIDString];
    MMKV *kv = [MMKV mmkvWithID:mmapID cryptKey:cryptKey];
    XCTAssertNotNil(kv);
    XCTAssertTrue([kv enableAutoKeyExpire:MMKVExpireNever]);

    __block NSUInteger emptyCount = 0;
    [kv enumerateNonExpiredKeys:^(NSString *key, BOOL *stop) {
        ++emptyCount;
    }];
    XCTAssertEqual(emptyCount, (NSUInteger) 0);

    // Leave the dictionary as the sole owner of these non-tagged NSStrings.
    @autoreleasepool {
        for (NSUInteger index = 0; index < 16; ++index) {
            NSString *key = [NSString stringWithFormat:@"expired-dynamically-allocated-enumeration-key-%lu",
                                                      (unsigned long) index];
            XCTAssertTrue([kv setInt32:42 forKey:key expireDuration:expireDuringEnumeration ? 2 : 1]);
        }
    }
    XCTAssertTrue([kv setInt32:7 forKey:@"live-key" expireDuration:MMKVExpireNever]);

    if (!expireDuringEnumeration) {
        [NSThread sleepForTimeInterval:1.1];
    }
    // enumerateKeys: includes expired entries without filtering.
    XCTAssertEqual(kv.count, (size_t) 17);
    __block NSUInteger unfilteredCount = 0;
    [kv enumerateKeys:^(NSString *key, BOOL *stop) {
        ++unfilteredCount;
    }];
    XCTAssertEqual(unfilteredCount, (NSUInteger) 17);
    __block NSUInteger stoppedCount = 0;
    [kv enumerateKeys:^(NSString *key, BOOL *stop) {
        ++stoppedCount;
        *stop = YES;
    }];
    XCTAssertEqual(stoppedCount, (NSUInteger) 1);

    NSMutableSet<NSString *> *visited = [NSMutableSet set];
    void (^readValue)(NSString *, BOOL *) = ^(NSString *key, BOOL *stop) {
        if (expireDuringEnumeration && visited.count == 0) {
            // Filtering once before iteration cannot protect against this case.
            [NSThread sleepForTimeInterval:2.1];
        }
        BOOL expired = [key hasPrefix:@"expired-"];
        if ([key hasSuffix:@"0"]) {
            XCTAssertFalse([kv containsKey:key]);
        } else {
            BOOL hasValue = NO;
            XCTAssertEqual([kv getInt32ForKey:key defaultValue:-1 hasValue:&hasValue], expired ? -1 : 7);
            XCTAssertEqual(hasValue, !expired);
        }
        // The getter can erase the entry; the callback key must remain usable.
        XCTAssertFalse([visited containsObject:key]);
        [visited addObject:key];
    };
    if (nonExpiredOnly) {
        [kv enumerateNonExpiredKeys:readValue];
    } else {
        [kv enumerateKeys:readValue];
    }
    XCTAssertEqual(visited.count, (NSUInteger) ((!nonExpiredOnly || expireDuringEnumeration) ? 17 : 1));
    XCTAssertTrue([visited containsObject:@"live-key"]);
    XCTAssertEqual(kv.count, (size_t) 1);
    XCTAssertEqual([kv getInt32ForKey:@"live-key"], 7);

    XCTAssertTrue([kv setInt32:8 forKey:@"another-live-key" expireDuration:MMKVExpireNever]);
    stoppedCount = 0;
    [kv enumerateNonExpiredKeys:^(NSString *key, BOOL *stop) {
        ++stoppedCount;
        *stop = YES;
    }];
    XCTAssertEqual(stoppedCount, (NSUInteger) 1);
    [kv close];
    XCTAssertTrue([MMKV removeStorage:mmapID rootPath:nil]);
}

- (void)checkEnumerationWithCryptKey:(NSData *)cryptKey expireDuringEnumeration:(BOOL)expireDuringEnumeration {
    [self checkEnumerationWithCryptKey:cryptKey expireDuringEnumeration:expireDuringEnumeration nonExpiredOnly:NO];
    [self checkEnumerationWithCryptKey:cryptKey expireDuringEnumeration:expireDuringEnumeration nonExpiredOnly:YES];
}

- (void)testEnumerateExpiredKeys {
    [self checkEnumerationWithCryptKey:nil expireDuringEnumeration:NO];
}

- (void)testEnumerateExpiredKeysEncrypted {
    [self checkEnumerationWithCryptKey:[@"enumerate-secret" dataUsingEncoding:NSUTF8StringEncoding]
             expireDuringEnumeration:NO];
}

- (void)testKeysExpireDuringEnumeration {
    [self checkEnumerationWithCryptKey:nil expireDuringEnumeration:YES];
}

- (void)testKeysExpireDuringEnumerationEncrypted {
    [self checkEnumerationWithCryptKey:[@"enumerate-secret" dataUsingEncoding:NSUTF8StringEncoding]
             expireDuringEnumeration:YES];
}

- (void)testExpirationOverflow {
    MMKV *kv = [MMKV mmkvWithID:@"expiration_overflow_test"];
    [kv clearAll];
    XCTAssertTrue([kv enableAutoKeyExpire:numeric_limits<uint32_t>::max()]);

    XCTAssertTrue([kv setBool:YES forKey:@"expiration_overflow_auto"]);
    XCTAssertTrue([kv getBoolForKey:@"expiration_overflow_auto"]);

    XCTAssertTrue([kv setString:@"manual" forKey:@"expiration_overflow_manual" expireDuration:numeric_limits<uint32_t>::max()]);
    XCTAssertEqualObjects([kv getStringForKey:@"expiration_overflow_manual"], @"manual");

    NSData *data = [@"data" dataUsingEncoding:NSUTF8StringEncoding];
    XCTAssertTrue([kv setObject:data forKey:@"expiration_overflow_data" expireDuration:numeric_limits<uint32_t>::max()]);
    XCTAssertEqualObjects([kv getDataForKey:@"expiration_overflow_data"], data);

    NSArray *array = @[ @"object", @"value" ];
    XCTAssertTrue([kv setObject:array forKey:@"expiration_overflow_object" expireDuration:numeric_limits<uint32_t>::max()]);
    XCTAssertEqualObjects([kv getObjectOfClass:NSArray.class forKey:@"expiration_overflow_object"], array);

    XCTAssertEqual([kv countNonExpiredKeys], (size_t) 4);
    [kv clearAll];
}

- (void)testEmptyValuesWithExpiration {
    NSString *mmapID = [@"empty_expiration_" stringByAppendingString:NSUUID.UUID.UUIDString];
    MMKV *kv = [MMKV mmkvWithID:mmapID];
    XCTAssertTrue([kv enableAutoKeyExpire:60]);
    XCTAssertTrue([kv setString:@"old" forKey:@"string" expireDuration:MMKVExpireNever]);
    XCTAssertTrue([kv setData:[@"old" dataUsingEncoding:NSUTF8StringEncoding] forKey:@"data"]);

    uint32_t before = (uint32_t) NSDate.date.timeIntervalSince1970;
    XCTAssertTrue([kv setString:@"" forKey:@"string"]);
    XCTAssertTrue([kv setData:[NSData data] forKey:@"data" expireDuration:MMKVExpireNever]);
    uint32_t after = (uint32_t) NSDate.date.timeIntervalSince1970;

    [kv clearMemoryCache];
    XCTAssertEqualObjects([kv getStringForKey:@"string"], @"");
    XCTAssertEqualObjects([kv getDataForKey:@"data"], [NSData data]);
    uint32_t expiration = [kv getExpireTimeForKey:@"string"];
    XCTAssertGreaterThanOrEqual(expiration, before + 60);
    XCTAssertLessThanOrEqual(expiration, after + 60);
    XCTAssertEqual([kv getExpireTimeForKey:@"data"], (uint32_t) MMKVExpireNever);

    [kv close];
    XCTAssertTrue([MMKV removeStorage:mmapID rootPath:nil]);
}

- (void)testGetExpireTimeForKey {
    NSString *mmapID = [@"expire_time_" stringByAppendingString:NSUUID.UUID.UUIDString];
    MMKV *kv = [MMKV mmkvWithID:mmapID];
    XCTAssertTrue([kv setBool:YES forKey:@"disabled"]);
    XCTAssertEqual([kv getExpireTimeForKey:@"disabled"], (uint32_t) 0);
    XCTAssertTrue([kv enableAutoKeyExpire:60]);
    XCTAssertEqual([kv getExpireTimeForKey:@"missing"], (uint32_t) 0);
    XCTAssertEqual([kv getExpireTimeForKey:@""], (uint32_t) 0);
    XCTAssertTrue([kv setBool:YES forKey:@"never" expireDuration:MMKVExpireNever]);
    XCTAssertEqual([kv getExpireTimeForKey:@"never"], (uint32_t) 0);

    uint32_t before = (uint32_t) NSDate.date.timeIntervalSince1970;
    XCTAssertTrue([kv setBool:YES forKey:@"default"]);
    XCTAssertTrue([kv setBool:YES forKey:@"explicit" expireDuration:120]);
    uint32_t after = (uint32_t) NSDate.date.timeIntervalSince1970;
    uint32_t defaultTime = [kv getExpireTimeForKey:@"default"];
    uint32_t explicitTime = [kv getExpireTimeForKey:@"explicit"];
    XCTAssertGreaterThanOrEqual(defaultTime, before + 60);
    XCTAssertLessThanOrEqual(defaultTime, after + 60);
    XCTAssertGreaterThanOrEqual(explicitTime, before + 120);
    XCTAssertLessThanOrEqual(explicitTime, after + 120);
    XCTAssertTrue([kv setBool:YES forKey:@"maximum" expireDuration:UINT32_MAX]);
    XCTAssertEqual([kv getExpireTimeForKey:@"maximum"], UINT32_MAX);

    [kv clearMemoryCache];
    XCTAssertEqual([kv getExpireTimeForKey:@"explicit"], explicitTime);
    [kv close];
    kv = [MMKV mmkvWithID:mmapID];
    XCTAssertEqual([kv getExpireTimeForKey:@"default"], defaultTime);
    [kv removeValueForKey:@"explicit"];
    XCTAssertEqual([kv getExpireTimeForKey:@"explicit"], (uint32_t) 0);

    XCTAssertTrue([kv setBool:YES forKey:@"expired" expireDuration:1]);
    uint32_t expiredTime = [kv getExpireTimeForKey:@"expired"];
    XCTAssertGreaterThan(expiredTime, (uint32_t) 0);
    [NSThread sleepForTimeInterval:1.1];
    XCTAssertEqual([kv getExpireTimeForKey:@"expired"], expiredTime);
    XCTAssertFalse([kv containsKey:@"expired"]);
    XCTAssertEqual([kv getExpireTimeForKey:@"expired"], (uint32_t) 0);
    XCTAssertTrue([kv disableAutoKeyExpire]);
    XCTAssertEqual([kv getExpireTimeForKey:@"maximum"], (uint32_t) 0);
    [kv close];
    XCTAssertTrue([MMKV removeStorage:mmapID rootPath:nil]);
}

- (void)testCloseIsIdempotentAndAllowsReopen {
    NSString *mmapID = @"close_lifecycle_test";
    MMKV *kv = [MMKV mmkvWithID:mmapID];
    XCTAssertTrue([kv setBool:YES forKey:@"value"]);

    [kv close];
    [kv close];
    // Two live wrappers backed by the same native instance are outside the
    // supported close contract. Discard the closed wrapper before reopen.
    kv = nil;

    MMKV *reopened = [MMKV mmkvWithID:mmapID];
    XCTAssertTrue([reopened getBoolForKey:@"value"]);
    [reopened clearAll];
    [reopened close];
}

- (void)testConcurrentGetAndAutoCleanupOwnershipHandoff {
    NSString *mmapID = @"auto_cleanup_handoff_test";
    @autoreleasepool {
        MMKV *seed = [MMKV mmkvWithID:mmapID];
        XCTAssertTrue([seed setBool:YES forKey:@"value"]);
    }

    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);

    for (NSUInteger worker = 0; worker < 8; ++worker) {
        dispatch_group_async(group, queue, ^{
            for (NSUInteger index = 0; index < 2000; ++index) {
                @autoreleasepool {
                    MMKV *kv = [MMKV mmkvWithID:mmapID];
                    XCTAssertTrue([kv setBool:((index & 1) != 0) forKey:@"value"]);
                }
            }
        });
    }
    for (NSUInteger cleaner = 0; cleaner < 2; ++cleaner) {
        dispatch_group_async(group, queue, ^{
            for (NSUInteger index = 0; index < 2000; ++index) {
                @autoreleasepool {
                    [MMKV tryAutoCleanUpInstances];
                }
            }
        });
    }

    XCTAssertEqual(dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)), 0);
    MMKV *kv = [MMKV mmkvWithID:mmapID];
    [kv clearAll];
}

- (void)compareDate:(NSDate *)date withDate:(NSDate *)other {
    XCTAssertEqualWithAccuracy(date.timeIntervalSince1970, other.timeIntervalSince1970, 0.001);
}

- (void)testImportFromNSUserDefaults {
    NSUserDefaults *userDefault = [[NSUserDefaults alloc] initWithSuiteName:@"testNSUserDefaults"];
    [userDefault setBool:YES forKey:@"bool"];
    [userDefault setInteger:std::numeric_limits<NSInteger>::max() forKey:@"NSInteger"];
    [userDefault setFloat:3.14 forKey:@"float"];
    [userDefault setDouble:std::numeric_limits<double>::max() forKey:@"double"];
    [userDefault setObject:@"hello, NSUserDefaults" forKey:@"string"];
    [userDefault setObject:[NSDate date] forKey:@"date"];
    [userDefault setObject:[@"hello, NSUserDefaults again" dataUsingEncoding:NSUTF8StringEncoding] forKey:@"data"];
    [userDefault setURL:[NSURL URLWithString:@"https://mail.qq.com"] forKey:@"url"];

    NSNumber *number = [NSNumber numberWithBool:YES];
    [userDefault setObject:number forKey:@"number_bool"];

    number = [NSNumber numberWithChar:std::numeric_limits<char>::min()];
    [userDefault setObject:number forKey:@"number_char"];

    number = [NSNumber numberWithUnsignedChar:std::numeric_limits<unsigned char>::max()];
    [userDefault setObject:number forKey:@"number_unsigned_char"];

    number = [NSNumber numberWithShort:std::numeric_limits<short>::min()];
    [userDefault setObject:number forKey:@"number_short"];

    number = [NSNumber numberWithUnsignedShort:std::numeric_limits<unsigned short>::max()];
    [userDefault setObject:number forKey:@"number_unsigned_short"];

    number = [NSNumber numberWithInt:std::numeric_limits<int>::min()];
    [userDefault setObject:number forKey:@"number_int"];

    number = [NSNumber numberWithUnsignedInt:std::numeric_limits<unsigned int>::max()];
    [userDefault setObject:number forKey:@"number_unsigned_int"];

    number = [NSNumber numberWithLong:std::numeric_limits<long>::min()];
    [userDefault setObject:number forKey:@"number_long"];

    number = [NSNumber numberWithUnsignedLong:std::numeric_limits<unsigned long>::max()];
    [userDefault setObject:number forKey:@"number_unsigned_long"];

    number = [NSNumber numberWithLongLong:std::numeric_limits<long long>::min()];
    [userDefault setObject:number forKey:@"number_long_long"];

    number = [NSNumber numberWithUnsignedLongLong:std::numeric_limits<unsigned long long>::max()];
    [userDefault setObject:number forKey:@"number_unsigned_long_long"];

    number = [NSNumber numberWithFloat:3.1415];
    [userDefault setObject:number forKey:@"number_float"];

    number = [NSNumber numberWithDouble:std::numeric_limits<double>::max()];
    [userDefault setObject:number forKey:@"number_double"];

    number = [NSNumber numberWithInteger:std::numeric_limits<NSInteger>::min()];
    [userDefault setObject:number forKey:@"number_NSInteger"];

    number = [NSNumber numberWithUnsignedInteger:std::numeric_limits<NSUInteger>::max()];
    [userDefault setObject:number forKey:@"number_NSUInteger"];

    [mmkv migrateFromUserDefaultsDictionaryRepresentation:userDefault.dictionaryRepresentation];

    XCTAssertEqual([mmkv getBoolForKey:@"bool"], [userDefault boolForKey:@"bool"]);
    XCTAssertEqual([mmkv getInt64ForKey:@"NSInteger"], [userDefault integerForKey:@"NSInteger"]);
    XCTAssertEqualWithAccuracy([mmkv getFloatForKey:@"float"], [userDefault floatForKey:@"float"], 0.001);
    XCTAssertEqualWithAccuracy([mmkv getDoubleForKey:@"double"], [userDefault doubleForKey:@"double"], 0.001);
    XCTAssertEqualObjects([mmkv getStringForKey:@"string"], [userDefault stringForKey:@"string"]);
    [self compareDate:[mmkv getDateForKey:@"date"] withDate:[userDefault objectForKey:@"date"]];
    XCTAssertEqualObjects([mmkv getDataForKey:@"data"], [userDefault dataForKey:@"data"]);
    XCTAssertEqualObjects([NSKeyedUnarchiver unarchivedObjectOfClass:NSURL.class fromData:[mmkv getDataForKey:@"url"] error:nil], [userDefault URLForKey:@"url"]);

    number = [userDefault objectForKey:@"number_bool"];
    XCTAssertEqual([mmkv getBoolForKey:@"number_bool"], number.boolValue);

    number = [userDefault objectForKey:@"number_char"];
    XCTAssertEqual([mmkv getInt32ForKey:@"number_char"], number.charValue);

    number = [userDefault objectForKey:@"number_unsigned_char"];
    XCTAssertEqual([mmkv getInt32ForKey:@"number_unsigned_char"], number.unsignedCharValue);

    number = [userDefault objectForKey:@"number_short"];
    XCTAssertEqual([mmkv getInt32ForKey:@"number_short"], number.shortValue);

    number = [userDefault objectForKey:@"number_unsigned_short"];
    XCTAssertEqual([mmkv getInt32ForKey:@"number_unsigned_short"], number.unsignedShortValue);

    number = [userDefault objectForKey:@"number_int"];
    XCTAssertEqual([mmkv getInt32ForKey:@"number_int"], number.intValue);

    number = [userDefault objectForKey:@"number_unsigned_int"];
    XCTAssertEqual([mmkv getUInt32ForKey:@"number_unsigned_int"], number.unsignedIntValue);

    number = [userDefault objectForKey:@"number_long"];
    XCTAssertEqual([mmkv getInt64ForKey:@"number_long"], number.longValue);

    number = [userDefault objectForKey:@"number_unsigned_long"];
    XCTAssertEqual([mmkv getUInt64ForKey:@"number_unsigned_long"], number.unsignedLongValue);

    number = [userDefault objectForKey:@"number_long_long"];
    XCTAssertEqual([mmkv getInt64ForKey:@"number_long_long"], number.longLongValue);

    number = [userDefault objectForKey:@"number_unsigned_long_long"];
    XCTAssertEqual([mmkv getUInt64ForKey:@"number_unsigned_long_long"], number.unsignedLongLongValue);

    number = [userDefault objectForKey:@"number_float"];
    XCTAssertEqualWithAccuracy([mmkv getFloatForKey:@"number_float"], number.floatValue, 0.001);

    number = [userDefault objectForKey:@"number_double"];
    XCTAssertEqualWithAccuracy([mmkv getDoubleForKey:@"number_double"], number.doubleValue, 0.001);

    number = [userDefault objectForKey:@"number_NSInteger"];
    XCTAssertEqual([mmkv getInt64ForKey:@"number_NSInteger"], number.integerValue);

    number = [userDefault objectForKey:@"number_NSUInteger"];
    XCTAssertEqual([mmkv getUInt64ForKey:@"number_NSUInteger"], number.unsignedIntegerValue);
}

- (void)testMultiTimesOverwriteValue {
    NSData *data;
    int loops = 1000000;
    for (int index = 0; index < loops; index++) {
        NSString *str = [NSString stringWithFormat:@"%s-%d", __FILE__, rand()];
        data = [str dataUsingEncoding:NSUTF8StringEncoding];
        BOOL ret = [mmkv setData:data forKey:@"data"];
        XCTAssertEqual(ret, YES);
    }
    NSData *value = [mmkv getObjectOfClass:NSData.class forKey:@"data"];
    XCTAssertEqualObjects(value, data);

    value = [mmkv getObjectOfClass:NSData.class forKey:KeyNotExist];
    XCTAssertEqualObjects(value, nil);
}

@end
