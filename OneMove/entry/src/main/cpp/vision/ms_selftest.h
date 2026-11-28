#ifndef MOTIONACCESS_VISION_MS_SELFTEST_H
#define MOTIONACCESS_VISION_MS_SELFTEST_H

#include <cstdint>
#include <string>
#include <vector>

#include "rawfile/raw_file_manager.h"

namespace motionaccess {

// Lee un fichero de rawfile completo. Devuelve false y rellena `err` si falla.
bool ReadRawFile(NativeResourceManager *mgr, const std::string &path, std::vector<uint8_t> *out, std::string *err);

// Carga `rawfilePath` (p. ej. "models/face_detector.ms") desde rawfile, lo construye con
// MindSpore Lite, lo ejecuta con una entrada sintetica y devuelve un informe de texto
// (tensores, tiempos, estadisticas de salida). Es una prueba de entorno, no el motor final.
std::string RunModelSelfTest(NativeResourceManager *mgr, const std::string &rawfilePath);

}  // namespace motionaccess

#endif  // MOTIONACCESS_VISION_MS_SELFTEST_H
