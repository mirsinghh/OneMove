// Pruebas de la geometria del pipeline (vision/face_pipeline, vision/preprocess) con datos sinteticos.

#include <cmath>
#include <vector>

#include "common/mini_test.h"
#include "vision/face_pipeline.h"
#include "vision/preprocess.h"

using namespace motionaccess;

namespace {

constexpr double kPi = 3.14159265358979323846;

void TestAnchors()
{
    const std::vector<Anchor> a = GenerateFaceAnchors();
    CHECK(a.size() == 896);
    // Primer nivel: rejilla 16x16, 2 anclajes por celda, centros en (x+0.5)/16
    CHECK_NEAR(a[0].cx, 0.5 / 16, 1e-6);
    CHECK_NEAR(a[0].cy, 0.5 / 16, 1e-6);
    CHECK_NEAR(a[1].cx, 0.5 / 16, 1e-6);   // segundo anclaje de la misma celda
    CHECK_NEAR(a[2].cx, 1.5 / 16, 1e-6);   // celda siguiente
    CHECK_NEAR(a[2 * 16].cy, 1.5 / 16, 1e-6);  // siguiente fila
    CHECK_NEAR(a[511].cx, 15.5 / 16, 1e-6);
    CHECK_NEAR(a[511].cy, 15.5 / 16, 1e-6);
    // Segundo nivel: rejilla 8x8, 6 anclajes por celda
    CHECK_NEAR(a[512].cx, 0.5 / 8, 1e-6);
    CHECK_NEAR(a[517].cx, 0.5 / 8, 1e-6);
    CHECK_NEAR(a[518].cx, 1.5 / 8, 1e-6);
    CHECK_NEAR(a[895].cx, 7.5 / 8, 1e-6);
    CHECK_NEAR(a[895].cy, 7.5 / 8, 1e-6);
    for (const Anchor &x : a) {
        CHECK(x.cx > 0 && x.cx < 1 && x.cy > 0 && x.cy < 1);
    }
}

struct Net {
    std::vector<float> reg = std::vector<float>(kDetectorAnchors * 16, 0.0f);
    std::vector<float> logit = std::vector<float>(kDetectorAnchors, -10.0f);
};

void SetAnchor(Net *n, int i, float logit, float dx, float dy, float w, float h)
{
    n->logit[i] = logit;
    float *r = n->reg.data() + i * 16;
    r[0] = dx * kDetectorInput;  // el modelo codifica desplazamientos en unidades de 1/128
    r[1] = dy * kDetectorInput;
    r[2] = w * kDetectorInput;
    r[3] = h * kDetectorInput;
}

void SetKeypoint(Net *n, int i, int k, float dx, float dy)
{
    n->reg[i * 16 + 4 + 2 * k] = dx * kDetectorInput;
    n->reg[i * 16 + 4 + 2 * k + 1] = dy * kDetectorInput;
}

void TestDecodeSingle()
{
    const std::vector<Anchor> a = GenerateFaceAnchors();
    Net n;
    const int i = 100;
    SetAnchor(&n, i, 5.0f, 0.02f, -0.03f, 0.4f, 0.5f);
    SetKeypoint(&n, i, 0, -0.1f, -0.05f);
    SetKeypoint(&n, i, 1, 0.1f, -0.05f);
    FaceDetection d;
    CHECK(DecodeBestFace(n.reg.data(), n.logit.data(), a, 0.5f, 0.3f, &d));
    CHECK_NEAR(d.score, 1.0 / (1.0 + std::exp(-5.0)), 1e-5);
    const double cx = a[i].cx + 0.02, cy = a[i].cy - 0.03;
    CHECK_NEAR((d.xmin + d.xmax) / 2, cx, 1e-5);
    CHECK_NEAR((d.ymin + d.ymax) / 2, cy, 1e-5);
    CHECK_NEAR(d.xmax - d.xmin, 0.4, 1e-5);
    CHECK_NEAR(d.ymax - d.ymin, 0.5, 1e-5);
    CHECK_NEAR(d.kp[0][0], a[i].cx - 0.1, 1e-5);
    CHECK_NEAR(d.kp[1][1], a[i].cy - 0.05, 1e-5);
}

void TestDecodeNoFaceAndThreshold()
{
    const std::vector<Anchor> a = GenerateFaceAnchors();
    Net n;
    FaceDetection d;
    CHECK(!DecodeBestFace(n.reg.data(), n.logit.data(), a, 0.5f, 0.3f, &d));  // todo muy negativo
    SetAnchor(&n, 10, 0.0f, 0, 0, 0.3f, 0.3f);  // sigmoide(0)=0.5: justo en el umbral (>=)
    CHECK(DecodeBestFace(n.reg.data(), n.logit.data(), a, 0.5f, 0.3f, &d));
    SetAnchor(&n, 10, -0.5f, 0, 0, 0.3f, 0.3f);  // 0.378 < 0.5
    CHECK(!DecodeBestFace(n.reg.data(), n.logit.data(), a, 0.5f, 0.3f, &d));
    // Recorte de logits a +-100: no debe dar NaN
    SetAnchor(&n, 11, 1000.0f, 0, 0, 0.3f, 0.3f);
    CHECK(DecodeBestFace(n.reg.data(), n.logit.data(), a, 0.5f, 0.3f, &d));
    CHECK(std::isfinite(d.score));
    CHECK_NEAR(d.score, 1.0, 1e-6);
    CHECK(!DecodeBestFace(nullptr, n.logit.data(), a, 0.5f, 0.3f, &d));
}

void TestWeightedNms()
{
    const std::vector<Anchor> a = GenerateFaceAnchors();
    Net n;
    // Dos anclajes de la misma celda (0 y 1): misma caja base; desplazamos la segunda un poco.
    SetAnchor(&n, 0, 4.0f, 0.00f, 0.0f, 0.30f, 0.30f);
    SetAnchor(&n, 1, 2.0f, 0.02f, 0.0f, 0.30f, 0.30f);
    // Un tercero lejano (otro rostro) que NO debe mezclarse
    SetAnchor(&n, 700, 3.0f, 0.0f, 0.0f, 0.2f, 0.2f);
    FaceDetection d;
    CHECK(DecodeBestFace(n.reg.data(), n.logit.data(), a, 0.5f, 0.3f, &d));
    const double s0 = 1.0 / (1.0 + std::exp(-4.0)), s1 = 1.0 / (1.0 + std::exp(-2.0));
    CHECK_NEAR(d.score, s0, 1e-5);  // la puntuacion es la de la mejor
    const double c0 = a[0].cx, c1 = a[1].cx + 0.02;
    const double expected = (c0 * s0 + c1 * s1) / (s0 + s1);  // media ponderada por puntuacion
    CHECK_NEAR((d.xmin + d.xmax) / 2, expected, 1e-5);
}

void TestRoi()
{
    // Cuadrado de letterbox de 1000 px sobre una imagen de 600x1000 (x desplazada -200)
    const SrcRect lb{-200.0f, 0.0f, 1000.0f, 1000.0f};
    FaceDetection d;
    d.xmin = 0.4f; d.xmax = 0.6f; d.ymin = 0.3f; d.ymax = 0.5f;
    d.kp[0][0] = 0.45f; d.kp[0][1] = 0.4f;
    d.kp[1][0] = 0.55f; d.kp[1][1] = 0.4f;
    RotatedRect r = FaceRoiFromDetection(d, lb, 1.5f);
    CHECK_NEAR(r.cx, -200 + 0.5 * 1000, 1e-3);
    CHECK_NEAR(r.cy, 400, 1e-3);
    CHECK_NEAR(r.w, 0.2 * 1000 * 1.5, 1e-3);
    CHECK_NEAR(r.h, 0.2 * 1000 * 1.5, 1e-3);
    CHECK_NEAR(r.rotation, 0.0, 1e-6);

    // Ojo 1 mas alto (y menor) que el ojo 0: rotacion NEGATIVA (como la medida en el movil: -3.7 grados)
    d.kp[1][1] = 0.38f;
    r = FaceRoiFromDetection(d, lb, 1.5f);
    CHECK(r.rotation < 0);
    CHECK_NEAR(r.rotation, -std::atan2(0.02, 0.10), 1e-5);
    // Ojo 1 mas bajo: positiva
    d.kp[1][1] = 0.42f;
    CHECK(FaceRoiFromDetection(d, lb, 1.5f).rotation > 0);
}

void TestRotatedRectMapping()
{
    RotatedRect r;
    r.cx = 300; r.cy = 200; r.w = 100; r.h = 60; r.rotation = 0;
    float x, y;
    RotatedRectNormToImage(r, 0.5f, 0.5f, &x, &y);
    CHECK_NEAR(x, 300, 1e-4); CHECK_NEAR(y, 200, 1e-4);
    RotatedRectNormToImage(r, 0.0f, 0.0f, &x, &y);
    CHECK_NEAR(x, 250, 1e-4); CHECK_NEAR(y, 170, 1e-4);
    RotatedRectNormToImage(r, 1.0f, 1.0f, &x, &y);
    CHECK_NEAR(x, 350, 1e-4); CHECK_NEAR(y, 230, 1e-4);

    // 90 grados: el borde derecho del recorte (u=1, v=0.5) cae en el borde INFERIOR del rectangulo
    r.rotation = static_cast<float>(kPi / 2);
    RotatedRectNormToImage(r, 1.0f, 0.5f, &x, &y);
    CHECK_NEAR(x, 300, 1e-3); CHECK_NEAR(y, 250, 1e-3);
    // 180 grados: la esquina (0,0) cae en la (1,1) sin rotar
    r.rotation = static_cast<float>(kPi);
    RotatedRectNormToImage(r, 0.0f, 0.0f, &x, &y);
    CHECK_NEAR(x, 350, 1e-3); CHECK_NEAR(y, 230, 1e-3);
}

std::vector<uint8_t> MakeGradient(int w, int h)
{
    std::vector<uint8_t> img(static_cast<size_t>(w) * h * 4, 255);
    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            uint8_t *p = img.data() + (static_cast<size_t>(y) * w + x) * 4;
            p[0] = static_cast<uint8_t>(x * 255 / (w - 1));  // R crece con x
            p[1] = static_cast<uint8_t>(y * 255 / (h - 1));  // G crece con y
            p[2] = 77;
        }
    }
    return img;
}

void TestSamplingIdentityAndRotation()
{
    const int W = 64, H = 64;
    const std::vector<uint8_t> img = MakeGradient(W, H);
    std::vector<float> out(W * H * 3);

    // Identidad: el rectangulo completo sin rotar a 64x64 reproduce la imagen
    RotatedRect id;
    id.cx = 32; id.cy = 32; id.w = 64; id.h = 64; id.rotation = 0;
    RgbaRotatedRectToTensor(img.data(), W, H, W * 4, id, W, H, 0.0f, 1.0f, out.data());
    for (int y : {0, 10, 63}) {
        for (int x : {0, 20, 63}) {
            const float* px = out.data() + (static_cast<size_t>(y) * W + x) * 3;
            CHECK_NEAR(px[0], img[(static_cast<size_t>(y) * W + x) * 4], 0.51);
            CHECK_NEAR(px[1], img[(static_cast<size_t>(y) * W + x) * 4 + 1], 0.51);
            CHECK_NEAR(px[2], 77, 0.01);
        }
    }
    // Normalizacion: (v - mean) * invStd
    RgbaRotatedRectToTensor(img.data(), W, H, W * 4, id, W, H, 127.5f, 1.0f / 127.5f, out.data());
    CHECK_NEAR(out[2], (77 - 127.5) / 127.5, 1e-4);

    // 180 grados: dst(0,0) toma el pixel de la esquina inferior derecha
    RotatedRect r180 = id;
    r180.rotation = static_cast<float>(kPi);
    RgbaRotatedRectToTensor(img.data(), W, H, W * 4, r180, W, H, 0.0f, 1.0f, out.data());
    CHECK_NEAR(out[0], 255, 4.0);  // R de la derecha
    CHECK_NEAR(out[1], 255, 4.0);  // G de abajo

    // 90 grados: dst (borde derecho, centro) <- src (centro, borde inferior): G alto, R medio
    RotatedRect r90 = id;
    r90.rotation = static_cast<float>(kPi / 2);
    RgbaRotatedRectToTensor(img.data(), W, H, W * 4, r90, W, H, 0.0f, 1.0f, out.data());
    const float *right = out.data() + (static_cast<size_t>(H / 2) * W + (W - 1)) * 3;
    CHECK(right[1] > 240);
    CHECK_NEAR(right[0], 127, 10);

    // Fuera de la imagen = negro
    RotatedRect off = id;
    off.cx = 1000;
    RgbaRotatedRectToTensor(img.data(), W, H, W * 4, off, 8, 8, 0.0f, 1.0f, out.data());
    for (int i = 0; i < 8 * 8 * 3; ++i) CHECK_NEAR(out[i], 0.0, 1e-6);

    // Stride mayor que width*4 (relleno por fila)
    const int stride = W * 4 + 16;
    std::vector<uint8_t> padded(static_cast<size_t>(stride) * H, 0);
    for (int y = 0; y < H; ++y) {
        for (int x = 0; x < W * 4; ++x) padded[static_cast<size_t>(y) * stride + x] = img[static_cast<size_t>(y) * W * 4 + x];
    }
    std::vector<float> out2(W * H * 3);
    RgbaRotatedRectToTensor(img.data(), W, H, W * 4, id, W, H, 0.0f, 1.0f, out.data());
    RgbaRotatedRectToTensor(padded.data(), W, H, stride, id, W, H, 0.0f, 1.0f, out2.data());
    for (int i = 0; i < W * H * 3; ++i) CHECK_NEAR(out[i], out2[i], 1e-6);
}

void TestProjectLandmarks()
{
    std::vector<float> lm(kLandmarkCount * 3, 0.0f), out(kLandmarkCount * 3, 0.0f);
    lm[0] = 128; lm[1] = 128; lm[2] = 0;      // centro del recorte
    lm[3] = 0;   lm[4] = 0;   lm[5] = 25.6f;  // esquina superior izquierda, z = 0.1 * 256
    RotatedRect r;
    r.cx = 400; r.cy = 500; r.w = 200; r.h = 200; r.rotation = 0;
    ProjectLandmarksToImage(lm.data(), r, out.data());
    CHECK_NEAR(out[0], 400, 1e-3); CHECK_NEAR(out[1], 500, 1e-3);
    CHECK_NEAR(out[3], 300, 1e-3); CHECK_NEAR(out[4], 400, 1e-3);
    CHECK_NEAR(out[5], 0.1 * 200, 1e-3);  // z con la escala del ancho del ROI
    // Con rotacion la esquina superior izquierda gira alrededor del centro
    r.rotation = static_cast<float>(kPi);
    ProjectLandmarksToImage(lm.data(), r, out.data());
    CHECK_NEAR(out[3], 500, 1e-3); CHECK_NEAR(out[4], 600, 1e-3);
}

}  // namespace

int main()
{
    RUN(TestAnchors);
    RUN(TestDecodeSingle);
    RUN(TestDecodeNoFaceAndThreshold);
    RUN(TestWeightedNms);
    RUN(TestRoi);
    RUN(TestRotatedRectMapping);
    RUN(TestSamplingIdentityAndRotation);
    RUN(TestProjectLandmarks);
    TEST_MAIN_END();
}
