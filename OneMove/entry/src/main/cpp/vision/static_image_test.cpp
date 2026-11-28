#include "vision/static_image_test.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>

#include "hilog/log.h"
#include "vision/face_pipeline.h"
#include "vision/ms_model.h"
#include "vision/ms_selftest.h"
#include "vision/preprocess.h"
#include "gestures/face_features.h"
#include "gestures/landmark_indices.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "MotionAccessVision"

namespace motionaccess {
namespace {

// Depuracion: vuelca los 478 landmarks (px de la imagen) al hilog para compararlos en el PC con una
// referencia. Son datos biometricos derivados: DESACTIVAR antes de integrar con el grupo 2.
constexpr bool kDumpLandmarksToHilog = false;

constexpr float kMinFaceScore = 0.5f;          // min_detection_confidence por defecto
constexpr float kNmsIouThreshold = 0.3f;       // min_suppression_threshold por defecto de la API de tareas (no verificado en las fuentes leidas)
constexpr float kRoiScale = 1.5f;              // RectTransformationCalculator scale_x = scale_y = 1.5
constexpr int kOverlayMaxSide = 512;

float Sigmoid(float v)
{
    return 1.0f / (1.0f + std::exp(-v));
}

std::string F(const char *fmt, double a, double b = 0, double c = 0, double d = 0)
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

struct Canvas {
    std::vector<uint8_t> *rgba;
    int w, h;
    float k;  // factor imagen original -> overlay

    void Dot(float px, float py, int radius, uint8_t r, uint8_t g, uint8_t b) const
    {
        const int cx = static_cast<int>(std::lround(px * k)), cy = static_cast<int>(std::lround(py * k));
        for (int dy = -radius; dy <= radius; ++dy) {
            for (int dx = -radius; dx <= radius; ++dx) {
                const int x = cx + dx, y = cy + dy;
                if (x < 0 || y < 0 || x >= w || y >= h) continue;
                uint8_t *p = rgba->data() + (static_cast<size_t>(y) * w + x) * 4;
                p[0] = r; p[1] = g; p[2] = b; p[3] = 255;
            }
        }
    }

    void Line(float x0, float y0, float x1, float y1, uint8_t r, uint8_t g, uint8_t b) const
    {
        const float len = std::max(std::fabs(x1 - x0), std::fabs(y1 - y0)) * k;
        const int steps = std::max(1, static_cast<int>(len));
        for (int i = 0; i <= steps; ++i) {
            const float t = static_cast<float>(i) / static_cast<float>(steps);
            Dot(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, 0, r, g, b);
        }
    }
};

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
    rep += "imagen " + std::to_string(width) + "x" + std::to_string(height) + "\n";

    // ---------------- 1. Detector ----------------
    MsModel det;
    if (!LoadModel(mgr, "models/face_detector.ms", &det, &err)) {
        rep += "ERROR detector: " + err + "\n";
        return res;
    }
    const int side = std::max(width, height);
    const SrcRect letterbox{(width - side) / 2.0f, (height - side) / 2.0f, static_cast<float>(side),
                            static_cast<float>(side)};
    float *detIn = static_cast<float *>(det.MutableInput(0));
    if (detIn == nullptr) {
        rep += "ERROR detector: entrada nula\n";
        return res;
    }
    RgbaRectToTensor(rgba, width, height, strideBytes, letterbox, kDetectorInput, kDetectorInput, 127.5f,
                     1.0f / 127.5f, detIn);
    if (!det.Run(&err)) {
        rep += "ERROR detector run: " + err + "\n";
        return res;
    }
    const double detMs = TimeRun(&det, 5, &err);

    // Salidas identificadas por numero de elementos, no por orden.
    std::vector<TensorInfo> detOuts = det.OutputInfos();
    int regIdx = -1, clsIdx = -1;
    for (size_t i = 0; i < detOuts.size(); ++i) {
        if (detOuts[i].elementNum == kDetectorAnchors * 16) regIdx = static_cast<int>(i);
        if (detOuts[i].elementNum == kDetectorAnchors) clsIdx = static_cast<int>(i);
    }
    if (regIdx < 0 || clsIdx < 0) {
        rep += "ERROR detector: no se encuentran regressors (14336) y classificators (896)\n";
        return res;
    }
    const std::vector<Anchor> anchors = GenerateFaceAnchors();
    FaceDetection face;
    if (!DecodeBestFace(static_cast<const float *>(det.Output(regIdx)),
                        static_cast<const float *>(det.Output(clsIdx)), anchors, kMinFaceScore, kNmsIouThreshold,
                        &face)) {
        rep += "DETECTOR: ningun rostro con score >= 0.5 (anclajes=" + std::to_string(anchors.size()) + ")\n";
        return res;
    }
    rep += "DETECTOR run_ms=" + F("%.2f", detMs) + " score=" + F("%.3f", face.score) + " anclajes=" +
           std::to_string(anchors.size()) + "\n";

    // ---------------- 2. ROI rotado y recorte alineado ----------------
    const RotatedRect roi = FaceRoiFromDetection(face, letterbox, kRoiScale);
    constexpr float kRadToDeg = 57.29577951308232f;
    rep += "ROI centro=(" + F("%.1f,%.1f", roi.cx, roi.cy) + ") " + F("%.0f", roi.w) + "x" + F("%.0f", roi.h) +
           "px rot=" + F("%.1f", roi.rotation * kRadToDeg) + "deg\n";

    MsModel lmk;
    if (!LoadModel(mgr, "models/face_landmarks_detector.ms", &lmk, &err)) {
        rep += "ERROR landmarks: " + err + "\n";
        return res;
    }
    float *lmkIn = static_cast<float *>(lmk.MutableInput(0));
    if (lmkIn == nullptr) {
        rep += "ERROR landmarks: entrada nula\n";
        return res;
    }
    RgbaRotatedRectToTensor(rgba, width, height, strideBytes, roi, kLandmarkInput, kLandmarkInput, 0.0f,
                            1.0f / 255.0f, lmkIn);
    if (!lmk.Run(&err)) {
        rep += "ERROR landmarks run: " + err + "\n";
        return res;
    }
    const double lmkMs = TimeRun(&lmk, 5, &err);

    // ---------------- 3. Landmarks ----------------
    std::vector<TensorInfo> lo = lmk.OutputInfos();
    int ptsIdx = -1;
    std::vector<int> scalarIdx;
    for (size_t i = 0; i < lo.size(); ++i) {
        if (lo[i].elementNum == kLandmarkCount * 3) ptsIdx = static_cast<int>(i);
        else if (lo[i].elementNum == 1) scalarIdx.push_back(static_cast<int>(i));
    }
    if (ptsIdx < 0 || scalarIdx.size() < 2) {
        rep += "ERROR landmarks: salidas inesperadas\n";
        return res;
    }
    // Como en face_landmarks_detector_graph.cc: tensor 1 = presencia (con sigmoide); el tercero se informa aparte.
    const float presenceRaw = *static_cast<const float *>(lmk.Output(scalarIdx[0]));
    const float otherRaw = *static_cast<const float *>(lmk.Output(scalarIdx[1]));
    const float presence = Sigmoid(presenceRaw);
    rep += "LANDMARKS run_ms=" + F("%.2f", lmkMs) + " presencia(" + lo[scalarIdx[0]].name + ")=" +
           F("%.3f", presence) + " (raw " + F("%.2f", presenceRaw) + ") " + lo[scalarIdx[1]].name + "=" +
           F("%.4f", otherRaw) + "\n";
    if (presence < kMinFaceScore) {
        rep += "Presencia de rostro por debajo de 0.5: se descartan los landmarks\n";
    }

    std::vector<float> img(kLandmarkCount * 3);
    ProjectLandmarksToImage(static_cast<const float *>(lmk.Output(ptsIdx)), roi, img.data());
    float minX = img[0], maxX = img[0], minY = img[1], maxY = img[1];
    int inside = 0;
    for (int i = 0; i < kLandmarkCount; ++i) {
        const float x = img[i * 3], y = img[i * 3 + 1];
        minX = std::min(minX, x); maxX = std::max(maxX, x);
        minY = std::min(minY, y); maxY = std::max(maxY, y);
        if (x >= 0 && y >= 0 && x < width && y < height) ++inside;
    }
    rep += "puntos=" + std::to_string(kLandmarkCount) + " dentro_de_la_imagen=" + std::to_string(inside) + "\n";
    // Coherencia de la alineacion: los puntos 33 y 263 (esquinas externas de los ojos, segun
    // face_landmarks_detector_graph.cc) deben quedar horizontales en el recorte alineado, o sea, con el
    // angulo en la imagen original igual a la rotacion del ROI.
    {
        const float *raw = static_cast<const float *>(lmk.Output(ptsIdx));
        const float dyCrop = raw[263 * 3 + 1] - raw[33 * 3 + 1];
        const float dxCrop = raw[263 * 3] - raw[33 * 3];
        const float angImg = std::atan2(img[263 * 3 + 1] - img[33 * 3 + 1], img[263 * 3] - img[33 * 3]);
        rep += "ojos 33->263: angulo imagen=" + F("%.1f", angImg * kRadToDeg) + "deg (ROI " +
               F("%.1f", roi.rotation * kRadToDeg) + "deg) dy_recorte=" + F("%.1f", dyCrop) + "px de " +
               F("%.0f", dxCrop) + "px\n";
    }
    rep += "bbox landmarks x[" + F("%.0f,%.0f", minX, maxX) + "] y[" + F("%.0f,%.0f", minY, maxY) + "]\n";

    // Hito 3: rasgos y gestos instantaneos (sin filtros ni calibracion: umbrales PROVISIONALES).
    // imageMirrored=false: la imagen elegida del album no esta en espejo; en vivo lo fijara el grupo 2.
    FaceFeatures feat;
    ComputeFaceFeatures(img.data(), &feat);
    const GestureFlags flags = ClassifyInstant(feat, GestureThresholds(), false);
    if (feat.valid) {
        rep += "RASGOS roll=" + F("%.1f", feat.rollDeg) + " yaw=" + F("%.1f", feat.yawDeg) + "deg (ratio " +
               F("%.2f", feat.yawRatio) + ") EAR33=" + F("%.2f", feat.earA) + " EAR263=" + F("%.2f", feat.earB) +
               " MAR=" + F("%.2f", feat.mar) + "\n";
        rep += std::string("GESTOS izq=") + (flags.headLeft ? "SI" : "no") + " der=" + (flags.headRight ? "SI" : "no") +
               " boca=" + (flags.mouthOpen ? "SI" : "no") + " ojos=" + (flags.eyesClosed ? "SI" : "no") + "\n";
    } else {
        rep += "RASGOS no validos (geometria degenerada)\n";
    }
    // Comprobacion de la hipotesis arriba/abajo: en el recorte alineado, el punto "superior" de cada par
    // debe tener menor y que el "inferior".
    {
        const float *raw = static_cast<const float *>(lmk.Output(ptsIdx));
        auto y = [&](int idx) { return raw[idx * 3 + 1]; };
        const struct { const char *name; int up, lo; } pairs[] = {
            {"A1", lm::kEyeAUpper1, lm::kEyeALower1}, {"A2", lm::kEyeAUpper2, lm::kEyeALower2},
            {"B1", lm::kEyeBUpper1, lm::kEyeBLower1}, {"B2", lm::kEyeBUpper2, lm::kEyeBLower2},
            {"labios", lm::kInnerLipUpper, lm::kInnerLipLower}};
        std::string bad;
        for (const auto &p : pairs) {
            if (!(y(p.up) < y(p.lo))) bad += std::string(" ") + p.name;
        }
        rep += bad.empty() ? "orden arriba/abajo de parpados y labios: OK\n"
                           : "orden arriba/abajo INVERTIDO en:" + bad + "\n";
    }

    if (kDumpLandmarksToHilog) {
        for (int base = 0; base < kLandmarkCount; base += 20) {
            std::string line = "LMKDUMP " + std::to_string(base) + ":";
            for (int i = base; i < std::min(base + 20, kLandmarkCount); ++i) {
                line += " " + F("%.1f", img[i * 3]) + "," + F("%.1f", img[i * 3 + 1]);
            }
            OH_LOG_INFO(LOG_APP, "%{public}s", line.c_str());
        }
        OH_LOG_INFO(LOG_APP, "LMKDUMP image=%{public}dx%{public}d", width, height);
    }

    // ---------------- 4. Superposicion (solo para inspeccion visual) ----------------
    const float k = static_cast<float>(kOverlayMaxSide) / static_cast<float>(side);
    res.overlayWidth = std::max(1, static_cast<int>(std::lround(width * k)));
    res.overlayHeight = std::max(1, static_cast<int>(std::lround(height * k)));
    std::vector<float> small(static_cast<size_t>(res.overlayWidth) * res.overlayHeight * 3);
    RgbaRectToTensor(rgba, width, height, strideBytes,
                     SrcRect{0, 0, static_cast<float>(width), static_cast<float>(height)}, res.overlayWidth,
                     res.overlayHeight, 0.0f, 1.0f, small.data());
    res.overlayRgba.assign(static_cast<size_t>(res.overlayWidth) * res.overlayHeight * 4, 255);
    for (size_t i = 0; i < static_cast<size_t>(res.overlayWidth) * res.overlayHeight; ++i) {
        for (int c = 0; c < 3; ++c) {
            res.overlayRgba[i * 4 + c] = static_cast<uint8_t>(std::min(255.0f, std::max(0.0f, small[i * 3 + c])));
        }
    }
    Canvas cv{&res.overlayRgba, res.overlayWidth, res.overlayHeight, k};
    // ROI rotado (azul)
    float cx[4], cy[4];
    const float corners[4][2] = {{0, 0}, {1, 0}, {1, 1}, {0, 1}};
    for (int i = 0; i < 4; ++i) RotatedRectNormToImage(roi, corners[i][0], corners[i][1], &cx[i], &cy[i]);
    for (int i = 0; i < 4; ++i) cv.Line(cx[i], cy[i], cx[(i + 1) % 4], cy[(i + 1) % 4], 40, 120, 255);
    // Caja del detector (amarillo)
    const float bx0 = letterbox.x + face.xmin * letterbox.w, bx1 = letterbox.x + face.xmax * letterbox.w;
    const float by0 = letterbox.y + face.ymin * letterbox.h, by1 = letterbox.y + face.ymax * letterbox.h;
    cv.Line(bx0, by0, bx1, by0, 255, 220, 0);
    cv.Line(bx1, by0, bx1, by1, 255, 220, 0);
    cv.Line(bx1, by1, bx0, by1, 255, 220, 0);
    cv.Line(bx0, by1, bx0, by0, 255, 220, 0);
    // Puntos clave del detector (verde) y landmarks (rojo)
    for (int i = 0; i < 6; ++i) {
        cv.Dot(letterbox.x + face.kp[i][0] * letterbox.w, letterbox.y + face.kp[i][1] * letterbox.h, 3, 0, 255, 0);
    }
    for (int i = 0; i < kLandmarkCount; ++i) cv.Dot(img[i * 3], img[i * 3 + 1], 0, 255, 0, 0);

    // Panel derecho: el recorte alineado (entrada exacta del modelo) ampliado a 512x512 con los puntos
    // en coordenadas del modelo. Se compone a la derecha de la imagen completa.
    constexpr int kCrop = 512;
    std::vector<float> big(static_cast<size_t>(kCrop) * kCrop * 3);
    RgbaRotatedRectToTensor(rgba, width, height, strideBytes, roi, kCrop, kCrop, 0.0f, 1.0f, big.data());
    std::vector<uint8_t> panelB(static_cast<size_t>(kCrop) * kCrop * 4, 255);
    for (size_t i = 0; i < static_cast<size_t>(kCrop) * kCrop; ++i) {
        for (int c = 0; c < 3; ++c) {
            panelB[i * 4 + c] = static_cast<uint8_t>(std::min(255.0f, std::max(0.0f, big[i * 3 + c])));
        }
    }
    Canvas cb{&panelB, kCrop, kCrop, 1.0f};
    const float *rawLm = static_cast<const float *>(lmk.Output(ptsIdx));
    const float toCrop = static_cast<float>(kCrop) / static_cast<float>(kLandmarkInput);
    for (int i = 0; i < kLandmarkCount; ++i) cb.Dot(rawLm[i * 3] * toCrop, rawLm[i * 3 + 1] * toCrop, 1, 255, 0, 0);
    // Puntos que usan los rasgos del hito 3, en cian y mas grandes, para comprobar a ojo que son los correctos.
    const int used[] = {lm::kEyeAOuter, lm::kEyeAInner, lm::kEyeAUpper1, lm::kEyeALower1, lm::kEyeAUpper2,
                        lm::kEyeALower2, lm::kEyeBOuter, lm::kEyeBInner, lm::kEyeBUpper1, lm::kEyeBLower1,
                        lm::kEyeBUpper2, lm::kEyeBLower2, lm::kInnerLipUpper, lm::kInnerLipLower,
                        lm::kMouthCornerA, lm::kMouthCornerB, lm::kNoseTip, lm::kFaceEdgeA, lm::kFaceEdgeB};
    for (int idx : used) cb.Dot(rawLm[idx * 3] * toCrop, rawLm[idx * 3 + 1] * toCrop, 3, 0, 255, 255);

    const int compW = res.overlayWidth + kCrop;
    const int compH = std::max(res.overlayHeight, kCrop);
    std::vector<uint8_t> comp(static_cast<size_t>(compW) * compH * 4, 0);
    for (int y = 0; y < compH; ++y) {
        for (int x = 0; x < compW; ++x) comp[(static_cast<size_t>(y) * compW + x) * 4 + 3] = 255;
    }
    for (int y = 0; y < res.overlayHeight; ++y) {
        std::copy(res.overlayRgba.begin() + static_cast<size_t>(y) * res.overlayWidth * 4,
                  res.overlayRgba.begin() + static_cast<size_t>(y + 1) * res.overlayWidth * 4,
                  comp.begin() + static_cast<size_t>(y) * compW * 4);
    }
    for (int y = 0; y < kCrop; ++y) {
        std::copy(panelB.begin() + static_cast<size_t>(y) * kCrop * 4,
                  panelB.begin() + static_cast<size_t>(y + 1) * kCrop * 4,
                  comp.begin() + (static_cast<size_t>(y) * compW + res.overlayWidth) * 4);
    }
    res.overlayRgba = std::move(comp);
    res.overlayWidth = compW;
    res.overlayHeight = compH;

    rep += "OK\n";
    OH_LOG_INFO(LOG_APP, "static image pipeline OK");
    return res;
}

}  // namespace motionaccess
