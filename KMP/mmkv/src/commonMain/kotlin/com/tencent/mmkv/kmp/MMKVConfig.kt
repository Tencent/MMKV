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

/**
 * The all-in-one configuration for creating an MMKV instance.
 *
 * Note: Encryption (AES-CFB) only protects against unauthorized data reading (confidentiality),
 * not against intentional tampering, corruption, or rollback by someone with write access to the storage files.
 */
data class MMKVConfig(
    val mode: Int = MMKVMode.SINGLE_PROCESS,
    val cryptKey: String? = null,
    val aes256: Boolean = false,
    val rootPath: String? = null,
    val expectedCapacity: Long = 0,
    val enableKeyExpire: Boolean? = null,
    val expiredInSeconds: UInt = 0u,
    val enableCompareBeforeSet: Boolean = false,
    val recover: MMKVRecoverStrategic? = null,
    val itemSizeLimit: UInt = 0u,
    // opt-in: rotate IV via a full writeback on the first write after load for encrypted instances
    // Note: triggers a full file rewrite on the first write after each load (write amplification on large stores).
    val rotateIVOnFirstWrite: Boolean = false,
)
