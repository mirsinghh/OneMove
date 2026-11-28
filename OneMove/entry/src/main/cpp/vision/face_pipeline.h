#ifndef MOTIONACCESS_VISION_FACE_PIPELINE_H
#define MOTIONACCESS_VISION_FACE_PIPELINE_H

#include <vector>

#include "vision/preprocess.h"

// Geometria del pipeline de MediaPipe Face Landmarker (BlazeFace short range + malla de 478 puntos).
// C++ puro, sin dependencias de OpenHarmony ni de MindSpore: se puede probar en el PC.
// Los parametros se copiaron de las fuentes oficiales de MediaPipe (face_detector_graph.cc,
// ssd_anchors_calculator.cc, tensors_to_detections_calculator.cc, non_max_suppression_calculator.cc,
// detections_to_rects_calculator.cc, rect_transformation_calculator.cc, image_to_tensor_utils.cc).

namespace motionaccess {

constexpr int kDetectorInput = 128;     // entrada del detector (128x128)
constexpr int kDetectorAnchors = 896;
constexpr int kLandmarkInput = 256;     // entrada del modelo de landmarks (256x256)
constexpr int kLandmarkCount = 478;

struct Anchor {
    float cx = 0;  // normalizado a [0,1]
    float cy = 0;
};

// 896 anclajes (strides 8,16,16,16; 2 por celda en el primer nivel, 6 por celda en el segundo).
// fixed_anchor_size=true: w=h=1, solo cuentan los centros.
std::vector<Anchor> GenerateFaceAnchors();

struct FaceDetection {
    float score = 0;
    // Caja y puntos clave normalizados al cuadrado de entrada del detector (0..1).
    float xmin = 0, ymin = 0, xmax = 0, ymax = 0;
    float kp[6][2] = {};  // 0 y 1 = ojos
};

// Decodifica regressors [896,16] y classificators [896] y aplica NMS ponderado.
// Devuelve false si ningun anclaje supera minScore. `out` es la deteccion de mayor puntuacion.
bool DecodeBestFace(const float *regressors, const float *logits, const std::vector<Anchor> &anchors,
                    float minScore, float iouThreshold, FaceDetection *out);

// ROI de la cara en pixeles de la imagen original, a partir de la deteccion.
// `letterbox` es el cuadrado (en pixeles) que se envio al detector.
// Rotacion: de ojo 0 a ojo 1 hasta quedar horizontal; tamano de la caja x scale (1.5).
RotatedRect FaceRoiFromDetection(const FaceDetection &det, const SrcRect &letterbox, float scale);

// Landmarks del modelo (x,y en pixeles del tensor 256x256, z en la misma escala) -> pixeles de la
// imagen original. `lm` y `out` tienen kLandmarkCount*3 floats.
void ProjectLandmarksToImage(const float *lm, const RotatedRect &roi, float *out);

}  // namespace motionaccess

#endif  // MOTIONACCESS_VISION_FACE_PIPELINE_H
