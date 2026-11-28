#include "vision/live_engine.h"

#include <algorithm>
#include <chrono>
#include <cmath>

#include "gestures/landmark_indices.h"
#include "vision/ms_selftest.h"
#include "vision/preprocess.h"

namespace motionaccess {
namespace {

constexpr int kWorkMaxSide = 640;          // lado mayor del fotograma de trabajo (y de la superposicion)
// Umbrales con histeresis. El detector solo propone una region; quien confirma que hay cara es el modelo de landmarks
// (presencia), asi que el detector puede ser permisivo (rostros algo girados). Una vez que se sigue la cara, basta una
// presencia menor para mantenerla: al girar la cabeza el modelo baja de 0,5 aunque los landmarks aun sean utiles, y
// con 0,5 el seguimiento se perdia y el detector no reenganchaba un rostro de perfil.
constexpr float kDetectScore = 0.35f;      // puntuacion minima del detector para proponer una region
constexpr float kMinFaceScore = 0.5f;      // presencia minima para ACEPTAR una cara nueva
constexpr float kTrackKeepScore = 0.35f;   // presencia minima para MANTENER una cara ya seguida
constexpr float kNmsIouThreshold = 0.3f;   // igual que la prueba estatica (no verificado en las fuentes leidas)
constexpr float kRoiScale = 1.5f;
constexpr int kModelThreads = 2;  // medido en el telefono: 4 hilos va PEOR (compiten con la camara y la vista previa)
constexpr bool kModelFp16 = false;  // FP16 en CPU no dio mejora clara en el telefono (landmarks ~25-30 ms igual)

using Clock = std::chrono::steady_clock;

double MsSince(Clock::time_point a)
{
    return std::chrono::duration<double, std::milli>(Clock::now() - a).count();
}

float Sigmoid(float v)
{
    return 1.0f / (1.0f + std::exp(-v));
}

inline uint8_t Clamp8(int v)
{
    return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v));
}

bool CheckPlane(const Plane &p, size_t maxIndex, const char *name, std::string *err)
{
    if (p.data == nullptr || p.rowStride <= 0 || p.pixelStride <= 0 || maxIndex >= p.size) {
        *err = std::string("plano ") + name + " invalido: size=" + std::to_string(p.size) + " rowStride=" +
               std::to_string(p.rowStride) + " pixelStride=" + std::to_string(p.pixelStride) +
               " indice maximo necesario=" + std::to_string(maxIndex);
        return false;
    }
    return true;
}

// Convierte el fotograma de origen a RGBA vertical (rotacion en sentido horario + espejo opcional),
// reducido por vecino mas cercano a lado mayor <= kWorkMaxSide.
bool ConvertToUpright(const LiveFrame &f, std::vector<uint8_t> *out, int *outW, int *outH, std::string *err)
{
    const int W = f.width, H = f.height;
    if (W <= 0 || H <= 0) {
        *err = "dimensiones invalidas";
        return false;
    }
    if (f.rotation != 0 && f.rotation != 90 && f.rotation != 180 && f.rotation != 270) {
        *err = "rotacion invalida (0, 90, 180 o 270)";
        return false;
    }
    const bool swap = (f.rotation == 90 || f.rotation == 270);
    const int uw = swap ? H : W, uh = swap ? W : H;
    const float scale = std::min(1.0f, static_cast<float>(kWorkMaxSide) / static_cast<float>(std::max(uw, uh)));
    const int ow = std::max(1, static_cast<int>(std::lround(uw * scale)));
    const int oh = std::max(1, static_cast<int>(std::lround(uh * scale)));

    const bool yuv = (f.format == FrameFormat::kYuv420);
    if (yuv) {
        if (!CheckPlane(f.y, static_cast<size_t>(H - 1) * f.y.rowStride + static_cast<size_t>(W - 1), "Y", err) ||
            !CheckPlane(f.u, static_cast<size_t>((H - 1) >> 1) * f.u.rowStride +
                                 static_cast<size_t>((W - 1) >> 1) * f.u.pixelStride, "U", err) ||
            !CheckPlane(f.v, static_cast<size_t>((H - 1) >> 1) * f.v.rowStride +
                                 static_cast<size_t>((W - 1) >> 1) * f.v.pixelStride, "V", err)) {
            return false;
        }
    } else if (!CheckPlane(f.y, static_cast<size_t>(H - 1) * f.y.rowStride + static_cast<size_t>(W) * 4 - 1, "RGBA",
                           err)) {
        return false;
    }

    out->resize(static_cast<size_t>(ow) * oh * 4);
    const Plane &pu = f.swapUV ? f.v : f.u;
    const Plane &pv = f.swapUV ? f.u : f.v;
    for (int dy = 0; dy < oh; ++dy) {
        const int uy = std::min(uh - 1, static_cast<int>((static_cast<int64_t>(dy) * uh) / oh));
        uint8_t *dst = out->data() + static_cast<size_t>(dy) * ow * 4;
        for (int dx = 0; dx < ow; ++dx) {
            int ux = std::min(uw - 1, static_cast<int>((static_cast<int64_t>(dx) * uw) / ow));
            if (f.mirror) ux = uw - 1 - ux;
            int sx, sy;
            switch (f.rotation) {
                case 90: sx = uy; sy = H - 1 - ux; break;
                case 180: sx = W - 1 - ux; sy = H - 1 - uy; break;
                case 270: sx = W - 1 - uy; sy = ux; break;
                default: sx = ux; sy = uy; break;
            }
            if (yuv) {
                const int Y = f.y.data[static_cast<size_t>(sy) * f.y.rowStride + sx];
                const int U = pu.data[static_cast<size_t>(sy >> 1) * pu.rowStride +
                                      static_cast<size_t>(sx >> 1) * pu.pixelStride] - 128;
                const int V = pv.data[static_cast<size_t>(sy >> 1) * pv.rowStride +
                                      static_cast<size_t>(sx >> 1) * pv.pixelStride] - 128;
                // BT.601 rango completo, aritmetica entera (x256).
                dst[0] = Clamp8(Y + ((359 * V) >> 8));
                dst[1] = Clamp8(Y - ((88 * U + 183 * V) >> 8));
                dst[2] = Clamp8(Y + ((454 * U) >> 8));
                dst[3] = 255;
            } else {
                const uint8_t *s = f.y.data + static_cast<size_t>(sy) * f.y.rowStride + static_cast<size_t>(sx) * 4;
                dst[0] = s[0]; dst[1] = s[1]; dst[2] = s[2]; dst[3] = 255;
            }
            dst += 4;
        }
    }
    *outW = ow;
    *outH = oh;
    return true;
}

void Dot(std::vector<uint8_t> *rgba, int w, int h, float px, float py, int radius, uint8_t r, uint8_t g, uint8_t b)
{
    const int cx = static_cast<int>(std::lround(px)), cy = static_cast<int>(std::lround(py));
    for (int dy = -radius; dy <= radius; ++dy) {
        for (int dx = -radius; dx <= radius; ++dx) {
            const int x = cx + dx, y = cy + dy;
            if (x < 0 || y < 0 || x >= w || y >= h) continue;
            uint8_t *p = rgba->data() + (static_cast<size_t>(y) * w + x) * 4;
            p[0] = r; p[1] = g; p[2] = b; p[3] = 255;
        }
    }
}

void Line(std::vector<uint8_t> *rgba, int w, int h, float x0, float y0, float x1, float y1, uint8_t r, uint8_t g,
          uint8_t b)
{
    const int steps = std::max(1, static_cast<int>(std::max(std::fabs(x1 - x0), std::fabs(y1 - y0))));
    for (int i = 0; i <= steps; ++i) {
        const float t = static_cast<float>(i) / static_cast<float>(steps);
        Dot(rgba, w, h, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, 0, r, g, b);
    }
}

}  // namespace

bool LiveEngine::Init(NativeResourceManager *mgr, std::string *error)
{
    if (mgr == nullptr) {
        *error = "resourceManager nulo";
        return false;
    }
    std::vector<uint8_t> bytes;
    if (!ReadRawFile(mgr, "models/face_detector.ms", &bytes, error)) return false;
    if (!detector_.LoadFromBuffer(bytes.data(), bytes.size(), kModelThreads, error, kModelFp16)) return false;
    bytes.clear();
    if (!ReadRawFile(mgr, "models/face_landmarks_detector.ms", &bytes, error)) return false;
    if (!landmarks_.LoadFromBuffer(bytes.data(), bytes.size(), kModelThreads, error, kModelFp16)) return false;
    anchors_ = GenerateFaceAnchors();
    return true;
}

bool LiveEngine::InitFromBuffers(const std::vector<uint8_t> &detector, const std::vector<uint8_t> &landmarks,
                                 std::string *error)
{
    if (detector.empty() || landmarks.empty()) {
        *error = "modelo vacio";
        return false;
    }
    if (!detector_.LoadFromBuffer(detector.data(), detector.size(), kModelThreads, error, kModelFp16)) return false;
    if (!landmarks_.LoadFromBuffer(landmarks.data(), landmarks.size(), kModelThreads, error, kModelFp16)) return false;
    anchors_ = GenerateFaceAnchors();
    return true;
}

namespace {

// Region de seguimiento del fotograma siguiente a partir de los landmarks de este (en pixeles de la imagen
// vertical): rotacion de la linea de los ojos (33 -> 263, igual que el ROI del detector), recuadro de todos los
// puntos en ese sistema girado y lado = lado largo x kTrackScale (cuadrado, como MediaPipe). false si la region
// no es plausible (entonces se vuelve al detector).
bool NextTrackRoi(const float *img, int W, int H, RotatedRect *out)
{
    constexpr float kTrackScale = 1.5f;
    const float ax = img[lm::kEyeAOuter * 3], ay = img[lm::kEyeAOuter * 3 + 1];
    const float bx = img[lm::kEyeBOuter * 3], by = img[lm::kEyeBOuter * 3 + 1];
    const float rot = std::atan2(by - ay, bx - ax);
    const float c = std::cos(rot), s = std::sin(rot);
    float umin = 1e30f, umax = -1e30f, vmin = 1e30f, vmax = -1e30f;
    for (int i = 0; i < kLandmarkCount; ++i) {
        const float dx = img[i * 3] - ax, dy = img[i * 3 + 1] - ay;
        const float u = dx * c + dy * s;
        const float v = -dx * s + dy * c;
        umin = std::min(umin, u);
        umax = std::max(umax, u);
        vmin = std::min(vmin, v);
        vmax = std::max(vmax, v);
    }
    const float side = std::max(umax - umin, vmax - vmin) * kTrackScale;
    const float uc = (umin + umax) / 2.0f, vc = (vmin + vmax) / 2.0f;
    out->cx = ax + uc * c - vc * s;
    out->cy = ay + uc * s + vc * c;
    out->w = side;
    out->h = side;
    out->rotation = rot;
    const float maxSide = 1.2f * static_cast<float>(std::max(W, H));
    return std::isfinite(side) && side > 24.0f && side < maxSide && out->cx > 0 && out->cx < W && out->cy > 0 &&
           out->cy < H;
}

}  // namespace

bool LiveEngine::DetectFace(const uint8_t *rgba, int W, int H, int stride, const SrcRect &letterbox,
                            RotatedRect *roi, LiveResult *res, std::string *err)
{
    float *detIn = static_cast<float *>(detector_.MutableInput(0));
    if (detIn == nullptr) {
        res->ok = false;
        res->status = "ERROR detector: entrada nula";
        return false;
    }
    const auto t = Clock::now();
    RgbaRectToTensor(rgba, W, H, stride, letterbox, kDetectorInput, kDetectorInput, 127.5f, 1.0f / 127.5f, detIn);
    if (!detector_.Run(err)) {
        res->ok = false;
        res->status = "ERROR detector run: " + *err;
        return false;
    }
    res->detectMs = MsSince(t);

    int regIdx = -1, clsIdx = -1;
    const std::vector<TensorInfo> outs = detector_.OutputInfos();
    for (size_t i = 0; i < outs.size(); ++i) {
        if (outs[i].elementNum == kDetectorAnchors * 16) regIdx = static_cast<int>(i);
        if (outs[i].elementNum == kDetectorAnchors) clsIdx = static_cast<int>(i);
    }
    if (regIdx < 0 || clsIdx < 0) {
        res->ok = false;
        res->status = "ERROR detector: salidas inesperadas";
        return false;
    }
    FaceDetection face;
    if (!DecodeBestFace(static_cast<const float *>(detector_.Output(regIdx)),
                        static_cast<const float *>(detector_.Output(clsIdx)), anchors_, kDetectScore,
                        kNmsIouThreshold, &face)) {
        return false;
    }
    res->faceScore = face.score;
    *roi = FaceRoiFromDetection(face, letterbox, kRoiScale);
    return true;
}

LiveResult LiveEngine::Process(const LiveFrame &frame)
{
    LiveResult res;
    std::string err;
    const auto t0 = Clock::now();

    auto t = Clock::now();
    if (!ConvertToUpright(frame, &rgba_, &rgbaW_, &rgbaH_, &err)) {
        res.status = "ERROR conversion: " + err;
        return res;
    }
    res.ok = true;
    res.convertMs = MsSince(t);
    const int W = rgbaW_, H = rgbaH_, stride = rgbaW_ * 4;
    const uint8_t *rgba = rgba_.data();

    // ---- Region de la cara: seguimiento (landmarks del fotograma anterior) o detector ----
    const int side = std::max(W, H);
    const SrcRect letterbox{(W - side) / 2.0f, (H - side) / 2.0f, static_cast<float>(side), static_cast<float>(side)};
    float *lmkIn = static_cast<float *>(landmarks_.MutableInput(0));
    if (lmkIn == nullptr) {
        res.ok = false;
        res.status = "ERROR landmarks: entrada nula";
        return res;
    }

    RotatedRect roi;
    bool usedTracking = false;
    int ptsIdx = -1;
    bool accepted = false;
    std::vector<int> scalarIdx;
    for (int attempt = 0; attempt < 2; ++attempt) {
        if (tracking_) {
            roi = trackRoi_;
            usedTracking = true;
        } else {
            usedTracking = false;
            res.usedDetector = true;
            if (!DetectFace(rgba, W, H, stride, letterbox, &roi, &res, &err)) {
                if (!res.ok) return res;  // error de entrada
                res.status = "sin rostro";
                if (frame.wantOverlay) {
                    res.overlayRgba = rgba_;
                    res.overlayWidth = W;
                    res.overlayHeight = H;
                }
                res.totalMs = MsSince(t0);
                return res;
            }
        }

        t = Clock::now();
        RgbaRotatedRectToTensor(rgba, W, H, stride, roi, kLandmarkInput, kLandmarkInput, 0.0f, 1.0f / 255.0f, lmkIn);
        if (!landmarks_.Run(&err)) {
            tracking_ = false;
            res.ok = false;
            res.status = "ERROR landmarks run: " + err;
            return res;
        }
        res.landmarkMs = MsSince(t);

        ptsIdx = -1;
        scalarIdx.clear();
        const std::vector<TensorInfo> lo = landmarks_.OutputInfos();
        for (size_t i = 0; i < lo.size(); ++i) {
            if (lo[i].elementNum == kLandmarkCount * 3) ptsIdx = static_cast<int>(i);
            else if (lo[i].elementNum == 1) scalarIdx.push_back(static_cast<int>(i));
        }
        if (ptsIdx < 0 || scalarIdx.empty()) {
            tracking_ = false;
            res.ok = false;
            res.status = "ERROR landmarks: salidas inesperadas";
            return res;
        }
        res.presence = Sigmoid(*static_cast<const float *>(landmarks_.Output(scalarIdx[0])));
        accepted = res.presence >= (usedTracking ? kTrackKeepScore : kMinFaceScore);
        if (accepted) break;
        // El seguimiento perdio la cara: se reintenta ahora mismo con el detector.
        tracking_ = false;
        if (usedTracking) res.lostTracking = true;
        if (!usedTracking) {
            if (frame.wantOverlay) {
                res.overlayRgba = rgba_;
                res.overlayWidth = W;
                res.overlayHeight = H;
            }
            res.status = "presencia baja";
            res.totalMs = MsSince(t0);
            return res;
        }
    }
    if (frame.wantOverlay) {
        res.overlayRgba = rgba_;
        res.overlayWidth = W;
        res.overlayHeight = H;
    }
    if (!accepted) {
        res.status = "presencia baja";
        res.totalMs = MsSince(t0);
        return res;
    }

    std::vector<float> img(kLandmarkCount * 3);
    ProjectLandmarksToImage(static_cast<const float *>(landmarks_.Output(ptsIdx)), roi, img.data());
    tracking_ = NextTrackRoi(img.data(), W, H, &trackRoi_);
    res.faceFound = true;
    res.status = "OK";
    ComputeFaceFeatures(img.data(), &res.features);
    // Imagen en espejo si el llamador pidio espejo (vista selfie).
    res.flags = ClassifyInstant(res.features, GestureThresholds(), frame.mirror);

    if (!frame.wantOverlay) {
        res.totalMs = MsSince(t0);
        return res;
    }

    // ---- Superposicion ----
    std::vector<uint8_t> *ov = &res.overlayRgba;
    float cx[4], cy[4];
    const float corners[4][2] = {{0, 0}, {1, 0}, {1, 1}, {0, 1}};
    for (int i = 0; i < 4; ++i) RotatedRectNormToImage(roi, corners[i][0], corners[i][1], &cx[i], &cy[i]);
    for (int i = 0; i < 4; ++i) Line(ov, W, H, cx[i], cy[i], cx[(i + 1) % 4], cy[(i + 1) % 4], 40, 120, 255);
    for (int i = 0; i < kLandmarkCount; ++i) Dot(ov, W, H, img[i * 3], img[i * 3 + 1], 0, 255, 0, 0);
    const int used[] = {lm::kEyeAOuter, lm::kEyeAInner, lm::kEyeAUpper1, lm::kEyeALower1, lm::kEyeAUpper2,
                        lm::kEyeALower2, lm::kEyeBOuter, lm::kEyeBInner, lm::kEyeBUpper1, lm::kEyeBLower1,
                        lm::kEyeBUpper2, lm::kEyeBLower2, lm::kInnerLipUpper, lm::kInnerLipLower,
                        lm::kMouthCornerA, lm::kMouthCornerB, lm::kNoseTip, lm::kFaceEdgeA, lm::kFaceEdgeB};
    for (int idx : used) Dot(ov, W, H, img[idx * 3], img[idx * 3 + 1], 2, 0, 255, 255);

    res.totalMs = MsSince(t0);
    return res;
}

}  // namespace motionaccess
