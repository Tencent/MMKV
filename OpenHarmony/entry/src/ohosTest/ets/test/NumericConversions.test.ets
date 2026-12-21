/*
 * Copyright (C) 2026 THL A29 Limited, a Tencent company.
 * Licensed under the BSD 3-Clause License.
 */

import { abilityDelegatorRegistry } from '@kit.TestKit';
import { beforeAll, describe, expect, it } from '@ohos/hypium';
import { MMKV, MMKVLogLevel } from '@tencent/mmkv';
import native from 'libmmkv.so';

interface ScalarCodec<T> {
  name: string;
  value: T;
  encode: (handle: bigint, key: string, value: T, expiration?: number) => boolean;
  decode: (handle: bigint, key: string, defaultValue?: T) => T;
}

type StoreCase = (name: string, body: (handle: bigint) => void) => void;

const key = 'value';
const defaultTTL = 600;
const explicitTTL = 120;

// The casts let the tests pass a wrong JavaScript type through the ArkTS declarations.
function wrongNumber(): number {
  return 'wrong type' as Object as number;
}

function wrongBigInt(): bigint {
  return 42 as Object as bigint;
}

function nowSeconds(): number {
  return Math.floor(Date.now() / 1000);
}

function expectExpiry(handle: bigint, before: number, duration: number): void {
  const stamp = native.getExpireTimeForKey(handle, key);
  expect(stamp >= before + duration && stamp <= nowSeconds() + duration).assertTrue();
}

function expectRejectedWrite(handle: bigint, write: () => boolean, verifyValue: () => void): void {
  const stamp = native.getExpireTimeForKey(handle, key);
  expect(stamp > 0).assertTrue();
  expect(write()).assertFalse();
  native.clearMemoryCache(handle);
  expect(native.getExpireTimeForKey(handle, key)).assertEqual(stamp);
  verifyValue();
}

function scalarCases<T>(storeCase: StoreCase, codec: ScalarCodec<T>, zero: T, wrongType: T): void {
  storeCase(codec.name + '_roundtrip_and_fallback', (handle: bigint) => {
    expect(codec.decode(handle, key) === undefined).assertTrue();
    expect(codec.decode(handle, key, undefined) === undefined).assertTrue();
    expect(codec.decode(handle, key, zero) === zero).assertTrue();
    expect(codec.decode(handle, key, wrongType) === wrongType).assertTrue();

    const before = nowSeconds();
    expect(codec.encode(handle, key, zero)).assertTrue();
    expect(codec.decode(handle, key, codec.value) === zero).assertTrue();
    expectExpiry(handle, before, defaultTTL);

    const beforeUndefined = nowSeconds();
    expect(codec.encode(handle, key, codec.value, undefined)).assertTrue();
    native.clearMemoryCache(handle);
    expect(codec.decode(handle, key, wrongType) === codec.value).assertTrue();
    expectExpiry(handle, beforeUndefined, defaultTTL);

    expect(codec.encode(handle, key, zero, 0)).assertTrue();
    expect(codec.decode(handle, key, codec.value) === zero).assertTrue();
    expect(native.getExpireTimeForKey(handle, key)).assertEqual(0);
  });

  storeCase(codec.name + '_reject_wrong_value_and_expiry', (handle: bigint) => {
    expect(codec.encode(handle, key, codec.value, explicitTTL)).assertTrue();
    const verifyValue = (): void => {
      expect(codec.decode(handle, key, zero) === codec.value).assertTrue();
    };
    expectRejectedWrite(handle, () => codec.encode(handle, key, wrongType), verifyValue);
    expectRejectedWrite(handle, () => codec.encode(handle, key, zero, wrongNumber()), verifyValue);
  });
}

export default function numericConversionsTest(): void {
  describe('NumericConversions', () => {
    let rootDir = '';
    const newID = (): string => 'numeric_' + Date.now().toString() + '_' + Math.random().toString().slice(2);

    beforeAll(() => {
      const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      rootDir = context.filesDir + '/mmkv_numeric_conversions';
      MMKV.initializeWithPath(rootDir, context.cacheDir, MMKVLogLevel.LevelWarning);
    });

    const storeCase: StoreCase = (name: string, body: (handle: bigint) => void): void => {
      it(name, 0, () => {
        const mmapID = newID();
        const handle = native.mmkvWithID(mmapID, MMKV.SINGLE_PROCESS_MODE, undefined, rootDir);
        expect(handle !== 0n).assertTrue();
        try {
          expect(native.enableAutoKeyExpire(handle, defaultTTL)).assertTrue();
          body(handle);
        } finally {
          native.close(handle);
          expect(native.removeStorage(mmapID, rootDir)).assertTrue();
        }
      });
    };

    it('wrong_types_reach_the_native_bridge', 0, () => {
      expect(typeof wrongNumber()).assertEqual('string');
      expect(typeof wrongBigInt()).assertEqual('number');
    });

    const numberCodecs: ScalarCodec<number>[] = [
      { name: 'int32', value: -17, encode: native.encodeInt32, decode: native.decodeInt32 },
      { name: 'uint32', value: 4294967295, encode: native.encodeUInt32, decode: native.decodeUInt32 },
      { name: 'float', value: -13.125, encode: native.encodeFloat, decode: native.decodeFloat },
      { name: 'double', value: -13.125, encode: native.encodeDouble, decode: native.decodeDouble }
    ];
    numberCodecs.forEach((codec: ScalarCodec<number>) => scalarCases(storeCase, codec, 0, wrongNumber()));

    const bigintCodecs: ScalarCodec<bigint>[] = [
      { name: 'int64', value: -9223372036854775808n, encode: native.encodeInt64, decode: native.decodeInt64 },
      { name: 'uint64', value: 18446744073709551615n, encode: native.encodeUInt64, decode: native.decodeUInt64 }
    ];
    bigintCodecs.forEach((codec: ScalarCodec<bigint>) => scalarCases(storeCase, codec, 0n, wrongBigInt()));

    storeCase('number_array_rejects_member_container_and_expiry', (handle: bigint) => {
      const values = [1, 0, -2.5];
      expect(native.decodeNumberSet(handle, key, values) === values).assertTrue();
      expect(native.encodeNumberSet(handle, key, values, explicitTTL)).assertTrue();
      const verifyValue = (): void => {
        expect(native.decodeNumberSet(handle, key).join(',')).assertEqual('1,0,-2.5');
      };
      expectRejectedWrite(handle, () => native.encodeNumberSet(handle, key, [7, wrongNumber(), 8]), verifyValue);
      const nonArray = 'wrong type' as Object as number[];
      expectRejectedWrite(handle, () => native.encodeNumberSet(handle, key, nonArray), verifyValue);
      expectRejectedWrite(handle, () => native.encodeNumberSet(handle, key, [7, 8], wrongNumber()), verifyValue);
      expect(native.encodeNumberSet(handle, key, [], 0)).assertTrue();
      expect(native.decodeNumberSet(handle, key, values).length).assertEqual(0);
      expect(native.getExpireTimeForKey(handle, key)).assertEqual(0);
    });

    storeCase('other_encoders_reject_invalid_expiry', (handle: bigint) => {
      expect(native.encodeString(handle, key, 'original', explicitTTL)).assertTrue();
      expectRejectedWrite(handle, () => native.encodeString(handle, key, 'replacement', wrongNumber()), () => {
        expect(native.decodeString(handle, key)).assertEqual('original');
      });

      expect(native.encodeBoolSet(handle, key, [true, false], explicitTTL)).assertTrue();
      expectRejectedWrite(handle, () => native.encodeBoolSet(handle, key, [false], wrongNumber()), () => {
        expect(native.decodeBoolSet(handle, key).join(',')).assertEqual('true,false');
      });

      const original = new Int32Array([17]).buffer as ArrayBuffer;
      const replacement = new Int32Array([37]).buffer as ArrayBuffer;
      expect(native.encodeInt32Array(handle, key, original, 0, original.byteLength, explicitTTL)).assertTrue();
      expectRejectedWrite(handle, () => native.encodeInt32Array(handle, key, replacement, 0,
        replacement.byteLength, wrongNumber()), () => {
        expect(new Int32Array(native.decodeInt32Array(handle, key))[0]).assertEqual(17);
      });
    });

    storeCase('required_number_rejects_undefined_and_null', (handle: bigint) => {
      expect(native.encodeInt32(handle, key, 17, explicitTTL)).assertTrue();
      const verify = (): void => {
        expect(native.decodeInt32(handle, key)).assertEqual(17);
      };
      const inputs: (number | null | undefined)[] = [undefined, null];
      const missing = inputs[0] as number;
      const invalid = inputs[1] as number;
      expectRejectedWrite(handle, () => native.encodeInt32(handle, key, missing), verify);
      expectRejectedWrite(handle, () => native.encodeInt32(handle, key, invalid), verify);
      expectRejectedWrite(handle, () => native.encodeInt32(handle, key, 0, invalid), verify);
    });

    storeCase('invalid_auto_expiry_preserves_value_and_default', (handle: bigint) => {
      expect(native.encodeInt32(handle, key, 17, explicitTTL)).assertTrue();
      expectRejectedWrite(handle, () => native.enableAutoKeyExpire(handle, wrongNumber()), () => {
        expect(native.decodeInt32(handle, key)).assertEqual(17);
      });
      const before = nowSeconds();
      expect(native.encodeInt32(handle, key, 37)).assertTrue();
      expectExpiry(handle, before, defaultTTL);
    });

    it('invalid_optional_config_does_not_create_a_store', 0, () => {
      const mmapID = newID();
      const handle = native.mmkvWithID(mmapID, MMKV.SINGLE_PROCESS_MODE, undefined, rootDir,
        undefined, undefined, wrongNumber());
      try {
        expect(handle === 0n).assertTrue();
        expect(native.checkExist(mmapID, rootDir)).assertFalse();
      } finally {
        if (handle !== 0n) {
          native.close(handle);
        }
        if (native.checkExist(mmapID, rootDir)) {
          native.removeStorage(mmapID, rootDir);
        }
      }
    });
  });
}
