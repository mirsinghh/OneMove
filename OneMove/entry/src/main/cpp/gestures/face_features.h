#ifndef MOTIONACCESS_GESTURES_FACE_FEATURES_H
#define MOTIONACCESS_GESTURES_FACE_FEATURES_H

// C++ puro (sin dependencias de OpenHarmony): rasgos geometricos de un rostro a partir de la malla de
// 478 puntos y reglas instantaneas por fotograma. No hay filtros temporales ni calibracion todavia
// (hito 4): los umbrales por defecto son PROVISIONALES.

namespace motionaccess {

constexpr int kMeshLandmarkCount = 478;

struct FaceFeatures {
    bool valid = false;
    float eyeDistance = 0;  // distancia entre esquinas externas (33-263), en las unidades de entrada
    float rollDeg = 0;      // inclinacion de la linea de los ojos; + = sentido horario en la imagen
    float yawRatio = 0;     // posicion de la nariz entre los bordes de la cara, en [-1,1]; + = hacia la derecha de la imagen
    float yawDeg = 0;       // asin(yawRatio): estimacion APROXIMADA del giro lateral; + = nariz hacia la derecha de la imagen
    float earA = 0;         // apertura del ojo A (33), ~0.3 abierto y ~0.1 o menos cerrado (por comprobar con datos reales)
    float earB = 0;         // apertura del ojo B (263)
    float mar = 0;          // apertura de la boca: labios internos 13-14 sobre ancho 78-308
    // Inclinacion arriba/abajo estimada con la profundidad (z) de la frente (10) y la barbilla (152) sobre su
    // separacion en el eje vertical de la cara: + = mirando hacia ARRIBA, - = hacia abajo. APROXIMADA y con un
    // desfase propio de cada persona y de como sujeta el telefono: por eso HEAD_UP/DOWN requieren calibracion.
    float pitchDeg = 0;
    // Mirada respecto a la cabeza (posicion del iris entre las esquinas del ojo, media de los dos ojos, en
    // semianchos de ojo): gazeH + = el iris se desplaza hacia la derecha de la IMAGEN; gazeV + = hacia abajo.
    // No depende del giro de la cabeza. Valores tipicos: reposo ~0, mirando de lado ~+-0.3..0.5.
    float gazeH = 0;
    float gazeV = 0;
};

// `lm`: kMeshLandmarkCount puntos (x, y, z) consecutivos en pixeles de la imagen (la z no se usa todavia).
// Devuelve false (y valid=false) si faltan datos, hay valores no finitos o la geometria es degenerada
// (ojos coincidentes, bordes de cara invertidos o demasiado juntos).
bool ComputeFaceFeatures(const float *lm, FaceFeatures *out);

struct GestureThresholds {
    float mouthOpenMar = 0.30f;     // PROVISIONAL
    float headYawDeg = 15.0f;       // PROVISIONAL
    float eyesClosedEar = 0.18f;    // PROVISIONAL
    float minEyeDistance = 20.0f;   // por debajo, el rostro es demasiado pequeno para fiarse
};

struct GestureFlags {
    bool valid = false;  // false: no se puede evaluar (rostro invalido o muy pequeno); el resto es false
    bool headLeft = false;
    bool headRight = false;
    bool mouthOpen = false;
    bool eyesClosed = false;  // instantaneo; el parpadeo natural se filtra en el hito 4 (duracion minima)
};

// `imageMirrored`: true si el fotograma esta en espejo (vista previa de camara frontal). HEAD_LEFT/RIGHT
// se definen desde el punto de vista del USUARIO:
//   sin espejo: la nariz hacia la derecha de la imagen = el usuario gira a SU izquierda (HEAD_LEFT)
//   con espejo: la nariz hacia la derecha de la imagen = el usuario gira a SU derecha (HEAD_RIGHT)
// (los indices de la malla siguen la geometria de la imagen, no la anatomia).
GestureFlags ClassifyInstant(const FaceFeatures &f, const GestureThresholds &t, bool imageMirrored);

}  // namespace motionaccess

#endif  // MOTIONACCESS_GESTURES_FACE_FEATURES_H
