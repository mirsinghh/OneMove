#ifndef MOTIONACCESS_GESTURES_VOLUNTARY_MODEL_H
#define MOTIONACCESS_GESTURES_VOLUNTARY_MODEL_H

// Clasificador "voluntario / involuntario" (C++ puro). Cada evento de gesto confirmado recibe una puntuacion
// 0..1 = probabilidad estimada de que sea un gesto DELIBERADO (una orden) y no un movimiento natural (hablar,
// masticar, bostezar, mirar alrededor, un temblor, el sueno...).
//
// Es una regresion logistica sobre 4 rasgos temporales de la ventana del gesto:
//   0 excess        cuanto supera el umbral de activacion (0..1): un gesto deliberado suele ser claro
//   1 instability   desviacion tipica de la senal durante la ventana / amplitud del gesto (0..1): una orden se
//                   MANTIENE estable; un movimiento natural oscila
//   2 recentOnsets  veces que ese gesto empezo en los 3 s previos / 4 (0..1): hablar o masticar repiten la
//                   misma apertura; una orden es un acto aislado
//   3 otherMotion   movimiento de las OTRAS senales durante la ventana (0..1): una orden se hace con el
//                   resto de la cara quieto; hablar o reir mueven varias cosas a la vez
//
// IMPORTANTE: los pesos por defecto son PROVISIONALES, fijados a mano a partir de como se comportan estos rasgos,
// NO entrenados con datos reales de personas con discapacidad motriz. El modelo esta preparado para
// sustituirlos (VoluntaryModelFromJson) cuando haya datos etiquetados; entre tanto, el filtro es conservador y
// configurable por perfil (apagado / normal / estricto) porque un temblor o un movimiento debil pero
// deliberado no debe descartarse.

#include <string>

namespace motionaccess {

constexpr int kVoluntaryFeatureCount = 4;

struct VoluntaryFeatures {
    float v[kVoluntaryFeatureCount] = {0, 0, 0, 0};
    // Solo diagnostico (no entra en la puntuacion): indice del Gesture cuya senal mas se movio (rasgo otherMotion), -1 si ninguna.
    int worstSignal = -1;
};

struct VoluntaryModel {
    float w[kVoluntaryFeatureCount] = {2.5f, -4.0f, -1.5f, -4.0f};
    float bias = 0.5f;
};

// sigmoid(bias + w . v), en 0..1.
float VoluntaryScore(const VoluntaryModel &m, const VoluntaryFeatures &f);

// {"schemaVersion":1,"weights":[w0,w1,w2,w3],"bias":b}
std::string VoluntaryModelToJson(const VoluntaryModel &m);

// false (y `out` sin cambios) si el JSON no es valido, la version no es 1, faltan los 4 pesos o hay valores no
// finitos / fuera de [-20, 20].
bool VoluntaryModelFromJson(const std::string &json, VoluntaryModel *out);

}  // namespace motionaccess

#endif  // MOTIONACCESS_GESTURES_VOLUNTARY_MODEL_H
