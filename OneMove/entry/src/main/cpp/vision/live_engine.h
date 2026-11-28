#ifndef MOTIONACCESS_VISION_LIVE_ENGINE_H
#define MOTIONACCESS_VISION_LIVE_ENGINE_H

#include <cstddef>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

#include "gestures/face_features.h"
#include "rawfile/raw_file_manager.h"
#include "vision/face_pipeline.h"
#include "vision/ms_model.h"

// Prueba de VIDEO en vivo (grupo 1). Carga los dos modelos UNA vez y procesa un fotograma de camara
// por llamada: conversion a RGBA con rotacion/espejo -> detector -> ROI alineado -> landmarks -> rasgos.
// NO es la API final (processFrame del contrato): es el banco de pruebas para medir FPS y latencia.
// Con seguimiento: mientras los landmarks confirman el rostro, la region del fotograma siguiente sale de los
// landmarks del anterior y NO se ejecuta el detector (ahorra su tiempo). Si la presencia baja, se vuelve al
// detector en ese mismo fotograma. No se guarda ninguna imagen.

namespace motionaccess {

enum class FrameFormat : int {
    kYuv420 = 0,  // planos Y, U, V con strides y pixelStride propios (NV12/NV21 o planar)
    kRgba = 1,    // RGBA8888; el plano "Y" es el buffer y yRowStride el stride en bytes
};

struct Plane {
    const uint8_t *data = nullptr;
    size_t size = 0;
    int rowStride = 0;
    int pixelStride = 1;
};

struct LiveFrame {
    FrameFormat format = FrameFormat::kYuv420;
    Plane y, u, v;
    int width = 0;       // dimensiones del buffer de origen
    int height = 0;
    int rotation = 0;    // grados en sentido horario para dejar la imagen vertical: 0, 90, 180, 270
    bool mirror = false; // espejo horizontal tras rotar (vista selfie)
    bool swapUV = false; // intercambia U y V (NV21 frente a NV12)
    bool wantOverlay = true;  // false: no se construye la imagen con la malla (ahorra ~10 ms y una copia)
};

struct LiveResult {
    bool ok = false;           // false: error de entrada (ver status)
    bool faceFound = false;
    bool usedDetector = false;  // se ejecuto el detector en este fotograma (no habia seguimiento)
    bool lostTracking = false;  // el seguimiento por landmarks perdio la cara en este fotograma
    std::string status;
    double convertMs = 0, detectMs = 0, landmarkMs = 0, totalMs = 0;
    float faceScore = 0, presence = 0;
    FaceFeatures features;
    GestureFlags flags;
    std::vector<uint8_t> overlayRgba;  // imagen vertical reducida con la malla dibujada
    int overlayWidth = 0, overlayHeight = 0;
};

class LiveEngine {
public:
    bool Init(NativeResourceManager *mgr, std::string *error);
    // Alternativa sin rawfile: bytes de los dos .ms ya leidos (p. ej. desde el sandbox).
    bool InitFromBuffers(const std::vector<uint8_t> &detector, const std::vector<uint8_t> &landmarks,
                         std::string *error);
    // `mirror` de la trama se pasa tambien a ClassifyInstant (HEAD_LEFT/RIGHT desde el punto de vista del usuario).
    LiveResult Process(const LiveFrame &frame);
    // Olvida el seguimiento (la siguiente llamada vuelve a usar el detector). Hay que llamarlo si cambia la
    // orientacion/rotacion con la que se entregan los fotogramas.
    void ResetTracking() { tracking_ = false; }

private:
    // Detector de caras. false con res->ok == true = no hay rostro; false con res->ok == false = error.
    bool DetectFace(const uint8_t *rgba, int W, int H, int stride, const SrcRect &letterbox, RotatedRect *roi,
                    LiveResult *res, std::string *err);

    MsModel detector_, landmarks_;
    std::vector<Anchor> anchors_;
    std::vector<uint8_t> rgba_;  // fotograma vertical convertido
    int rgbaW_ = 0, rgbaH_ = 0;
    bool tracking_ = false;  // trackRoi_ es valida (sale de los landmarks del fotograma anterior)
    RotatedRect trackRoi_;
};

}  // namespace motionaccess

#endif  // MOTIONACCESS_VISION_LIVE_ENGINE_H
