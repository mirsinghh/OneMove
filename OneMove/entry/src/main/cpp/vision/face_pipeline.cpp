#include "vision/face_pipeline.h"

#include <algorithm>
#include <cmath>

namespace motionaccess {
namespace {

constexpr float kPi = 3.14159265358979323846f;

float NormalizeRadians(float angle)
{
    return angle - 2.0f * kPi * std::floor((angle + kPi) / (2.0f * kPi));
}

float Iou(const FaceDetection &a, const FaceDetection &b)
{
    const float ix = std::max(0.0f, std::min(a.xmax, b.xmax) - std::max(a.xmin, b.xmin));
    const float iy = std::max(0.0f, std::min(a.ymax, b.ymax) - std::max(a.ymin, b.ymin));
    const float inter = ix * iy;
    const float areaA = (a.xmax - a.xmin) * (a.ymax - a.ymin);
    const float areaB = (b.xmax - b.xmin) * (b.ymax - b.ymin);
    const float uni = areaA + areaB - inter;
    return uni > 0 ? inter / uni : 0.0f;
}

}  // namespace

std::vector<Anchor> GenerateFaceAnchors()
{
    // Estructura de SsdAnchorsCalculator::GenerateAnchors con strides {8,16,16,16}, aspect_ratios {1.0},
    // interpolated_scale_aspect_ratio=1.0 (=> 2 anclajes por capa), offsets 0.5, entrada 128.
    struct Group {
        int stride;
        int layers;  // capas consecutivas con el mismo stride
    };
    const Group groups[] = {{8, 1}, {16, 3}};
    std::vector<Anchor> anchors;
    anchors.reserve(kDetectorAnchors);
    for (const Group &g : groups) {
        const int perCell = 2 * g.layers;
        const int fm = static_cast<int>(std::ceil(static_cast<float>(kDetectorInput) / static_cast<float>(g.stride)));
        for (int y = 0; y < fm; ++y) {
            for (int x = 0; x < fm; ++x) {
                for (int k = 0; k < perCell; ++k) {
                    Anchor a;
                    a.cx = (static_cast<float>(x) + 0.5f) / static_cast<float>(fm);
                    a.cy = (static_cast<float>(y) + 0.5f) / static_cast<float>(fm);
                    anchors.push_back(a);
                }
            }
        }
    }
    return anchors;
}

bool DecodeBestFace(const float *regressors, const float *logits, const std::vector<Anchor> &anchors,
                    float minScore, float iouThreshold, FaceDetection *out)
{
    if (regressors == nullptr || logits == nullptr || anchors.size() != static_cast<size_t>(kDetectorAnchors)) {
        return false;
    }
    const float scale = static_cast<float>(kDetectorInput);  // x_scale = y_scale = w_scale = h_scale = 128
    std::vector<FaceDetection> cands;
    for (int i = 0; i < kDetectorAnchors; ++i) {
        float s = std::max(-100.0f, std::min(100.0f, logits[i]));  // score_clipping_thresh = 100
        s = 1.0f / (1.0f + std::exp(-s));
        if (s < minScore) continue;
        const float *r = regressors + i * 16;
        // reverse_output_order=true => formato XYWH: x_center, y_center, w, h
        const float cx = r[0] / scale * 1.0f + anchors[i].cx;
        const float cy = r[1] / scale * 1.0f + anchors[i].cy;
        const float w = r[2] / scale * 1.0f;
        const float h = r[3] / scale * 1.0f;
        FaceDetection d;
        d.score = s;
        d.xmin = cx - w / 2.0f;
        d.xmax = cx + w / 2.0f;
        d.ymin = cy - h / 2.0f;
        d.ymax = cy + h / 2.0f;
        for (int k = 0; k < 6; ++k) {
            d.kp[k][0] = r[4 + 2 * k] / scale + anchors[i].cx;
            d.kp[k][1] = r[4 + 2 * k + 1] / scale + anchors[i].cy;
        }
        cands.push_back(d);
    }
    if (cands.empty()) return false;
    std::sort(cands.begin(), cands.end(),
              [](const FaceDetection &a, const FaceDetection &b) { return a.score > b.score; });

    // NMS ponderado (WEIGHTED, IoU): el primer grupo = mejor deteccion + las que solapan > umbral;
    // caja y puntos = media ponderada por puntuacion; la puntuacion es la de la mejor.
    const FaceDetection &best = cands[0];
    FaceDetection merged = best;
    double total = 0, xmin = 0, ymin = 0, xmax = 0, ymax = 0;
    double kp[6][2] = {};
    for (const FaceDetection &c : cands) {
        if (Iou(c, best) <= iouThreshold) continue;
        total += c.score;
        xmin += c.xmin * c.score;
        ymin += c.ymin * c.score;
        xmax += c.xmax * c.score;
        ymax += c.ymax * c.score;
        for (int k = 0; k < 6; ++k) {
            kp[k][0] += c.kp[k][0] * c.score;
            kp[k][1] += c.kp[k][1] * c.score;
        }
    }
    if (total > 0) {
        merged.xmin = static_cast<float>(xmin / total);
        merged.ymin = static_cast<float>(ymin / total);
        merged.xmax = static_cast<float>(xmax / total);
        merged.ymax = static_cast<float>(ymax / total);
        for (int k = 0; k < 6; ++k) {
            merged.kp[k][0] = static_cast<float>(kp[k][0] / total);
            merged.kp[k][1] = static_cast<float>(kp[k][1] / total);
        }
    }
    *out = merged;
    return true;
}

RotatedRect FaceRoiFromDetection(const FaceDetection &det, const SrcRect &letterbox, float scale)
{
    // Del cuadrado normalizado del detector a pixeles de la imagen.
    auto toX = [&](float nx) { return letterbox.x + nx * letterbox.w; };
    auto toY = [&](float ny) { return letterbox.y + ny * letterbox.h; };

    const float xmin = toX(det.xmin), xmax = toX(det.xmax);
    const float ymin = toY(det.ymin), ymax = toY(det.ymax);

    RotatedRect roi;
    roi.cx = (xmin + xmax) / 2.0f;
    roi.cy = (ymin + ymax) / 2.0f;
    roi.w = (xmax - xmin) * scale;
    roi.h = (ymax - ymin) * scale;

    // DetectionsToRectsCalculator::ComputeRotation con target_angle = 0, puntos 0 -> 1.
    const float x0 = toX(det.kp[0][0]), y0 = toY(det.kp[0][1]);
    const float x1 = toX(det.kp[1][0]), y1 = toY(det.kp[1][1]);
    roi.rotation = NormalizeRadians(0.0f - std::atan2(-(y1 - y0), x1 - x0));
    return roi;
}

void ProjectLandmarksToImage(const float *lm, const RotatedRect &roi, float *out)
{
    const float n = static_cast<float>(kLandmarkInput);
    for (int i = 0; i < kLandmarkCount; ++i) {
        float px = 0, py = 0;
        RotatedRectNormToImage(roi, lm[i * 3] / n, lm[i * 3 + 1] / n, &px, &py);
        out[i * 3] = px;
        out[i * 3 + 1] = py;
        out[i * 3 + 2] = lm[i * 3 + 2] / n * roi.w;  // z con la misma escala que x (ancho del ROI)
    }
}

}  // namespace motionaccess
