#include "vision/static_image_test.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>

#include "hilog/log.h"
#include "vision/ms_model.h"
#include "vision/ms_selftest.h"
#include "vision/preprocess.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "MotionAccessVision"

namespace motionaccess {
namespace {

constexpr int kDetSize = 128;
constexpr int kLmkSize = 256;
constexpr int kLmkCount = 478;

float Sigmoid(float v)
{
    return 1.0f / (1.0f + std::exp(-v));
}

std::string Fmt(const char *fmt, double a = 0, double b = 0, double c = 0, double d = 0)
{
    char buf[256];
    std::snprintf(buf, sizeof(buf), fmt, a, b, c, d);
    return buf;
}

bool LoadModel(NativeResourceManager *mgr, const std::string &path, MsModel *model, std::string *err)
{
    std::vector<uint8_t> bytes;
    if (!ReadRawFile(mgr, path, &bytes, err)) return false;
    return model->LoadFromBuffer(bytes.data(), bytes.size(), 2, err);
}

double TimeRun(MsModel *model, int loops, std::string *err)
{
    double total = 0;
    for (int i = 0; i < loops; ++i) {
        auto a = std::chrono::steady_clock::now();
        if (!model->Run(err)) return -1;
        total += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - a).count();
    }
    return total / loops;
}

void DrawDot(std::vector<uint8_t> *rgba, int size, int cx, int cy, uint8_t r, uint8_t g, uint8_t b)
{
    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            int x = cx + dx, y = cy + dy;
            if (x < 0 || y < 0 || x >= size || y >= size) continue;
            uint8_t *p = rgba->data() + (static_cast<size_t>(y) * size + x) * 4;
            p[0] = r; p[1] = g; p[2] = b; p[3] = 255;
        }
    }
}

}  // namespace

StaticImageResult RunStaticImageTest(NativeResourceManager *mgr, const uint8_t *rgba, int width, int height,
                                     int strideBytes)
{
    StaticImageResult res;
    std::string &rep = res.report;
    std::string err;

    if (mgr == nullptr || rgba == nullptr || width <= 0 || height <= 0 || strideBytes < width * 4) {
        rep = "ERROR: argumentos invalidos (mgr/rgba/dimensiones/stride)\n";
        return res;
    }
    rep += "imagen " + std::to_string(width) + "x" + std::to_string(height) + " stride=" + std::to_string(strideBytes) +
           "\n";

    // ---------------- Detector ----------------
    MsModel det;
    if (!LoadModel(mgr, "models/face_detector.ms", &det, &err)) {
        rep += "ERROR detector: " + err + "\n";
        return res;
    }
    const int side = std::max(width, height);
    SrcRect letterbox{(width - side) / 2.0f, (height - side) / 2.0f, static_cast<float>(side),
                      static_cast<float>(side)};
    float *detIn = static_cast<float *>(det.MutableInput(0));
    if (detIn == nullptr) {
        rep += "ERROR detector: entrada nula\n";
        return res;
    }
    RgbaRectToTensor(rgba, width, height, strideBytes, letterbox, kDetSize, kDetSize, 127.5f, 1.0f / 127.5f, detIn);
    if (!det.Run(&err)) {
        rep += "ERROR detector run: " + err + "\n";
        return res;
    }
    double detMs = TimeRun(&det, 10, &err);
    // Identificar salidas por numero de elementos, no por orden.
    std::vector<TensorInfo> detOuts = det.OutputInfos();
    int clsIdx = -1;
    for (size_t i = 0; i < detOuts.size(); ++i) {
        if (detOuts[i].elementNum == 896) clsIdx = static_cast<int>(i);
    }
    if (clsIdx < 0) {
        rep += "ERROR detector: no hay salida de 896 elementos\n";
        return res;
    }
    const float *cls = static_cast<const float *>(det.Output(clsIdx));
    int best = 0, above = 0;
    for (int i = 0; i < 896; ++i) {
        if (cls[i] > cls[best]) best = i;
        if (Sigmoid(cls[i]) > 0.5f) ++above;
    }
    rep += "DETECTOR (letterbox " + std::to_string(side) + "px -> 128): run_ms=" + Fmt("%.2f", detMs) + "\n";
    rep += "  mejor anclaje=" + std::to_string(best) + " logit=" + Fmt("%.3f", cls[best]) +
           " sigmoid=" + Fmt("%.4f", Sigmoid(cls[best])) + " anclajes>0.5=" + std::to_string(above) + "\n";

    // ---------------- Landmarks ----------------
    MsModel lmk;
    if (!LoadModel(mgr, "models/face_landmarks_detector.ms", &lmk, &err)) {
        rep += "ERROR landmarks: " + err + "\n";
        return res;
    }
    const int cs = std::min(width, height);
    SrcRect crop{(width - cs) / 2.0f, (height - cs) / 2.0f, static_cast<float>(cs), static_cast<float>(cs)};
    float *lmkIn = static_cast<float *>(lmk.MutableInput(0));
    if (lmkIn == nullptr) {
        rep += "ERROR landmarks: entrada nula\n";
        return res;
    }
    RgbaRectToTensor(rgba, width, height, strideBytes, crop, kLmkSize, kLmkSize, 0.0f, 1.0f / 255.0f, lmkIn);
    if (!lmk.Run(&err)) {
        rep += "ERROR landmarks run: " + err + "\n";
        return res;
    }
    double lmkMs = TimeRun(&lmk, 10, &err);

    std::vector<TensorInfo> lo = lmk.OutputInfos();
    int ptsIdx = -1;
    std::vector<int> scalarIdx;
    for (size_t i = 0; i < lo.size(); ++i) {
        if (lo[i].elementNum == kLmkCount * 3) ptsIdx = static_cast<int>(i);
        else if (lo[i].elementNum == 1) scalarIdx.push_back(static_cast<int>(i));
    }
    if (ptsIdx < 0) {
        rep += "ERROR landmarks: no hay salida de 1434 elementos\n";
        return res;
    }
    const float *pts = static_cast<const float *>(lmk.Output(ptsIdx));
    rep += "LANDMARKS (recorte central " + std::to_string(cs) + "px -> 256): run_ms=" + Fmt("%.2f", lmkMs) + "\n";
    for (int si : scalarIdx) {
        float v = *static_cast<const float *>(lmk.Output(si));
        rep += "  " + lo[si].name + " raw=" + Fmt("%.4f", v) + " sigmoid=" + Fmt("%.4f", Sigmoid(v)) + "\n";
    }

    float minX = pts[0], maxX = pts[0], minY = pts[1], maxY = pts[1];
    double sumX = 0, sumY = 0, sumZ = 0;
    int inside = 0;
    for (int i = 0; i < kLmkCount; ++i) {
        float x = pts[i * 3], y = pts[i * 3 + 1], z = pts[i * 3 + 2];
        minX = std::min(minX, x); maxX = std::max(maxX, x);
        minY = std::min(minY, y); maxY = std::max(maxY, y);
        sumX += x; sumY += y; sumZ += z;
        if (x >= 0 && x < kLmkSize && y >= 0 && y < kLmkSize) ++inside;
    }
    rep += "  puntos=" + std::to_string(kLmkCount) + " dentro_del_recorte=" + std::to_string(inside) + "\n";
    rep += "  x[" + Fmt("%.1f", minX) + "," + Fmt("%.1f", maxX) + "] y[" + Fmt("%.1f", minY) + "," +
           Fmt("%.1f", maxY) + "] centro=(" + Fmt("%.1f", sumX / kLmkCount) + "," + Fmt("%.1f", sumY / kLmkCount) +
           ") z_medio=" + Fmt("%.1f", sumZ / kLmkCount) + "\n";

    // Superposicion: recorte 256x256 + puntos. Solo para inspeccion visual.
    res.overlaySize = kLmkSize;
    res.overlayRgba.assign(static_cast<size_t>(kLmkSize) * kLmkSize * 4, 255);
    for (int i = 0; i < kLmkSize * kLmkSize; ++i) {
        for (int c = 0; c < 3; ++c) {
            float v = lmkIn[i * 3 + c] * 255.0f;
            res.overlayRgba[static_cast<size_t>(i) * 4 + c] = static_cast<uint8_t>(std::min(255.0f, std::max(0.0f, v)));
        }
    }
    for (int i = 0; i < kLmkCount; ++i) {
        DrawDot(&res.overlayRgba, kLmkSize, static_cast<int>(std::lround(pts[i * 3])),
                static_cast<int>(std::lround(pts[i * 3 + 1])), 255, 0, 0);
    }
    rep += "OK\n";
    OH_LOG_INFO(LOG_APP, "static image test OK");
    return res;
}

}  // namespace motionaccess
