#include <algorithm>
#include <string>
#include <vector>

#include "napi/native_api.h"
#include "rawfile/raw_file_manager.h"
#include "vision/ms_selftest.h"
#include "vision/static_image_test.h"
#include "vision/live_napi.h"

static napi_value Add(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2] = {nullptr};

    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_valuetype valuetype0;
    napi_typeof(env, args[0], &valuetype0);

    napi_valuetype valuetype1;
    napi_typeof(env, args[1], &valuetype1);

    double value0;
    napi_get_value_double(env, args[0], &value0);

    double value1;
    napi_get_value_double(env, args[1], &value1);

    napi_value sum;
    napi_create_double(env, value0 + value1, &sum);

    return sum;

}

// --- Grupo 1 (vision): autotest de inferencia. Prueba de entorno, no es la API final. ---
// runModelSelfTest(resourceManager, "models/face_detector.ms"): string
static napi_value RunModelSelfTestNapi(napi_env env, napi_callback_info info)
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

// runStaticImage(resourceManager, rgba: ArrayBuffer, width, height, strideBytes): { report, overlay }
// Hito 1: una imagen real (RGBA8888 decodificada en ArkTS) por detector y landmarks.
static napi_value RunStaticImageNapi(napi_env env, napi_callback_info info)
{
    size_t argc = 5;
    napi_value args[5] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_value result;
    napi_create_object(env, &result);
    std::string report;
    std::vector<uint8_t> overlay;
    int overlayW = 0, overlayH = 0;

    void *data = nullptr;
    size_t byteLen = 0;
    int32_t width = 0, height = 0, stride = 0;
    if (argc < 5 || napi_get_arraybuffer_info(env, args[1], &data, &byteLen) != napi_ok ||
        napi_get_value_int32(env, args[2], &width) != napi_ok || napi_get_value_int32(env, args[3], &height) != napi_ok ||
        napi_get_value_int32(env, args[4], &stride) != napi_ok) {
        report = "ERROR: se esperan (resourceManager, ArrayBuffer rgba, width, height, stride)\n";
    } else if (width <= 0 || height <= 0 || stride < width * 4 ||
               byteLen < static_cast<size_t>(stride) * static_cast<size_t>(height)) {
        report = "ERROR: buffer mas pequeno que stride*height (" + std::to_string(byteLen) + " bytes)\n";
    } else {
        NativeResourceManager *mgr = OH_ResourceManager_InitNativeResourceManager(env, args[0]);
        motionaccess::StaticImageResult r = motionaccess::RunStaticImageTest(
            mgr, static_cast<const uint8_t *>(data), width, height, stride);
        if (mgr != nullptr) {
            OH_ResourceManager_ReleaseNativeResourceManager(mgr);
        }
        report = r.report;
        overlay = std::move(r.overlayRgba);
        overlayW = r.overlayWidth;
        overlayH = r.overlayHeight;
    }

    napi_value reportVal;
    napi_create_string_utf8(env, report.c_str(), report.size(), &reportVal);
    napi_set_named_property(env, result, "report", reportVal);

    void *outData = nullptr;
    napi_value overlayBuf;
    napi_create_arraybuffer(env, overlay.size(), &outData, &overlayBuf);
    if (outData != nullptr && !overlay.empty()) {
        std::copy(overlay.begin(), overlay.end(), static_cast<uint8_t *>(outData));
    }
    napi_set_named_property(env, result, "overlay", overlayBuf);
    napi_value ow, oh;
    napi_create_int32(env, overlayW, &ow);
    napi_create_int32(env, overlayH, &oh);
    napi_set_named_property(env, result, "overlayWidth", ow);
    napi_set_named_property(env, result, "overlayHeight", oh);
    return result;
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = {
        { "add", nullptr, Add, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "runModelSelfTest", nullptr, RunModelSelfTestNapi, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "runStaticImage", nullptr, RunStaticImageNapi, nullptr, nullptr, nullptr, napi_default, nullptr }
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    RegisterLiveNapi(env, exports);  // Grupo 1: prueba de video en vivo
    return exports;
}
EXTERN_C_END

static napi_module demoModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = ((void*)0),
    .reserved = { 0 },
};

extern "C" __attribute__((constructor)) void RegisterEntryModule(void)
{
    napi_module_register(&demoModule);
}
