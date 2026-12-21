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

package mmkv

import (
	"fmt"
	"testing"
	"time"
	//     "regexp"
)

func TestVersionEmpty(t *testing.T) {
	msg := Version()
	if msg == "" {
		t.Fatalf("Version() == \"\"")
	}
}

func TestGetExpireTimeForKey(t *testing.T) {
	rootDir := t.TempDir()
	InitializeMMKVWithLogLevel(rootDir, MMKVLogNone)
	kv := MMKVWithIDAndConfig("expire_time", Config{RootPath: rootDir})
	defer kv.Close()

	if !kv.SetString("value", "disabled") {
		t.Fatal("SetString failed")
	}
	if got := kv.GetExpireTimeForKey("disabled"); got != 0 {
		t.Fatalf("disabled expiration = %d, want 0", got)
	}
	if got := kv.GetExpireTimeForKey("missing"); got != 0 {
		t.Fatalf("missing key = %d, want 0", got)
	}
	if !kv.EnableAutoKeyExpire(MMKV_Expire_Never) || !kv.SetStringExpire("value", "never", 0) {
		t.Fatal("enabling expiration or SetStringExpire failed")
	}
	for _, key := range []string{"never", "missing", ""} {
		if got := kv.GetExpireTimeForKey(key); got != 0 {
			t.Fatalf("GetExpireTimeForKey(%q) = %d, want 0", key, got)
		}
	}

	before := uint32(time.Now().Unix())
	if !kv.SetStringExpire("value", "finite", 60) {
		t.Fatal("SetStringExpire failed")
	}
	after := uint32(time.Now().Unix())
	if got := kv.GetExpireTimeForKey("finite"); got < before+60 || got > after+60 {
		t.Fatalf("finite expiration = %d, want [%d, %d]", got, before+60, after+60)
	}
	const maxUint32 = ^uint32(0)
	if !kv.SetStringExpire("value", "saturated", maxUint32) {
		t.Fatal("SetStringExpire failed")
	}
	if got := kv.GetExpireTimeForKey("saturated"); got != maxUint32 {
		t.Fatalf("saturated expiration = %d, want %d", got, maxUint32)
	}

	if !kv.SetStringExpire("value", "expired", 1) {
		t.Fatal("SetStringExpire failed")
	}
	expires := kv.GetExpireTimeForKey("expired")
	time.Sleep(time.Until(time.Unix(int64(expires), 0)) + 100*time.Millisecond)
	// Inspect before any contains/read operation can purge the entry.
	for i := 0; i < 2; i++ {
		if got := kv.GetExpireTimeForKey("expired"); got != expires {
			t.Fatalf("expired entry = %d, want %d before purge", got, expires)
		}
	}
	if got := kv.GetString("expired"); got != "" {
		t.Fatalf("GetString(expired) = %q, want empty", got)
	}
	if got := kv.GetExpireTimeForKey("expired"); got != 0 {
		t.Fatalf("purged entry = %d, want 0", got)
	}
}

func TestRemoveKeys(t *testing.T) {
	rootDir := t.TempDir()
	InitializeMMKVWithLogLevel(rootDir, MMKVLogNone)
	kv := MMKVWithIDAndConfig("remove_keys", Config{RootPath: rootDir})
	defer kv.Close()

	// keys built at run time, not string literals
	keys := make([]string, 0, 4)
	for i := 0; i < 4; i++ {
		key := fmt.Sprintf("key%d", i)
		if !kv.SetInt32(int32(i), key) {
			t.Fatalf("SetInt32(%q) failed", key)
		}
		keys = append(keys, key)
	}

	kv.RemoveKeys([]string{keys[0], "", keys[1]})
	for i, key := range keys {
		if got, want := kv.Contains(key), i >= 2; got != want {
			t.Fatalf("Contains(%q) = %v, want %v", key, got, want)
		}
	}

	if !kv.SetString("value", "literal") {
		t.Fatal("SetString failed")
	}
	kv.RemoveKeys(kv.AllKeys())
	if got := kv.Count(); got != 0 {
		t.Fatalf("Count() = %d after removing all keys, want 0", got)
	}
}

func TestSetBytesEmpty(t *testing.T) {
	rootDir := t.TempDir()
	InitializeMMKVWithLogLevel(rootDir, MMKVLogNone)
	kv := MMKVWithIDAndConfig("set_bytes_empty", Config{RootPath: rootDir})
	defer kv.Close()

	// Overwrite non-empty values with empty bytes, "", and a zero-length substring.
	nonEmpty := []byte("old")
	if !kv.SetBytes(nonEmpty, "bytes") || !kv.SetString("old", "str") || !kv.SetString("old", "substr") {
		t.Fatal("failed to seed non-empty values")
	}
	if !kv.SetBytes([]byte{}, "bytes") {
		t.Fatal("SetBytes([]byte{}) failed")
	}
	if !kv.SetString("", "str") {
		t.Fatal("SetString(\"\") failed")
	}
	if !kv.SetString("x"[0:0], "substr") {
		t.Fatal("SetString(\"x\"[0:0]) failed")
	}

	// nil []byte removes existing keys and is a no-op returning true for missing keys.
	if !kv.SetBytes(nonEmpty, "removed") {
		t.Fatal("failed to seed key for nil removal")
	}
	if !kv.SetBytes(nil, "removed") {
		t.Fatal("SetBytes(nil) failed for existing key")
	}
	if !kv.SetBytes(nil, "missing") {
		t.Fatal("SetBytes(nil) failed for missing key")
	}

	kv.ClearMemoryCache()
	if !kv.Contains("bytes") || len(kv.GetBytes("bytes")) != 0 {
		t.Fatalf("bytes after reload: contains=%v value=%v, want empty value", kv.Contains("bytes"), kv.GetBytes("bytes"))
	}
	for _, key := range []string{"str", "substr"} {
		if !kv.Contains(key) || kv.GetString(key) != "" {
			t.Fatalf("%s after reload: contains=%v value=%q, want empty string", key, kv.Contains(key), kv.GetString(key))
		}
	}
	if kv.Contains("removed") || kv.Contains("missing") {
		t.Fatalf("nil removal failed: removed=%v missing=%v", kv.Contains("removed"), kv.Contains("missing"))
	}

	// Expiration enabled: empty values store expiration metadata; nil removes the key.
	if !kv.EnableAutoKeyExpire(60) {
		t.Fatal("EnableAutoKeyExpire failed")
	}
	if !kv.SetBytesExpire(nonEmpty, "exp_bytes_default", MMKV_Expire_Never) ||
		!kv.SetBytes(nonEmpty, "exp_bytes_never") ||
		!kv.SetStringExpire("old", "exp_str_default", MMKV_Expire_Never) ||
		!kv.SetString("old", "exp_str_never") ||
		!kv.SetBytes(nonEmpty, "exp_removed") {
		t.Fatal("failed to seed expiring values")
	}

	before := uint32(time.Now().Unix())
	if !kv.SetBytes([]byte{}, "exp_bytes_default") ||
		!kv.SetBytesExpire([]byte{}, "exp_bytes_never", MMKV_Expire_Never) ||
		!kv.SetString("", "exp_str_default") ||
		!kv.SetStringExpire("", "exp_str_never", MMKV_Expire_Never) ||
		!kv.SetBytesExpire([]byte{}, "exp_bytes_ttl", 1) {
		t.Fatal("failed to store empty values with expiration enabled")
	}
	after := uint32(time.Now().Unix())
	if !kv.SetBytesExpire(nil, "exp_removed", 60) {
		t.Fatal("SetBytesExpire(nil) failed")
	}

	kv.ClearMemoryCache()
	for _, key := range []string{"exp_bytes_default", "exp_str_default"} {
		if !kv.Contains(key) {
			t.Fatalf("%s was not stored", key)
		}
		if got := kv.GetExpireTimeForKey(key); got < before+60 || got > after+60 {
			t.Fatalf("GetExpireTimeForKey(%q) = %d, want [%d, %d]", key, got, before+60, after+60)
		}
	}
	for _, key := range []string{"exp_bytes_never", "exp_str_never"} {
		if !kv.Contains(key) {
			t.Fatalf("%s was not stored", key)
		}
		if got := kv.GetExpireTimeForKey(key); got != 0 {
			t.Fatalf("GetExpireTimeForKey(%q) = %d, want 0", key, got)
		}
	}
	if len(kv.GetBytes("exp_bytes_default")) != 0 || len(kv.GetBytes("exp_bytes_never")) != 0 {
		t.Fatal("expected empty byte slices after reload")
	}
	if kv.GetString("exp_str_default") != "" || kv.GetString("exp_str_never") != "" {
		t.Fatal("expected empty strings after reload")
	}
	if kv.Contains("exp_removed") || kv.GetExpireTimeForKey("exp_removed") != 0 {
		t.Fatal("SetBytesExpire(nil) did not remove key and expiration")
	}

	expires := kv.GetExpireTimeForKey("exp_bytes_ttl")
	if expires == 0 {
		t.Fatal("exp_bytes_ttl missing expiration timestamp")
	}
	time.Sleep(time.Until(time.Unix(int64(expires), 0)) + 100*time.Millisecond)
	if kv.Contains("exp_bytes_ttl") {
		t.Fatal("exp_bytes_ttl should have expired")
	}
}
