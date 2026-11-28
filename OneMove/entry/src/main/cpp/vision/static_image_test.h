#ifndef MOTIONACCESS_VISION_STATIC_IMAGE_TEST_H
#define MOTIONACCESS_VISION_STATIC_IMAGE_TEST_H

#include <cstdint>
#include <string>
#include <vector>

#include "rawfile/raw_file_manager.h"

namespace motionaccess {

struct StaticImageResult {
    std::string report;
    int overlaySize = 256;               // lado del recorte de landmarks
    std::vector<uint8_t> overlayRgba;    // recorte 256x256 con los 478 puntos dibujados (vacio si fallo)
};

// Hito 1: pasa UNA imagen real (RGBA8888) por los dos modelos .ms en el dispositivo.
//  - detector: letterbox cuadrado -> 128x128 (solo informa de puntuaciones, sin decodificar cajas)
//  - landmarks: recorte cuadrado CENTRAL -> 256x256 (asume rostro centrado; sin detector todavia)
// No es el motor final: no hay anclajes, ni alineacion, ni transformacion al frame.
StaticImageResult RunStaticImageTest(NativeResourceManager *mgr, const uint8_t *rgba, int width, int height,
                                     int strideBytes);

}  // namespace motionaccess

#endif  // MOTIONACCESS_VISION_STATIC_IMAGE_TEST_H
