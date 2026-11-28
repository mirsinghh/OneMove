"""Compara las salidas del .ms (MindSpore Lite) con las del .tflite (LiteRT) para las mismas entradas.

Uso: python -I tools/model_conversion/compare_in_docker.py   (se ejecuta en el anfitrion)
Lee work/equiv/tflite/ y work/equiv/ms/, empareja por nombre de tensor y calcula:
  max|a-b|, media|a-b|, error relativo al rango de la referencia y similitud coseno.
"""
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
EQ = HERE / "work" / "equiv"

# Tolerancia indicativa (error maximo relativo al rango de la salida de referencia).
# No es una norma publicada: es un umbral de trabajo para detectar conversiones rotas.
REL_TOL = 1e-3


def main() -> int:
    bad = 0
    for ref in sorted((EQ / "tflite").glob("*.bin")):
        got = EQ / "ms" / ref.name
        if not got.exists():
            print(f"FALTA salida .ms para {ref.name}")
            bad += 1
            continue
        a = np.fromfile(ref, dtype=np.float32)
        b = np.fromfile(got, dtype=np.float32)
        if a.size != b.size:
            print(f"TAMANO DISTINTO {ref.name}: tflite {a.size} vs ms {b.size}")
            bad += 1
            continue
        d = np.abs(a - b)
        rng = float(a.max() - a.min()) or 1.0
        cos = float(np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-30))
        rel = float(d.max()) / rng
        flag = "ok " if rel <= REL_TOL else "MAL"
        if flag == "MAL":
            bad += 1
        print(f"{flag} {ref.name:62s} n={a.size:6d} max|d|={d.max():.3e} media|d|={d.mean():.3e} "
              f"rel_rango={rel:.2e} coseno={cos:.8f} rango_ref=[{a.min():.3g},{a.max():.3g}]")
    print("RESULTADO:", "todas dentro de tolerancia" if bad == 0 else f"{bad} salidas fuera de tolerancia o ausentes")
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
