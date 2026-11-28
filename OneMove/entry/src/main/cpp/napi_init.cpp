// OneMove N-API bridge (libentry.so). Exposes:
//   getNativeVersion(): string                              [group 2]
//   add(a: number, b: number): number                       [template sanity check]
//   runModelSelfTest(resourceManager, rawfilePath): string  [group 1, vision self-test]
//   startFramePipeline(width, height, rotationDeg): string  [group 2, camera]
//   stopFramePipeline(): void                               [group 2, camera]
//   getFrameStats(): FrameStats                             [group 2, camera]
#include "napi/native_api.h"
#include "rawfile/raw_file_manager.h"
#include <hilog/log.h>
#include <string>

#include "camera/frame_pipeline.h"
#include "vision/ms_selftest.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x4D41 // 'MA'
#define LOG_TAG "OneMoveNative"

namespace {
constexpr const char *kNativeVersion = "onemove-native 0.1.0";

napi_value GetNativeVersion(napi_env env, napi_callback_info /*info*/)
{
    napi_value result = nullptr;
    napi_create_string_utf8(env, kNativeVersion, NAPI_AUTO_LENGTH, &result);
    return result;
}

napi_value Add(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) {
        napi_throw_type_error(env, nullptr, "add(a, b) expects 2 arguments");
        return nullptr;
    }

    napi_valuetype t0 = napi_undefined;
    napi_valuetype t1 = napi_undefined;
    napi_typeof(env, args[0], &t0);
    napi_typeof(env, args[1], &t1);
    if (t0 != napi_number || t1 != napi_number) {
        napi_throw_type_error(env, nullptr, "add(a, b) expects numbers");
        return nullptr;
    }

    double a = 0;
    double b = 0;
    napi_get_value_double(env, args[0], &a);
    napi_get_value_double(env, args[1], &b);

    OH_LOG_INFO(LOG_APP, "add(%{public}f, %{public}f)", a, b);

    napi_value sum = nullptr;
    napi_create_double(env, a + b, &sum);
    return sum;
}

// --- Grupo 1 (vision): autotest de inferencia. Prueba de entorno, no es la API final. ---
// runModelSelfTest(resourceManager, "models/face_detector.ms"): string
napi_value RunModelSelfTestNapi(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    std::string result;
    if (argc < 2) {
        result = "ERROR: se esperan 2 argumentos (resourceManager, ruta rawfile)";
    } else {
        char path[256] = {0};
        size_t len = 0;
        napi_get_value_string_utf8(env, args[1], path, sizeof(path) - 1, &len);
        NativeResourceManager *mgr = OH_ResourceManager_InitNativeResourceManager(env, args[0]);
        result = motionaccess::RunModelSelfTest(mgr, std::string(path, len));
        if (mgr != nullptr) {
            OH_ResourceManager_ReleaseNativeResourceManager(mgr);
        }
    }
    napi_value out;
    napi_create_string_utf8(env, result.c_str(), result.size(), &out);
    return out;
}

bool GetInt32Arg(napi_env env, napi_value v, int32_t &out)
{
    napi_valuetype t = napi_undefined;
    napi_typeof(env, v, &t);
    return t == napi_number && napi_get_value_int32(env, v, &out) == napi_ok;
}

// startFramePipeline(width, height, rotationDeg): string  -> receiving surface id
napi_value StartFramePipelineNapi(napi_env env, napi_callback_info info)
{
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t w = 0;
    int32_t h = 0;
    int32_t rot = 0;
    if (argc < 3 || !GetInt32Arg(env, args[0], w) || !GetInt32Arg(env, args[1], h) ||
        !GetInt32Arg(env, args[2], rot)) {
        napi_throw_type_error(env, nullptr, "startFramePipeline(width, height, rotationDeg) expects 3 numbers");
        return nullptr;
    }
    std::string error;
    const std::string surfaceId = motionaccess::StartFramePipeline(w, h, rot, error);
    if (surfaceId.empty()) {
        OH_LOG_ERROR(LOG_APP, "startFramePipeline failed: %{public}s", error.c_str());
        napi_throw_error(env, nullptr, error.c_str());
        return nullptr;
    }
    napi_value result = nullptr;
    napi_create_string_utf8(env, surfaceId.c_str(), surfaceId.size(), &result);
    return result;
}

napi_value StopFramePipelineNapi(napi_env env, napi_callback_info /*info*/)
{
    motionaccess::StopFramePipeline();
    napi_value undefined = nullptr;
    napi_get_undefined(env, &undefined);
    return undefined;
}

void SetNumber(napi_env env, napi_value obj, const char *name, double value)
{
    napi_value v = nullptr;
    napi_create_double(env, value, &v);
    napi_set_named_property(env, obj, name, v);
}

napi_value GetFrameStatsNapi(napi_env env, napi_callback_info /*info*/)
{
    const motionaccess::FrameStats s = motionaccess::GetFrameStats();
    napi_value obj = nullptr;
    napi_create_object(env, &obj);
    SetNumber(env, obj, "received", static_cast<double>(s.received));
    SetNumber(env, obj, "processed", static_cast<double>(s.processed));
    SetNumber(env, obj, "dropped", static_cast<double>(s.dropped));
    SetNumber(env, obj, "errors", static_cast<double>(s.errors));
    SetNumber(env, obj, "width", s.width);
    SetNumber(env, obj, "height", s.height);
    SetNumber(env, obj, "rowStride", s.rowStride);
    SetNumber(env, obj, "rotationDeg", s.rotationDeg);
    SetNumber(env, obj, "processedFps", s.processedFps);
    SetNumber(env, obj, "meanLuma", s.meanLuma);
    SetNumber(env, obj, "lastProcessMs", s.lastProcessMs);
    napi_value running = nullptr;
    napi_get_boolean(env, s.running, &running);
    napi_set_named_property(env, obj, "running", running);
    return obj;
}
} // namespace

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = {
        {"getNativeVersion", nullptr, GetNativeVersion, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"add", nullptr, Add, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"runModelSelfTest", nullptr, RunModelSelfTestNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"startFramePipeline", nullptr, StartFramePipelineNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stopFramePipeline", nullptr, StopFramePipelineNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getFrameStats", nullptr, GetFrameStatsNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module oneMoveModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterEntryModule(void)
{
    napi_module_register(&oneMoveModule);
}
