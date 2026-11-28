#ifndef MOTIONACCESS_CALIBRATION_PROFILE_JSON_H
#define MOTIONACCESS_CALIBRATION_PROFILE_JSON_H

// CalibrationProfile v1 <-> parametros del motor (C++ puro). Formato del contrato:
// {"schemaVersion":1,"profileId":"...","gestures":[{"gesture":"HEAD_LEFT","enabled":true,"baseline":0,
//   "activationThreshold":15,"releaseThreshold":8,"holdMs":300,"cooldownMs":800}, ...]}
// Los nombres de gesto desconocidos se ignoran (la version 1 permite anadir gestos sin cambiar de version).

#include <string>

#include "gestures/gesture_tracker.h"

namespace motionaccess {

std::string ProfileToJson(const std::string &profileId, const GestureParams params[kGestureCount]);

// Rellena `params` solo para los gestos presentes en el JSON (el resto queda como estaba). Devuelve false si el
// JSON no es valido, la version no es 1 o algun valor esta fuera de rango/incoherente; en ese caso `params` y
// `profileId` no se modifican.
bool ProfileFromJson(const std::string &json, std::string *profileId, GestureParams params[kGestureCount]);

}  // namespace motionaccess

#endif  // MOTIONACCESS_CALIBRATION_PROFILE_JSON_H
