"""Genera entradas SINTETICAS deterministas (sin datos biometricos) para comparar .ms y .tflite.

Uso: python -I tools/model_conversion/make_inputs.py
Escribe work/equiv/<modelo>_<caso>.bin (float32, NHWC) con los MISMOS bytes para ambos runtimes.
Casos: "noise" (ruido por hash entero) y "blob" (elipse suave tipo cara sobre un degradado).
"""
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
OUT = HERE / "work" / "equiv"

# modelo -> (lado, media, inverso de la desviacion), como el preprocesado real
MODELS = {
    "face_detector": (128, 127.5, 1.0 / 127.5),
    "face_landmarks_detector": (256, 0.0, 1.0 / 255.0),
}


def noise(side: int) -> np.ndarray:
    n = side * side * 3
    i = np.arange(n, dtype=np.uint64)
    h = (i * np.uint64(2654435761)) & np.uint64(0xFFFFFFFF)
    return ((h >> np.uint64(24)) & np.uint64(0xFF)).astype(np.float32).reshape(side, side, 3)


def blob(side: int) -> np.ndarray:
    y, x = np.mgrid[0:side, 0:side].astype(np.float32)
    c = (side - 1) / 2.0
    d = ((x - c) / (0.28 * side)) ** 2 + ((y - c * 1.05) / (0.36 * side)) ** 2
    face = np.exp(-d)
    img = np.empty((side, side, 3), np.float32)
    img[..., 0] = 90 + 130 * face
    img[..., 1] = 70 + 110 * face + 30 * (x / side)
    img[..., 2] = 60 + 90 * face + 40 * (y / side)
    # "ojos" y "boca" oscuros
    for (ex, ey, r) in [(c - 0.12 * side, c - 0.08 * side, 0.03 * side),
                        (c + 0.12 * side, c - 0.08 * side, 0.03 * side),
                        (c, c + 0.18 * side, 0.05 * side)]:
        m = ((x - ex) ** 2 + (y - ey) ** 2) < r * r
        img[m] *= 0.25
    return np.clip(img, 0, 255).astype(np.float32)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (side, mean, inv) in MODELS.items():
        for case, fn in (("noise", noise), ("blob", blob)):
            t = ((fn(side) - np.float32(mean)) * np.float32(inv)).astype(np.float32)[None, ...]
            path = OUT / f"{name}_{case}.bin"
            path.write_bytes(t.tobytes())
            print(path.name, t.shape, float(t.min()), float(t.max()))


if __name__ == "__main__":
    main()
