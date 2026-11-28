#include "vision/live_napi.h"

#include <algorithm>
#include <memory>
#include <string>

#include "rawfile/raw_file_manager.h"
#include "vision/live_engine.h"

// Puente N-API de la PRUEBA DE VIDEO (grupo 1). Aislado en este fichero para no tocar napi_init.cpp
// mas que para registrarlo. No es la API final del contrato.

namespace {

std::unique_ptr<motionaccess::LiveEngine> g_engine;

napi_value MakeString(napi_env env, const std::string &s)
{
    napi_value v;
    napi_create_string_utf8(env, s.c_str(), s.size(), &v);
    return v;
}

void SetNum(napi_env env, napi_value obj, const char *name, double value)
{
    napi_value v;
    napi_create_double(env, value, &v);
    napi_set_named_property(env, obj, name, v);
}

void SetBool(napi_env env, napi_value obj, const char *name, bool value)
{
    napi_value v;
    napi_get_boolean(env, value, &v);
    napi_set_named_property(env, obj, name, v);
}

bool GetInt(napi_env env, napi_value v, int *out)
{
    int32_t x = 0;
    if (napi_get_value_int32(env, v, &x) != napi_ok) return false;
    *out = x;
    return true;
}

bool GetBool(napi_env env, napi_value v, bool *out)
{
    return napi_get_value_bool(env, v, out) == napi_ok;
}

bool GetPlane(napi_env env, napi_value buf, napi_value rowStride, napi_value pixelStride, motionaccess::Plane *p)
{
    void *data = nullptr;
    size_t len = 0;
    if (napi_get_arraybuffer_info(env, buf, &data, &len) != napi_ok || data == nullptr) return false;
    p->data = static_cast<const uint8_t *>(data);
    p->size = len;
    return GetInt(env, rowStride, &p->rowStride) && GetInt(env, pixelStride, &p->pixelStride);
}

// liveInit(resourceManager): string  ("OK" o el error)
napi_value LiveInit(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) return MakeString(env, "ERROR: falta resourceManager");
    NativeResourceManager *mgr = OH_ResourceManager_InitNativeResourceManager(env, args[0]);
    auto engine = std::make_unique<motionaccess::LiveEngine>();
    std::string err;
    const bool ok = engine->Init(mgr, &err);
    if (mgr != nullptr) OH_ResourceManager_ReleaseNativeResourceManager(mgr);
    if (!ok) {
        g_engine.reset();
        return MakeString(env, "ERROR: " + err);
    }
    g_engine = std::move(engine);
    return MakeString(env, "OK");
}

// liveRelease(): void
napi_value LiveRelease(napi_env env, napi_callback_info info)
{
    (void)info;
    g_engine.reset();
    napi_value undef;
    napi_get_undefined(env, &undef);
    return undef;
}

// liveProcessFrame(format, yBuf, yRowStride, yPixelStride, uBuf, uRowStride, uPixelStride,
//                  vBuf, vRowStride, vPixelStride, width, height, rotation, mirror, swapUV): LiveResult
napi_value LiveProcessFrame(napi_env env, napi_callback_info info)
{
    constexpr size_t kArgs = 15;
    size_t argc = kArgs;
    napi_value a[kArgs] = {nullptr};
    napi_get_cb_info(env, info, &argc, a, nullptr, nullptr);

    napi_value result;
    napi_create_object(env, &result);
    std::string status;
    motionaccess::LiveResult r;

    motionaccess::LiveFrame f;
    int format = 0;
    bool good = argc >= kArgs && g_engine != nullptr;
    if (!good) {
        status = (g_engine == nullptr) ? "ERROR: motor no inicializado (liveInit)" : "ERROR: faltan argumentos";
    } else {
        good = GetInt(env, a[0], &format) && GetPlane(env, a[1], a[2], a[3], &f.y) &&
               GetInt(env, a[10], &f.width) && GetInt(env, a[11], &f.height) && GetInt(env, a[12], &f.rotation) &&
               GetBool(env, a[13], &f.mirror) && GetBool(env, a[14], &f.swapUV);
        if (good && format == 0) {
            good = GetPlane(env, a[4], a[5], a[6], &f.u) && GetPlane(env, a[7], a[8], a[9], &f.v);
        } else if (good && format == 2) {
            // Un solo buffer NV21 (formato 25 del ImageReceiver): plano Y (rowStride*height bytes) seguido de VU
            // entrelazado con el mismo rowStride. swapUV lo trata como NV12.
            const size_t off = static_cast<size_t>(f.y.rowStride) * static_cast<size_t>(std::max(f.height, 0));
            if (off + 2 > f.y.size) {
                good = false;
            } else {
                f.v.data = f.y.data + off;
                f.v.size = f.y.size - off;
                f.u.data = f.y.data + off + 1;
                f.u.size = f.y.size - off - 1;
                f.u.rowStride = f.v.rowStride = f.y.rowStride;
                f.u.pixelStride = f.v.pixelStride = 2;
            }
        }
        if (!good) status = "ERROR: argumentos invalidos";
    }
    if (good) {
        f.format = (format == 1) ? motionaccess::FrameFormat::kRgba : motionaccess::FrameFormat::kYuv420;
        r = g_engine->Process(f);
        status = r.status;
    }

    napi_set_named_property(env, result, "status", MakeString(env, status));
    SetBool(env, result, "ok", good && r.ok);
    SetBool(env, result, "faceFound", r.faceFound);
    SetNum(env, result, "convertMs", r.convertMs);
    SetNum(env, result, "detectMs", r.detectMs);
    SetNum(env, result, "landmarkMs", r.landmarkMs);
    SetNum(env, result, "totalMs", r.totalMs);
    SetNum(env, result, "faceScore", r.faceScore);
    SetNum(env, result, "presence", r.presence);
    SetNum(env, result, "rollDeg", r.features.rollDeg);
    SetNum(env, result, "yawDeg", r.features.yawDeg);
    SetNum(env, result, "earA", r.features.earA);
    SetNum(env, result, "earB", r.features.earB);
    SetNum(env, result, "mar", r.features.mar);
    SetBool(env, result, "flagsValid", r.flags.valid);
    SetBool(env, result, "headLeft", r.flags.headLeft);
    SetBool(env, result, "headRight", r.flags.headRight);
    SetBool(env, result, "mouthOpen", r.flags.mouthOpen);
    SetBool(env, result, "eyesClosed", r.flags.eyesClosed);

    void *outData = nullptr;
    napi_value overlayBuf;
    napi_create_arraybuffer(env, r.overlayRgba.size(), &outData, &overlayBuf);
    if (outData != nullptr && !r.overlayRgba.empty()) {
        std::copy(r.overlayRgba.begin(), r.overlayRgba.end(), static_cast<uint8_t *>(outData));
    }
    napi_set_named_property(env, result, "overlay", overlayBuf);
    SetNum(env, result, "overlayWidth", r.overlayWidth);
    SetNum(env, result, "overlayHeight", r.overlayHeight);
    return result;
}

}  // namespace

void RegisterLiveNapi(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = {
        {"liveInit", nullptr, LiveInit, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"liveProcessFrame", nullptr, LiveProcessFrame, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"liveRelease", nullptr, LiveRelease, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
}
