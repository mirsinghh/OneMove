#include "vision/preprocess.h"

#include <cmath>

namespace motionaccess {
namespace {

inline float Fetch(const uint8_t *rgba, int width, int height, int strideBytes, int x, int y, int c)
{
    if (x < 0 || y < 0 || x >= width || y >= height) {
        return 0.0f;
    }
    return static_cast<float>(rgba[static_cast<size_t>(y) * strideBytes + static_cast<size_t>(x) * 4 + c]);
}

// (sx, sy): coordenadas de indice de pixel (el centro del pixel i esta en i).
inline void SampleBilinear(const uint8_t *rgba, int width, int height, int strideBytes, float sx, float sy,
                           float mean, float invStd, float *px)
{
    const int x0 = static_cast<int>(std::floor(sx));
    const int y0 = static_cast<int>(std::floor(sy));
    const float fx = sx - static_cast<float>(x0);
    const float fy = sy - static_cast<float>(y0);
    for (int c = 0; c < 3; ++c) {
        const float p00 = Fetch(rgba, width, height, strideBytes, x0, y0, c);
        const float p10 = Fetch(rgba, width, height, strideBytes, x0 + 1, y0, c);
        const float p01 = Fetch(rgba, width, height, strideBytes, x0, y0 + 1, c);
        const float p11 = Fetch(rgba, width, height, strideBytes, x0 + 1, y0 + 1, c);
        const float top = p00 + (p10 - p00) * fx;
        const float bottom = p01 + (p11 - p01) * fx;
        px[c] = (top + (bottom - top) * fy - mean) * invStd;
    }
}

}  // namespace

void RgbaRectToTensor(const uint8_t *rgba, int width, int height, int strideBytes, const SrcRect &rect,
                      int dstW, int dstH, float mean, float invStd, float *out)
{
    const float scaleX = rect.w / static_cast<float>(dstW);
    const float scaleY = rect.h / static_cast<float>(dstH);
    for (int j = 0; j < dstH; ++j) {
        const float sy = rect.y + (static_cast<float>(j) + 0.5f) * scaleY - 0.5f;
        for (int i = 0; i < dstW; ++i) {
            const float sx = rect.x + (static_cast<float>(i) + 0.5f) * scaleX - 0.5f;
            SampleBilinear(rgba, width, height, strideBytes, sx, sy, mean, invStd,
                           out + (static_cast<size_t>(j) * dstW + i) * 3);
        }
    }
}

void RotatedRectNormToImage(const RotatedRect &roi, float u, float v, float *px, float *py)
{
    // Formula de GetRotatedSubRectToRectTransformMatrix (image_to_tensor_utils.cc), sin flip.
    const float c = std::cos(roi.rotation);
    const float d = std::sin(roi.rotation);
    const float x = u - 0.5f;
    const float y = v - 0.5f;
    *px = roi.cx + roi.w * c * x - roi.h * d * y;
    *py = roi.cy + roi.w * d * x + roi.h * c * y;
}

void RgbaRotatedRectToTensor(const uint8_t *rgba, int width, int height, int strideBytes, const RotatedRect &roi,
                             int dstW, int dstH, float mean, float invStd, float *out)
{
    for (int j = 0; j < dstH; ++j) {
        const float v = (static_cast<float>(j) + 0.5f) / static_cast<float>(dstH);
        for (int i = 0; i < dstW; ++i) {
            const float u = (static_cast<float>(i) + 0.5f) / static_cast<float>(dstW);
            float px = 0, py = 0;
            RotatedRectNormToImage(roi, u, v, &px, &py);
            SampleBilinear(rgba, width, height, strideBytes, px - 0.5f, py - 0.5f, mean, invStd,
                           out + (static_cast<size_t>(j) * dstW + i) * 3);
        }
    }
}

}  // namespace motionaccess
