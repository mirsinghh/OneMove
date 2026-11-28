#include "vision/ms_selftest.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <vector>

#include "hilog/log.h"
#include "rawfile/raw_file.h"
#include "vision/ms_model.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "MotionAccessVision"

namespace motionaccess {
namespace {

std::string ShapeToString(const std::vector<int64_t> &s)
{
    std::string r = "[";
    for (size_t i = 0; i < s.size(); ++i) {
        r += std::to_string(static_cast<long long>(s[i]));
        if (i + 1 < s.size()) r += ",";
    }
    return r + "]";
}

std::string Describe(const char *kind, size_t i, const TensorInfo &t)
{
    return std::string(kind) + std::to_string(i) + " name=" + t.name + " type=" + std::to_string(t.dataType) +
           " shape=" + ShapeToString(t.shape) + " bytes=" + std::to_string(t.dataSize) + "\n";
}

}  // namespace

bool ReadRawFile(NativeResourceManager *mgr, const std::string &path, std::vector<uint8_t> *out, std::string *err)
{
    RawFile *rf = OH_ResourceManager_OpenRawFile(mgr, path.c_str());
    if (rf == nullptr) {
        *err = "no se pudo abrir rawfile: " + path;
        return false;
    }
    long size = OH_ResourceManager_GetRawFileSize(rf);
    if (size <= 0) {
        OH_ResourceManager_CloseRawFile(rf);
        *err = "tamano de rawfile invalido: " + path;
        return false;
    }
    out->resize(static_cast<size_t>(size));
    int read = OH_ResourceManager_ReadRawFile(rf, out->data(), out->size());
    OH_ResourceManager_CloseRawFile(rf);
    if (read != static_cast<int>(size)) {
        *err = "lectura incompleta de rawfile: " + std::to_string(read) + "/" + std::to_string(size);
        return false;
    }
    return true;
}

std::string RunModelSelfTest(NativeResourceManager *mgr, const std::string &rawfilePath)
{
    std::string report = "model=" + rawfilePath + "\n";
    std::string err;

    std::vector<uint8_t> bytes;
    if (mgr == nullptr || !ReadRawFile(mgr, rawfilePath, &bytes, &err)) {
        err = mgr == nullptr ? "NativeResourceManager nulo" : err;
        OH_LOG_ERROR(LOG_APP, "selftest: %{public}s", err.c_str());
        return report + "ERROR lectura: " + err + "\n";
    }
    report += "rawfile bytes=" + std::to_string(bytes.size()) + "\n";

    MsModel model;
    auto t0 = std::chrono::steady_clock::now();
    if (!model.LoadFromBuffer(bytes.data(), bytes.size(), 2, &err)) {
        OH_LOG_ERROR(LOG_APP, "selftest build: %{public}s", err.c_str());
        return report + "ERROR build: " + err + "\n";
    }
    double buildMs = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
    report += "build_ms=" + std::to_string(buildMs) + "\n";

    std::vector<TensorInfo> ins = model.InputInfos();
    for (size_t i = 0; i < ins.size(); ++i) report += Describe("input", i, ins[i]);

    // Entrada sintetica: gris 0.5 (solo valida ejecucion, no calidad)
    for (size_t i = 0; i < ins.size(); ++i) {
        void *p = model.MutableInput(i);
        if (p == nullptr) return report + "ERROR: MutableInput nulo\n";
        if (ins[i].dataType == kDataTypeFloat32) {
            float *f = static_cast<float *>(p);
            std::fill(f, f + ins[i].elementNum, 0.5f);
        } else {
            std::fill(static_cast<uint8_t *>(p), static_cast<uint8_t *>(p) + ins[i].dataSize, 0);
        }
    }

    if (!model.Run(&err)) {
        OH_LOG_ERROR(LOG_APP, "selftest run: %{public}s", err.c_str());
        return report + "ERROR run: " + err + "\n";
    }

    const int loops = 20;
    double total = 0, mn = 1e18, mx = 0;
    for (int i = 0; i < loops; ++i) {
        auto a = std::chrono::steady_clock::now();
        if (!model.Run(&err)) return report + "ERROR run: " + err + "\n";
        double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - a).count();
        total += ms;
        mn = std::min(mn, ms);
        mx = std::max(mx, ms);
    }
    report += "run_ms avg=" + std::to_string(total / loops) + " min=" + std::to_string(mn) +
              " max=" + std::to_string(mx) + " loops=" + std::to_string(loops) + " threads=2 cpu fp16=off\n";

    std::vector<TensorInfo> outs = model.OutputInfos();
    for (size_t i = 0; i < outs.size(); ++i) {
        report += Describe("output", i, outs[i]);
        const void *p = model.Output(i);
        if (p != nullptr && outs[i].dataType == kDataTypeFloat32 && outs[i].elementNum > 0) {
            const float *f = static_cast<const float *>(p);
            float lo = f[0], hi = f[0];
            double sum = 0;
            for (int64_t k = 0; k < outs[i].elementNum; ++k) {
                lo = std::min(lo, f[k]);
                hi = std::max(hi, f[k]);
                sum += f[k];
            }
            report += "  stats min=" + std::to_string(lo) + " max=" + std::to_string(hi) +
                      " mean=" + std::to_string(sum / outs[i].elementNum) + "\n";
        }
    }
    report += "OK\n";
    OH_LOG_INFO(LOG_APP, "selftest %{public}s OK", rawfilePath.c_str());
    return report;
}

}  // namespace motionaccess
