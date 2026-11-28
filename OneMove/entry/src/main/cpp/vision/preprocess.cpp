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

}  // namespace

void RgbaRectToTensor(const uint8_t *rgba, int width, int height, int strideBytes, const SrcRect &rect,
                      int dstW, int dstH, float mean, float invStd, float *out)
{
    const float scaleX = rect.w / static_cast<float>(dstW);
    const float scaleY = rect.h / static_cast<float>(dstH);
    for (int j = 0; j < dstH; ++j) {
        const float sy = rect.y + (static_cast<float>(j) + 0.5f) * scaleY - 0.5f;
        const int y0 = static_cast<int>(std::floor(sy));
        const float fy = sy - static_cast<float>(y0);
        for (int i = 0; i < dstW; ++i) {
            const float sx = rect.x + (static_cast<float>(i) + 0.5f) * scaleX - 0.5f;
            const int x0 = static_cast<int>(std::floor(sx));
            const float fx = sx - static_cast<float>(x0);
            float *px = out + (static_cast<size_t>(j) * dstW + i) * 3;
            for (int c = 0; c < 3; ++c) {
                const float p00 = Fetch(rgba, width, height, strideBytes, x0, y0, c);
                const float p10 = Fetch(rgba, width, height, strideBytes, x0 + 1, y0, c);
                const float p01 = Fetch(rgba, width, height, strideBytes, x0, y0 + 1, c);
                const float p11 = Fetch(rgba, width, height, strideBytes, x0 + 1, y0 + 1, c);
                const float top = p00 + (p10 - p00) * fx;
                const float bottom = p01 + (p11 - p01) * fx;
                const float v = top + (bottom - top) * fy;
                px[c] = (v - mean) * invStd;
            }
        }
    }
}

}  // namespace motionaccess
