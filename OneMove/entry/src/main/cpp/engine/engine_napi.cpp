#include "engine/engine_napi.h"

#include <cstdio>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include <hilog/log.h>

#include "engine/engine_host.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x4D41
#define LOG_TAG "OneMoveEngine"

// N-API bridge of the real gesture engine (docs/integration-contract.md §5).
//   initEngine(modelPaths: string[], onEvent: (kind: number, payload: string) => void): number
//   releaseEngine(): void
// The engine runs on the camera worker thread. Its events are delivered to ArkTS through a
// napi_threadsafe_function, so onEvent always runs on the ArkTS thread:
//   kind 0 = gesture, payload = GestureEvent JSON (contract v1)
//   kind 1 = engine status, payload = {"state": EngineState, "message": string}

namespace {

struct EventMsg {
    int32_t kind = 0;
    std::string payload;
};

std::mutex g_tsfnMtx;
napi_threadsafe_function g_tsfn = nullptr;

void CallJs(napi_env env, napi_value jsCallback, void * /*context*/, void *data)
{
    std::unique_ptr<EventMsg> msg(static_cast<EventMsg *>(data));
    if (env == nullptr || jsCallback == nullptr || !msg) {
        return;
    }
    napi_value args[2] = {nullptr, nullptr};
    napi_create_int32(env, msg->kind, &args[0]);
    napi_create_string_utf8(env, msg->payload.c_str(), msg->payload.size(), &args[1]);
    napi_value undefined = nullptr;
    napi_get_undefined(env, &undefined);
    napi_call_function(env, undefined, jsCallback, 2, args, nullptr);
}

void Emit(int32_t kind, std::string payload)
{
    std::lock_guard<std::mutex> lk(g_tsfnMtx);
    if (g_tsfn == nullptr) {
        return;
    }
    auto *msg = new EventMsg();
    msg->kind = kind;
    msg->payload = std::move(payload);
    if (napi_call_threadsafe_function(g_tsfn, msg, napi_tsfn_nonblocking) != napi_ok) {
        delete msg;
    }
}

std::string JsonEscape(const std::string &s)
{
    std::string out;
    for (char c : s) {
        if (c == '"' || c == '\\') {
            out.push_back('\\');
            out.push_back(c);
        } else if (static_cast<unsigned char>(c) < 0x20) {
            out.push_back(' ');
        } else {
            out.push_back(c);
        }
    }
    return out;
}

void ReleaseTsfn()
{
    std::lock_guard<std::mutex> lk(g_tsfnMtx);
    if (g_tsfn != nullptr) {
        napi_release_threadsafe_function(g_tsfn, napi_tsfn_release);
        g_tsfn = nullptr;
    }
}

bool GetStringArray(napi_env env, napi_value arr, std::vector<std::string> &out)
{
    bool isArray = false;
    if (napi_is_array(env, arr, &isArray) != napi_ok || !isArray) {
        return false;
    }
    uint32_t n = 0;
    napi_get_array_length(env, arr, &n);
    for (uint32_t i = 0; i < n; ++i) {
        napi_value el = nullptr;
        if (napi_get_element(env, arr, i, &el) != napi_ok) {
            return false;
        }
        size_t len = 0;
        if (napi_get_value_string_utf8(env, el, nullptr, 0, &len) != napi_ok) {
            return false;
        }
        std::string s(len, '\0');
        size_t written = 0;
        if (napi_get_value_string_utf8(env, el, s.data(), len + 1, &written) != napi_ok) {
            return false;
        }
        s.resize(written);
        out.push_back(std::move(s));
    }
    return true;
}

napi_value InitEngineNapi(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_value result = nullptr;
    std::vector<std::string> paths;
    napi_valuetype cbType = napi_undefined;
    if (argc < 2 || !GetStringArray(env, args[0], paths) || napi_typeof(env, args[1], &cbType) != napi_ok ||
        cbType != napi_function) {
        napi_throw_type_error(env, nullptr, "initEngine(modelPaths: string[], onEvent: function) expected");
        return nullptr;
    }

    ReleaseTsfn();
    napi_value resourceName = nullptr;
    napi_create_string_utf8(env, "OneMoveEngineEvents", NAPI_AUTO_LENGTH, &resourceName);
    napi_threadsafe_function tsfn = nullptr;
    if (napi_create_threadsafe_function(env, args[1], nullptr, resourceName, 0, 1, nullptr, nullptr, nullptr, CallJs,
                                        &tsfn) != napi_ok) {
        napi_throw_error(env, nullptr, "cannot create the event callback");
        return nullptr;
    }
    {
        std::lock_guard<std::mutex> lk(g_tsfnMtx);
        g_tsfn = tsfn;
    }

    auto onGesture = [](const motionaccess::GestureEventNative &e) {
        char buf[256];
        std::snprintf(buf, sizeof(buf),
                      "{\"schemaVersion\":%d,\"gesture\":\"%s\",\"confidence\":%.3f,\"durationMs\":%d,"
                      "\"timestampMs\":%lld}",
                      motionaccess::kSchemaVersion, JsonEscape(e.gesture).c_str(), static_cast<double>(e.confidence),
                      static_cast<int>(e.durationMs), static_cast<long long>(e.timestampMs));
        Emit(0, buf);
    };
    auto onStatus = [](const motionaccess::StatusEventNative &e) {
        std::string json = "{\"state\":" + std::to_string(static_cast<int>(e.state)) + ",\"message\":\"" +
                           JsonEscape(e.message) + "\"}";
        Emit(1, std::move(json));
    };

    std::string name;
    const int32_t rc = motionaccess::EngineHostInit(paths, onGesture, onStatus, name);
    if (rc != motionaccess::kOk) {
        OH_LOG_ERROR(LOG_APP, "initEngine failed: %{public}d", rc);
        ReleaseTsfn();
    } else {
        OH_LOG_INFO(LOG_APP, "engine ready: %{public}s", name.c_str());
    }
    napi_create_int32(env, rc, &result);
    return result;
}

napi_value ReleaseEngineNapi(napi_env env, napi_callback_info /*info*/)
{
    motionaccess::EngineHostRelease(); // first: no more events after this returns
    ReleaseTsfn();
    napi_value undefined = nullptr;
    napi_get_undefined(env, &undefined);
    return undefined;
}

} // namespace

void RegisterEngineNapi(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = {
        {"initEngine", nullptr, InitEngineNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"releaseEngine", nullptr, ReleaseEngineNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
}
