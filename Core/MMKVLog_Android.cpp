/*
 * Tencent is pleased to support the open source community by making
 * MMKV available.
 *
 * Copyright (C) 2019 THL A29 Limited, a Tencent company.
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

#include "MMKVLog.h"

#ifdef ENABLE_MMKV_LOG
#   ifdef MMKV_OHOS
#   include <hilog/log.h>
#   include <cstdarg>
#   include <string>

using namespace std;

constexpr auto APP_NAME = "MMKV";

static LogLevel MMKVLogLevelDesc(MMKVLogLevel level) {
    switch (level) {
    case MMKVLogDebug:
        return LOG_DEBUG;
    case MMKVLogInfo:
        return LOG_INFO;
    case MMKVLogWarning:
        return LOG_WARN;
    case MMKVLogError:
        return LOG_ERROR;
    default:
        return LOG_INFO;
    }
}

void mmkv::logToOHOS(MMKVLogLevel level, const char *file, int line, const char *function, MMKVLog_t message) {
    auto desc = MMKVLogLevelDesc(level);
    OH_LOG_Print(LOG_APP, desc, 0, APP_NAME, "<%{public}s:%{public}d::%{public}s> %{public}s",
                 file, line, function, message.c_str());
}

void _MMKVLogWithLevel(MMKVLogLevel level, const char *filename, const char *func, int line, const char *format, ...) {
    if (level >= g_currentLogLevel) {
        string message;
        char buffer[16];

        va_list args;
        va_start(args, format);
        auto length = std::vsnprintf(buffer, sizeof(buffer), format, args);
        va_end(args);

        if (length < 0) { // something wrong
            message = {};
        } else if (length < sizeof(buffer)) {
            message = string(buffer, static_cast<unsigned long>(length));
        } else {
            message.resize(static_cast<unsigned long>(length), '\0');
            va_start(args, format);
            std::vsnprintf(const_cast<char *>(message.data()), static_cast<size_t>(length) + 1, format, args);
            va_end(args);
        }

        if (auto handler = g_handler.load()) {
            handler->mmkvLog(level, filename, line, func, message);
        } else {
            mmkv::logToOHOS(level, filename, line, func, message);
        }
    }
}

#    elif defined(MMKV_ANDROID)
#        include <android/log.h>
#        include <cstdarg>
#        include <string>

using namespace std;

constexpr auto APP_NAME = "MMKV";

static android_LogPriority MMKVLogLevelDesc(MMKVLogLevel level) {
    switch (level) {
        case MMKVLogDebug:
            return ANDROID_LOG_DEBUG;
        case MMKVLogInfo:
            return ANDROID_LOG_INFO;
        case MMKVLogWarning:
            return ANDROID_LOG_WARN;
        case MMKVLogError:
            return ANDROID_LOG_ERROR;
        default:
            return ANDROID_LOG_UNKNOWN;
    }
}

void mmkv::logToAndroid(MMKVLogLevel level, const char *file, int line, const char *function, MMKVLog_t message) {
    __android_log_print(MMKVLogLevelDesc(level), APP_NAME, "<%s:%d::%s> %s", file, line, function, message.c_str());
}

void _MMKVLogWithLevel(MMKVLogLevel level, const char *filename, const char *func, int line, const char *format, ...) {
    if (level >= g_currentLogLevel) {
        string message;
        char buffer[16];

        va_list args;
        va_start(args, format);
        auto length = std::vsnprintf(buffer, sizeof(buffer), format, args);
        va_end(args);

        if (length < 0) { // something wrong
            message = {};
        } else if (length < sizeof(buffer)) {
            message = string(buffer, static_cast<unsigned long>(length));
        } else {
            message.resize(static_cast<unsigned long>(length), '\0');
            va_start(args, format);
            std::vsnprintf(const_cast<char *>(message.data()), static_cast<size_t>(length) + 1, format, args);
            va_end(args);
        }

        if (g_handler) {
            g_handler->mmkvLog(level, filename, line, func, message);
        } else {
            mmkv::logToAndroid(level, filename, line, func, message);
        }
    }
}
#    endif // MMKV_ANDROID

#else // ENABLE_MMKV_LOG
#    if defined(MMKV_OHOS)
void mmkv::logToOHOS(MMKVLogLevel, const char *, int, const char *, MMKVLog_t) {}
#    elif defined(MMKV_ANDROID)
void mmkv::logToAndroid(MMKVLogLevel, const char *, int, const char *, MMKVLog_t) {}
#    endif
#endif // ENABLE_MMKV_LOG
