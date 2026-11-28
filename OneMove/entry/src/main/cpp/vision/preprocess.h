#ifndef MOTIONACCESS_VISION_PREPROCESS_H
#define MOTIONACCESS_VISION_PREPROCESS_H

#include <cstdint>

// C++ puro (sin dependencias de OpenHarmony) para poder probarlo en el PC.

namespace motionaccess {

// Rectangulo de origen en pixeles de la imagen. Puede salirse de la imagen (letterbox).
struct SrcRect {
    float x = 0;
    float y = 0;
    float w = 0;
    float h = 0;
};

// Rectangulo rotado en pixeles de la imagen: centro, tamano y rotacion en radianes.
// Convencion de MediaPipe (image_to_tensor_utils.cc): el eje x del recorte forma `rotation`
// con el eje x de la imagen, con y hacia abajo.
struct RotatedRect {
    float cx = 0;
    float cy = 0;
    float w = 0;
    float h = 0;
    float rotation = 0;
};

// Muestrea `rect` de una imagen RGBA8888 con interpolacion bilineal y lo escribe como tensor
// float NHWC (RGB, sin canal alfa) de dstW x dstH: out = (valor - mean) * invStd, valor en 0..255.
// Los pixeles fuera de la imagen cuentan como negro (valor 0).
// `strideBytes` es el tamano de fila en bytes (puede ser mayor que width*4).
void RgbaRectToTensor(const uint8_t *rgba, int width, int height, int strideBytes, const SrcRect &rect,
                      int dstW, int dstH, float mean, float invStd, float *out);

// Igual que RgbaRectToTensor pero con un rectangulo rotado, estirado a dstW x dstH (sin conservar
// la relacion de aspecto, como ImageToTensorCalculator con keep_aspect_ratio=false).
void RgbaRotatedRectToTensor(const uint8_t *rgba, int width, int height, int strideBytes, const RotatedRect &roi,
                             int dstW, int dstH, float mean, float invStd, float *out);

// Punto (u, v) del recorte, normalizado a [0,1], -> pixeles de la imagen original.
void RotatedRectNormToImage(const RotatedRect &roi, float u, float v, float *px, float *py);

}  // namespace motionaccess

#endif  // MOTIONACCESS_VISION_PREPROCESS_H
