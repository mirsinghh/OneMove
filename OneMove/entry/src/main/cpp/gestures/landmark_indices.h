#ifndef MOTIONACCESS_GESTURES_LANDMARK_INDICES_H
#define MOTIONACCESS_GESTURES_LANDMARK_INDICES_H

// Indices de la malla de 478 puntos de MediaPipe Face Landmarker usados por los rasgos.
//
// Verificacion (2026-11-28):
//  - 33 y 263 (esquinas externas de los ojos): face_landmarks_detector_graph.cc los usa para la rotacion.
//  - Pertenencia de cada indice a su region (ojo, labios, ovalo facial, nariz): comprobada contra
//    mediapipe/python/solutions/face_mesh_connections.py (FACEMESH_RIGHT_EYE, LEFT_EYE, LIPS, FACE_OVAL, NOSE).
//  - Que par es "superior" e "inferior" (parpados, labios) NO lo da ese fichero: se comprueba con datos
//    reales en el dispositivo (el superior tiene menor y en una cara derecha).
//
// Convencion: "A" es el ojo cuya esquina externa es el 33 y "B" el de la 263. En un fotograma derecho y sin
// espejo, A queda a la IZQUIERDA de la imagen (para MediaPipe es el ojo derecho del sujeto). Los nombres
// siguen la geometria de la imagen, no la anatomia.

namespace motionaccess {
namespace lm {

constexpr int kEyeAOuter = 33;
constexpr int kEyeAInner = 133;
constexpr int kEyeAUpper1 = 160;  // cerca de la esquina externa
constexpr int kEyeALower1 = 144;
constexpr int kEyeAUpper2 = 158;  // cerca de la esquina interna
constexpr int kEyeALower2 = 153;

constexpr int kEyeBOuter = 263;
constexpr int kEyeBInner = 362;
constexpr int kEyeBUpper1 = 387;  // cerca de la esquina externa
constexpr int kEyeBLower1 = 373;
constexpr int kEyeBUpper2 = 385;  // cerca de la esquina interna
constexpr int kEyeBLower2 = 380;

constexpr int kInnerLipUpper = 13;
constexpr int kInnerLipLower = 14;
constexpr int kMouthCornerA = 78;   // lado del ojo A
constexpr int kMouthCornerB = 308;  // lado del ojo B

// Iris (puntos 468-477 de la malla de 478): el centro del iris de cada ojo. A = ojo de la esquina 33.
constexpr int kIrisA = 468;
constexpr int kIrisB = 473;

constexpr int kNoseTip = 1;
constexpr int kForehead = 10;   // parte alta de la frente (ovalo facial)
constexpr int kChin = 152;       // barbilla (ovalo facial)

constexpr int kFaceEdgeA = 234;  // borde del ovalo, lado A
constexpr int kFaceEdgeB = 454;  // borde del ovalo, lado B

}  // namespace lm
}  // namespace motionaccess

#endif  // MOTIONACCESS_GESTURES_LANDMARK_INDICES_H
