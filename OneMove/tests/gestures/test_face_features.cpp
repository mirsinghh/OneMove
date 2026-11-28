// Pruebas de gestures/face_features con una cara SINTETICA (no hay datos biometricos en el repositorio).
// Modelo 3D simplificado en cm (x derecha, y abajo, z hacia dentro; la nariz sobresale con z < 0).
// Solo se rellenan los indices que usan los rasgos; el resto de la malla queda en cero.

#include <cmath>
#include <cstdint>
#include <vector>

#include "common/mini_test.h"
#include "gestures/face_features.h"
#include "gestures/landmark_indices.h"

using namespace motionaccess;

namespace {

constexpr double kPi = 3.14159265358979323846;

struct Pose {
    double yawDeg = 0;     // + = la nariz se desplaza hacia la derecha de la imagen
    double rollDeg = 0;    // rotacion en el plano de la imagen (sentido horario en pantalla)
    double eyeHalf = 0.45; // semiapertura de los ojos en cm (0.45 => EAR 0.30)
    double mouthOpenCm = 0;
    double pxPerCm = 40;
    double noisePx = 0;
    uint32_t seed = 1;
    double cx = 300, cy = 300;
    double pitchDeg = 0;   // + = mirando hacia ARRIBA (la barbilla se acerca a la camara)
    double gazeXCm = 0;   // desplazamiento del iris en x de imagen (cm); con irisPoints
    double gazeYCm = 0;   // y (cm), + = abajo
    bool irisPoints = false;
    bool headPoints = false;  // define frente (10) y barbilla (152); sin ellos no hay inclinacion pero el rostro vale
};

struct P3 {
    double x, y, z;
};

double Rand(uint32_t *s)  // LCG determinista en [-1,1]
{
    *s = *s * 1664525u + 1013904223u;
    return (static_cast<double>(*s >> 8) / static_cast<double>(1 << 24)) * 2.0 - 1.0;
}

std::vector<float> MakeFace(const Pose &p)
{
    std::vector<float> lm(kMeshLandmarkCount * 3, 0.0f);
    const double h = p.eyeHalf;
    const double m = p.mouthOpenCm / 2.0;
    auto put = [&](int idx, P3 q) {
        // pitch sobre el eje horizontal (antes del yaw): y' = y cos + z sin ; z' = -y sin + z cos
        const double pitch = p.pitchDeg * kPi / 180.0;
        const double yp = q.y * std::cos(pitch) + q.z * std::sin(pitch);
        const double zp = -q.y * std::sin(pitch) + q.z * std::cos(pitch);
        q = {q.x, yp, zp};
        // yaw sobre el eje vertical: la nariz (z=-3) pasa a x' = +3 sin(yaw) para yaw > 0
        const double yaw = p.yawDeg * kPi / 180.0;
        const double xr = q.x * std::cos(yaw) - q.z * std::sin(yaw);
        const double zr = q.x * std::sin(yaw) + q.z * std::cos(yaw);
        const double yr = q.y;
        // roll en el plano de la imagen
        const double roll = p.rollDeg * kPi / 180.0;
        const double xi = xr * std::cos(roll) - yr * std::sin(roll);
        const double yi = xr * std::sin(roll) + yr * std::cos(roll);
        uint32_t s = p.seed + static_cast<uint32_t>(idx) * 7919u;
        lm[idx * 3] = static_cast<float>(p.cx + xi * p.pxPerCm + Rand(&s) * p.noisePx);
        lm[idx * 3 + 1] = static_cast<float>(p.cy + yi * p.pxPerCm + Rand(&s) * p.noisePx);
        lm[idx * 3 + 2] = static_cast<float>(zr * p.pxPerCm);
    };
    // Ojo A (lado de la 33, izquierda de la imagen)
    put(lm::kEyeAOuter, {-4.5, -1.0, 0.0});
    put(lm::kEyeAInner, {-1.5, -1.0, 0.2});
    put(lm::kEyeAUpper1, {-3.5, -1.0 - h, 0.0});
    put(lm::kEyeALower1, {-3.5, -1.0 + h, 0.0});
    put(lm::kEyeAUpper2, {-2.3, -1.0 - h, 0.0});
    put(lm::kEyeALower2, {-2.3, -1.0 + h, 0.0});
    // Ojo B
    put(lm::kEyeBOuter, {4.5, -1.0, 0.0});
    put(lm::kEyeBInner, {1.5, -1.0, 0.2});
    put(lm::kEyeBUpper1, {3.5, -1.0 - h, 0.0});
    put(lm::kEyeBLower1, {3.5, -1.0 + h, 0.0});
    put(lm::kEyeBUpper2, {2.3, -1.0 - h, 0.0});
    put(lm::kEyeBLower2, {2.3, -1.0 + h, 0.0});
    // Nariz y bordes de la cara (los bordes quedan mas atras que la punta de la nariz)
    put(lm::kNoseTip, {0.0, 1.5, -3.0});
    put(lm::kFaceEdgeA, {-7.5, 0.0, 4.0});
    put(lm::kFaceEdgeB, {7.5, 0.0, 4.0});
    // Boca
    put(lm::kMouthCornerA, {-2.5, 4.5, 0.5});
    put(lm::kMouthCornerB, {2.5, 4.5, 0.5});
    put(lm::kInnerLipUpper, {0.0, 4.5 - m, 0.0});
    put(lm::kInnerLipLower, {0.0, 4.5 + m, 0.0});
    if (p.irisPoints) {
        // Centro de las esquinas de cada ojo: A = (-3.0, -1.0), B = (3.0, -1.0); semiancho 1.5 cm.
        put(lm::kIrisA, {-3.0 + p.gazeXCm, -1.0 + p.gazeYCm, 0.0});
        put(lm::kIrisB, {3.0 + p.gazeXCm, -1.0 + p.gazeYCm, 0.0});
    }
    if (p.headPoints) {
        put(lm::kForehead, {0.0, -8.0, 0.0});
        put(lm::kChin, {0.0, 9.0, 0.0});
    }
    return lm;
}

FaceFeatures Features(const Pose &p)
{
    FaceFeatures f;
    const std::vector<float> lm = MakeFace(p);
    CHECK(ComputeFaceFeatures(lm.data(), &f));
    return f;
}

void TestNeutralFace()
{
    const FaceFeatures f = Features(Pose());
    CHECK(f.valid);
    CHECK_NEAR(f.yawDeg, 0.0, 0.5);
    CHECK_NEAR(f.rollDeg, 0.0, 0.01);
    CHECK_NEAR(f.earA, 0.30, 0.01);
    CHECK_NEAR(f.earB, 0.30, 0.01);
    CHECK_NEAR(f.mar, 0.0, 0.001);
    CHECK_NEAR(f.eyeDistance, 9.0 * 40.0, 0.5);
}

void TestPitchSignAndMagnitude()
{
    Pose p;
    p.headPoints = true;
    CHECK_NEAR(Features(p).pitchDeg, 0.0, 0.5);
    for (double deg : {10.0, 20.0, 30.0}) {
        p.pitchDeg = deg;
        CHECK_NEAR(Features(p).pitchDeg, deg, 1.0);    // arriba = positivo
        p.pitchDeg = -deg;
        CHECK_NEAR(Features(p).pitchDeg, -deg, 1.0);   // abajo = negativo
    }
    // El yaw y el roll no deben mover la inclinacion.
    p.pitchDeg = 15;
    p.yawDeg = 20;
    p.rollDeg = 10;
    CHECK_NEAR(Features(p).pitchDeg, 15.0, 3.0);
}

void TestGazeFromIris()
{
    Pose p;
    p.irisPoints = true;
    CHECK_NEAR(Features(p).gazeH, 0.0, 0.02);
    CHECK_NEAR(Features(p).gazeV, 0.0, 0.02);
    p.gazeXCm = 0.45;  // 0.3 semianchos hacia la derecha de la imagen
    CHECK_NEAR(Features(p).gazeH, 0.3, 0.02);
    p.gazeXCm = -0.45;
    CHECK_NEAR(Features(p).gazeH, -0.3, 0.02);
    p.gazeXCm = 0;
    p.gazeYCm = 0.3;  // hacia abajo
    CHECK_NEAR(Features(p).gazeV, 0.2, 0.02);
    // El roll de la cabeza no debe cambiar la mirada (se mide sobre el eje de los ojos).
    p.gazeXCm = 0.45;
    p.gazeYCm = 0;
    p.rollDeg = 20;
    CHECK_NEAR(Features(p).gazeH, 0.3, 0.03);
    CHECK_NEAR(Features(p).gazeV, 0.0, 0.03);
    // El giro de la cabeza (yaw) tampoco lo mueve apreciablemente.
    p.rollDeg = 0;
    p.yawDeg = 20;
    CHECK_NEAR(Features(p).gazeH, 0.3, 0.08);
}

void TestGazeWithoutIrisIsZeroAndFaceStaysValid()
{
    Pose p;  // sin puntos de iris (landmarks a cero)
    const FaceFeatures f = Features(p);
    CHECK(f.valid);
    CHECK_NEAR(f.gazeH, 0.0, 1e-6);
    CHECK_NEAR(f.gazeV, 0.0, 1e-6);
}

void TestPitchMissingPointsKeepsFaceValid()
{
    Pose p;  // sin frente ni barbilla (landmarks a cero): el rostro sigue siendo valido, sin inclinacion
    const FaceFeatures f = Features(p);
    CHECK(f.valid);
    CHECK_NEAR(f.pitchDeg, 0.0, 1e-6);
}

void TestYawSignAndMagnitude()
{
    // Con este modelo yawDeg = asin(0.933 tan(yaw)): fiable (error < 4 grados) hasta ~30 grados.
    for (double yaw : {10.0, 20.0, 30.0}) {
        Pose p;
        p.yawDeg = yaw;
        const FaceFeatures right = Features(p);
        p.yawDeg = -yaw;
        const FaceFeatures left = Features(p);
        CHECK(right.yawDeg > 0);
        CHECK(left.yawDeg < 0);
        CHECK_NEAR(right.yawDeg, yaw, 4.0);
        CHECK_NEAR(left.yawDeg, -yaw, 4.0);
        CHECK_NEAR(right.yawDeg, -left.yawDeg, 0.01);  // simetria
    }
}

void TestYawMonotonic()
{
    double prev = -1000;
    for (double yaw = -40; yaw <= 40; yaw += 5) {
        Pose p;
        p.yawDeg = yaw;
        const FaceFeatures f = Features(p);
        CHECK(f.yawDeg > prev);
        prev = f.yawDeg;
    }
}

void TestRollDoesNotAffectOtherFeatures()
{
    Pose base;
    base.yawDeg = 20;
    base.mouthOpenCm = 2.0;
    base.eyeHalf = 0.2;
    const FaceFeatures a = Features(base);
    for (double roll : {-30.0, 15.0, 45.0}) {
        Pose p = base;
        p.rollDeg = roll;
        const FaceFeatures b = Features(p);
        CHECK_NEAR(b.rollDeg, roll, 0.05);
        CHECK_NEAR(b.yawDeg, a.yawDeg, 0.1);
        CHECK_NEAR(b.mar, a.mar, 0.002);
        CHECK_NEAR(b.earA, a.earA, 0.002);
        CHECK_NEAR(b.earB, a.earB, 0.002);
    }
}

void TestScaleInvariance()
{
    Pose p;
    p.yawDeg = 15;
    p.mouthOpenCm = 1.5;
    const FaceFeatures a = Features(p);
    p.pxPerCm = 120;
    const FaceFeatures b = Features(p);
    CHECK_NEAR(b.yawDeg, a.yawDeg, 0.01);
    CHECK_NEAR(b.mar, a.mar, 0.001);
    CHECK_NEAR(b.earA, a.earA, 0.001);
    CHECK_NEAR(b.eyeDistance, a.eyeDistance * 3.0, 0.5);
}

void TestMouthAndEyes()
{
    Pose p;
    p.mouthOpenCm = 2.5;  // MAR = 2.5 / 5
    CHECK_NEAR(Features(p).mar, 0.5, 0.01);
    p.mouthOpenCm = 0.5;
    CHECK_NEAR(Features(p).mar, 0.1, 0.01);

    p = Pose();
    p.eyeHalf = 0.05;  // cerrados
    const FaceFeatures c = Features(p);
    CHECK_NEAR(c.earA, 0.033, 0.01);
    CHECK_NEAR(c.earB, 0.033, 0.01);
}

void TestNoiseRobustness()
{
    // Ruido de +-0.4 px (la cara mide ~360 px de ancho entre ojos): el giro debe variar menos de 2 grados.
    for (uint32_t seed = 1; seed <= 20; ++seed) {
        Pose p;
        p.yawDeg = 20;
        p.noisePx = 0.4;
        p.seed = seed;
        const FaceFeatures f = Features(p);
        CHECK_NEAR(f.yawDeg, 19.85, 2.0);
        CHECK_NEAR(f.mar, 0.0, 0.01);
    }
}

void TestClassifyFlags()
{
    const GestureThresholds t;
    {
        const GestureFlags g = ClassifyInstant(Features(Pose()), t, false);
        CHECK(g.valid);
        CHECK(!g.headLeft && !g.headRight && !g.mouthOpen && !g.eyesClosed);
    }
    {
        Pose p;
        p.mouthOpenCm = 2.0;
        const GestureFlags g = ClassifyInstant(Features(p), t, false);
        CHECK(g.mouthOpen);
        CHECK(!g.headLeft && !g.headRight && !g.eyesClosed);
    }
    {
        Pose p;
        p.eyeHalf = 0.05;
        const GestureFlags g = ClassifyInstant(Features(p), t, false);
        CHECK(g.eyesClosed);
        Pose one;  // un solo ojo cerrado no es EYES_CLOSED (el guiño es P1)
        FaceFeatures f = Features(one);
        f.earA = 0.05f;
        CHECK(!ClassifyInstant(f, t, false).eyesClosed);
    }
    {
        // Sin espejo: nariz hacia la derecha de la imagen = el usuario gira a SU izquierda.
        Pose p;
        p.yawDeg = 25;
        const FaceFeatures f = Features(p);
        const GestureFlags plain = ClassifyInstant(f, t, false);
        CHECK(plain.headLeft && !plain.headRight);
        const GestureFlags mirrored = ClassifyInstant(f, t, true);
        CHECK(mirrored.headRight && !mirrored.headLeft);
        p.yawDeg = -25;
        const FaceFeatures g = Features(p);
        CHECK(ClassifyInstant(g, t, false).headRight);
        CHECK(ClassifyInstant(g, t, true).headLeft);
    }
    {
        Pose p;
        p.yawDeg = 8;  // por debajo del umbral
        const GestureFlags g = ClassifyInstant(Features(p), t, false);
        CHECK(!g.headLeft && !g.headRight);
    }
    {
        Pose p;
        p.yawDeg = 25;
        p.mouthOpenCm = 2.0;
        const GestureFlags g = ClassifyInstant(Features(p), t, false);
        CHECK(g.headLeft && g.mouthOpen);  // gestos simultaneos se informan por separado
    }
}

void TestInvalidInputs()
{
    FaceFeatures f;
    CHECK(!ComputeFaceFeatures(nullptr, &f));
    CHECK(!f.valid);
    CHECK(!ComputeFaceFeatures(MakeFace(Pose()).data(), nullptr));

    std::vector<float> lm = MakeFace(Pose());
    lm[lm::kNoseTip * 3] = NAN;
    CHECK(!ComputeFaceFeatures(lm.data(), &f));
    CHECK(!f.valid);

    // Malla vacia (todo ceros): ojos coincidentes
    std::vector<float> zeros(kMeshLandmarkCount * 3, 0.0f);
    CHECK(!ComputeFaceFeatures(zeros.data(), &f));

    // Bordes de la cara invertidos
    lm = MakeFace(Pose());
    for (int c = 0; c < 3; ++c) std::swap(lm[lm::kFaceEdgeA * 3 + c], lm[lm::kFaceEdgeB * 3 + c]);
    CHECK(!ComputeFaceFeatures(lm.data(), &f));

    // Rostro demasiado pequeno: valido para los rasgos, pero no se evalua ningun gesto
    Pose small;
    small.pxPerCm = 1.5;  // distancia entre ojos 13.5 px
    small.mouthOpenCm = 3.0;
    const FaceFeatures sf = Features(small);
    CHECK(sf.valid);
    const GestureFlags g = ClassifyInstant(sf, GestureThresholds(), false);
    CHECK(!g.valid);
    CHECK(!g.mouthOpen);
}

}  // namespace

int main()
{
    RUN(TestNeutralFace);
    RUN(TestPitchSignAndMagnitude);
    RUN(TestPitchMissingPointsKeepsFaceValid);
    RUN(TestGazeFromIris);
    RUN(TestGazeWithoutIrisIsZeroAndFaceStaysValid);
    RUN(TestYawSignAndMagnitude);
    RUN(TestYawMonotonic);
    RUN(TestRollDoesNotAffectOtherFeatures);
    RUN(TestScaleInvariance);
    RUN(TestMouthAndEyes);
    RUN(TestNoiseRobustness);
    RUN(TestClassifyFlags);
    RUN(TestInvalidInputs);
    TEST_MAIN_END();
}
