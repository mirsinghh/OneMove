#ifndef MOTIONACCESS_VISION_STATIC_IMAGE_TEST_H
#define MOTIONACCESS_VISION_STATIC_IMAGE_TEST_H

#include <cstdint>
#include <string>
#include <vector>

#include "rawfile/raw_file_manager.h"

namespace motionaccess {

struct StaticImageResult {
    std::string report;
    int overlayWidth = 0;
    int overlayHeight = 0;
    std::vector<uint8_t> overlayRgba;  // imagen reducida (lado mayor 512) con ROI, caja y puntos; vacio si fallo
};

// Hito 2: UNA imagen real (RGBA8888) por el pipeline completo, como MediaPipe Face Landmarker:
//   detector (letterbox 128) -> anclajes + NMS ponderado -> ROI rotado por los ojos x1.5
//   -> recorte alineado 256x256 -> landmarks -> proyeccion a pixeles de la imagen original.
// No es el motor final (sin seguimiento, sin filtros, sin API para el grupo 2).
StaticImageResult RunStaticImageTest(NativeResourceManager *mgr, const uint8_t *rgba, int width, int height,
                                     int strideBytes);

}  // namespace motionaccess

#endif  // MOTIONACCESS_VISION_STATIC_IMAGE_TEST_H
