/*
 * Copyright (C) 2026 THL A29 Limited, a Tencent company.
 * Licensed under the BSD 3-Clause License.
 */

import native from 'libmmkv.so';

// Bypass the ArkTS handler type to exercise native validation of a non-callable method.
export function initializeWithInvalidCallback(rootDir, cacheDir, logLevel) {
  native.initialize(rootDir, cacheDir, logLevel, {
    wantLogRedirect() { return false; },
    mmkvLog() {},
    onMMKVCRCCheckFail() { return 0; },
    onMMKVFileLengthError() { return 0; },
    wantContentChangeNotification() { return false; },
    onContentChangedByOuterProcess() {},
    onMMKVContentLoadSuccessfully: 0
  });
}
