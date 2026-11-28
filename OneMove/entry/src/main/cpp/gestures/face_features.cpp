#include "gestures/face_features.h"

#include <algorithm>
#include <cmath>

#include "gestures/landmark_indices.h"

namespace motionaccess {
namespace {

constexpr float kRadToDeg = 57.29577951308232f;

struct P2 {
    float x, y;
};

P2 At(const float *lm, int i)
{
    return {lm[i * 3], lm[i * 3 + 1]};
}

float Dist(P2 a, P2 b)
{
    return std::hypot(a.x - b.x, a.y - b.y);
}

// Apertura de un ojo (EAR de 6 puntos): (|up1-lo1| + |up2-lo2|) / (2 |outer-inner|).
float Ear(const float *lm, int outer, int inner, int up1, int lo1, int up2, int lo2)
{
    const float w = Dist(At(lm, outer), At(lm, inner));
    if (!(w > 1e-6f)) return 0.0f;
    return (Dist(At(lm, up1), At(lm, lo1)) + Dist(At(lm, up2), At(lm, lo2))) / (2.0f * w);
}

}  // namespace

bool ComputeFaceFeatures(const float *lm, FaceFeatures *out)
{
    if (out == nullptr) return false;
    *out = FaceFeatures();
    if (lm == nullptr) return false;
    for (int i = 0; i < kMeshLandmarkCount * 3; ++i) {
        if (!std::isfinite(lm[i])) return false;
    }

    const P2 eyeA = At(lm, lm::kEyeAOuter);
    const P2 eyeB = At(lm, lm::kEyeBOuter);
    const float eyeDist = Dist(eyeA, eyeB);
    if (!(eyeDist > 1e-3f)) return false;

    // Eje a del rostro: de la esquina externa A a la B (sin roll). Se mide la posicion de la nariz entre los
    // bordes de la cara sobre ese eje, de modo que la inclinacion de la cabeza no altera el giro.
    const float ux = (eyeB.x - eyeA.x) / eyeDist;
    const float uy = (eyeB.y - eyeA.y) / eyeDist;
    auto axis = [&](int idx) {
        const P2 p = At(lm, idx);
        return (p.x - eyeA.x) * ux + (p.y - eyeA.y) * uy;
    };
    const float aEdgeA = axis(lm::kFaceEdgeA);
    const float aEdgeB = axis(lm::kFaceEdgeB);
    const float halfWidth = (aEdgeB - aEdgeA) / 2.0f;
    if (!(halfWidth > 0.1f * eyeDist)) return false;  // bordes invertidos o casi juntos

    const float mid = (aEdgeA + aEdgeB) / 2.0f;
    const float ratio = std::max(-1.0f, std::min(1.0f, (axis(lm::kNoseTip) - mid) / halfWidth));

    const float mouthW = Dist(At(lm, lm::kMouthCornerA), At(lm, lm::kMouthCornerB));
    if (!(mouthW > 1e-6f)) return false;

    out->eyeDistance = eyeDist;
    out->rollDeg = std::atan2(uy, ux) * kRadToDeg;
    out->yawRatio = ratio;
    out->yawDeg = std::asin(ratio) * kRadToDeg;
    out->earA = Ear(lm, lm::kEyeAOuter, lm::kEyeAInner, lm::kEyeAUpper1, lm::kEyeALower1, lm::kEyeAUpper2,
                    lm::kEyeALower2);
    out->earB = Ear(lm, lm::kEyeBOuter, lm::kEyeBInner, lm::kEyeBUpper1, lm::kEyeBLower1, lm::kEyeBUpper2,
                    lm::kEyeBLower2);
    // Eje vertical de la cara (perpendicular al eje de los ojos, hacia abajo en la imagen).
    const float vx = -uy;
    const float vy = ux;
    const float fx = lm[lm::kForehead * 3], fy = lm[lm::kForehead * 3 + 1], fz = lm[lm::kForehead * 3 + 2];
    const float cx = lm[lm::kChin * 3], cy = lm[lm::kChin * 3 + 1], cz = lm[lm::kChin * 3 + 2];
    const float faceHeight = (cx - fx) * vx + (cy - fy) * vy;
    // Frente/barbilla invertidas o degeneradas: no se pierde el rostro (los demas rasgos siguen valiendo),
    // solo no hay inclinacion (0). z menor = mas cerca de la camara; mirando arriba la barbilla se acerca.
    out->pitchDeg = faceHeight > 0.5f * eyeDist ? std::atan2(fz - cz, faceHeight) * kRadToDeg : 0.0f;
    // Mirada: desplazamiento del iris respecto al centro de las esquinas de cada ojo, sobre el eje de los ojos (u) y
    // su perpendicular (v), en semianchos de ojo. Si el modelo no da iris validos, se queda en 0.
    auto gazeOf = [&](int outer, int inner, int iris, float *h, float *v) {
        const P2 o = At(lm, outer), i = At(lm, inner), c = At(lm, iris);
        const float half = Dist(o, i) / 2.0f;
        if (!(half > 1e-3f)) return false;
        const float mx = (o.x + i.x) / 2.0f, my = (o.y + i.y) / 2.0f;
        *h = ((c.x - mx) * ux + (c.y - my) * uy) / half;
        *v = (-(c.x - mx) * uy + (c.y - my) * ux) / half;
        return std::isfinite(*h) && std::isfinite(*v) && std::fabs(*h) <= 2.0f && std::fabs(*v) <= 2.0f;
    };
    float hA = 0, vA = 0, hB = 0, vB = 0;
    if (gazeOf(lm::kEyeAOuter, lm::kEyeAInner, lm::kIrisA, &hA, &vA) &&
        gazeOf(lm::kEyeBOuter, lm::kEyeBInner, lm::kIrisB, &hB, &vB)) {
        out->gazeH = (hA + hB) / 2.0f;
        out->gazeV = (vA + vB) / 2.0f;
    }
    out->mar = Dist(At(lm, lm::kInnerLipUpper), At(lm, lm::kInnerLipLower)) / mouthW;
    out->valid = true;
    return true;
}

GestureFlags ClassifyInstant(const FaceFeatures &f, const GestureThresholds &t, bool imageMirrored)
{
    GestureFlags g;
    if (!f.valid || f.eyeDistance < t.minEyeDistance) return g;
    g.valid = true;
    const bool noseRight = f.yawDeg > t.headYawDeg;
    const bool noseLeft = f.yawDeg < -t.headYawDeg;
    g.headLeft = imageMirrored ? noseLeft : noseRight;
    g.headRight = imageMirrored ? noseRight : noseLeft;
    g.mouthOpen = f.mar > t.mouthOpenMar;
    g.eyesClosed = f.earA < t.eyesClosedEar && f.earB < t.eyesClosedEar;
    return g;
}

}  // namespace motionaccess
