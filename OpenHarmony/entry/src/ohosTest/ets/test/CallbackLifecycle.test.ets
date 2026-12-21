/*
 * Copyright (C) 2026 THL A29 Limited, a Tencent company.
 * Licensed under the BSD 3-Clause License.
 */

import { abilityDelegatorRegistry } from '@kit.TestKit';
import { afterEach, beforeAll, describe, expect, it } from '@ohos/hypium';
import { MMKV, MMKVHandler, MMKVLogLevel } from '@tencent/mmkv';
import native from 'libmmkv.so';
import { initializeWithInvalidCallback } from './CallbackLifecycle';

class RecordingHandler extends MMKVHandler {
  logQueries: number = 0;
  changeQueries: number = 0;
  logs: number = 0;
  loads: number = 0;
  lastID: string = '';

  public wantLogRedirect(): boolean {
    this.logQueries++;
    return true;
  }

  public wantContentChangeNotification(): boolean {
    this.changeQueries++;
    return true;
  }

  public mmkvLog(level: MMKVLogLevel, file: string, line: number, func: string, message: string): void {
    this.logs++;
  }

  public onMMKVContentLoadSuccessfully(mmapID: string): void {
    this.loads++;
    this.lastID = mmapID;
  }
}

class ReplacementHandler extends RecordingHandler {
  public onMMKVContentLoadSuccessfully(mmapID: string): void {
    super.onMMKVContentLoadSuccessfully('replacement:' + mmapID);
  }
}

class ReentrantHandler extends RecordingHandler {
  replace?: () => void;

  public onMMKVContentLoadSuccessfully(mmapID: string): void {
    super.onMMKVContentLoadSuccessfully(mmapID);
    const replace = this.replace;
    this.replace = undefined;
    if (replace) {
      replace();
    }
  }
}

class ThrowingHandler extends RecordingHandler {
  failure: Error = new Error('content change preference failed');

  public wantContentChangeNotification(): boolean {
    throw this.failure;
  }
}

export default function callbackLifecycleTest(): void {
  describe('CallbackLifecycle', () => {
    let rootDir: string = '';
    let cacheDir: string = '';

    beforeAll(() => {
      const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      rootDir = context.filesDir + '/mmkv_callback_lifecycle';
      cacheDir = context.cacheDir;
    });

    afterEach(() => {
      MMKV.initializeWithPath(rootDir, cacheDir, MMKVLogLevel.LevelInfo);
    });

    const install = (handler: MMKVHandler): void => {
      MMKV.initializeWithPath(rootDir, cacheDir, MMKVLogLevel.LevelInfo, handler);
    };

    const reloadStore = (): string => {
      const id = 'callback_' + Date.now().toString() + '_' + Math.random().toString().slice(2);
      expect(MMKV.checkExist(id, rootDir)).assertFalse();
      const kv = MMKV.mmkvWithID(id, MMKV.SINGLE_PROCESS_MODE, undefined, rootDir);
      try {
        expect(kv.encodeInt32('key', 123)).assertTrue();
        kv.clearMemoryCache();
        expect(kv.decodeInt32('key')).assertEqual(123);
      } finally {
        kv.close();
        expect(MMKV.removeStorage(id, rootDir)).assertTrue();
      }
      return id;
    };

    const expectActiveHandler = (active: RecordingHandler): void => {
      const logs = active.logs;
      const id = reloadStore();
      expect(active.lastID).assertEqual(id);
      expect(active.logs > logs).assertTrue();
    };

    it('replacement_invokes_new_methods_with_new_receiver', 0, () => {
      const original = new RecordingHandler();
      install(original);
      expectActiveHandler(original);
      const oldLoads = original.loads;
      const oldLogs = original.logs;

      const replacement = new ReplacementHandler();
      install(replacement);
      install(replacement);
      const newLogs = replacement.logs;
      const nextID = reloadStore();
      expect(replacement.lastID).assertEqual('replacement:' + nextID);
      expect(replacement.logs > newLogs).assertTrue();
      expect(replacement.logQueries).assertEqual(2);
      expect(replacement.changeQueries).assertEqual(2);
      expect(original.loads).assertEqual(oldLoads);
      expect(original.logs).assertEqual(oldLogs);
      expect(original.logQueries).assertEqual(1);
      expect(original.changeQueries).assertEqual(1);
    });

    it('can_replace_handler_from_a_callback', 0, () => {
      const original = new ReentrantHandler();
      const next = new RecordingHandler();
      original.replace = (): void => {
        install(next);
      };
      install(original);
      const firstID = reloadStore();
      expect(original.lastID).assertEqual(firstID);
      expectActiveHandler(next);
      expect(original.lastID).assertEqual(firstID);
    });

    it('omitted_native_handler_unregisters_and_can_be_replaced', 0, () => {
      const handler = new RecordingHandler();
      install(handler);
      expectActiveHandler(handler);
      const loads = handler.loads;
      const logs = handler.logs;

      native.initialize(rootDir, cacheDir, MMKVLogLevel.LevelInfo);
      reloadStore();
      const replacement = new RecordingHandler();
      install(replacement);
      expectActiveHandler(replacement);
      expect(handler.loads).assertEqual(loads);
      expect(handler.logs).assertEqual(logs);
    });

    it('explicit_undefined_handler_unregisters', 0, () => {
      const handler = new RecordingHandler();
      install(handler);
      expectActiveHandler(handler);
      const loads = handler.loads;
      const logs = handler.logs;

      MMKV.initializeWithPath(rootDir, cacheDir, MMKVLogLevel.LevelInfo, undefined);
      reloadStore();
      expect(handler.loads).assertEqual(loads);
      expect(handler.logs).assertEqual(logs);
    });

    it('invalid_callback_preserves_active_handler', 0, () => {
      const active = new RecordingHandler();
      install(active);
      let rejected = false;
      try {
        initializeWithInvalidCallback(rootDir, cacheDir, MMKVLogLevel.LevelNone);
      } catch (error) {
        rejected = error instanceof TypeError;
      }
      expect(rejected).assertTrue();
      expectActiveHandler(active);
    });

    it('throwing_preference_preserves_active_handler_and_error', 0, () => {
      const active = new RecordingHandler();
      install(active);
      const candidate = new ThrowingHandler();
      let rejected = false;
      try {
        MMKV.initializeWithPath(rootDir, cacheDir, MMKVLogLevel.LevelNone, candidate);
      } catch (error) {
        rejected = error === candidate.failure;
      }
      expect(rejected).assertTrue();
      expect(candidate.logQueries).assertEqual(1);
      expectActiveHandler(active);
      expect(candidate.loads).assertEqual(0);
      expect(candidate.logs).assertEqual(0);
    });
  });
}
