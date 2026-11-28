"""Ejecuta un .tflite con una entrada .bin (float32) y vuelca las salidas como <prefijo>.<nombre>.bin.

Uso: python -I tools/model_conversion/tflite_ref.py <modelo.tflite> <entrada.bin> <prefijo_salida>
Requiere ai-edge-litert (instalado en work/venv por compare_equivalence.ps1).
"""
import sys

import numpy as np
from ai_edge_litert.interpreter import Interpreter


def main() -> int:
    model, inbin, prefix = sys.argv[1:4]
    it = Interpreter(model_path=model)
    inp = it.get_input_details()[0]
    data = np.fromfile(inbin, dtype=np.float32)
    shape = list(inp["shape"])
    if any(d <= 0 for d in shape) or int(np.prod(shape)) != data.size:
        # batch dinamico (-1): se fija con el tamano de la entrada
        side = int(round((data.size / 3) ** 0.5))
        shape = [1, side, side, 3]
        it.resize_tensor_input(inp["index"], shape)
    it.allocate_tensors()
    it.set_tensor(inp["index"], data.reshape(shape))
    it.invoke()
    for o in it.get_output_details():
        arr = it.get_tensor(o["index"]).astype(np.float32)
        print("OUT", o["name"], list(arr.shape))
        arr.tofile(f"{prefix}.{o['name']}.bin")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
