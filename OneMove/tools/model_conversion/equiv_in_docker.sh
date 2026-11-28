#!/bin/bash
# Se ejecuta DENTRO de un contenedor Ubuntu 22.04 (ver compare_equivalence.ps1).
# /work = tools/model_conversion/work, /tools = tools/model_conversion, /models = rawfile/models (solo lectura).
set -eu
if ! command -v g++ >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq g++ >/dev/null
fi
RT=$(echo /work/ms_rt/mindspore-lite-*-linux-x64/runtime)
export LD_LIBRARY_PATH="$RT/lib:$RT/third_party/glog:${LD_LIBRARY_PATH:-}"
mkdir -p /work/equiv/ms /tmp/b
g++ -std=c++17 -O1 -Wall -Wextra -I"$RT" /tools/ms_run.cpp -L"$RT/lib" -lmindspore-lite -o /tmp/b/ms_run
for m in face_detector face_landmarks_detector; do
  for c in noise blob; do
    echo "== $m $c"
    /tmp/b/ms_run "/models/$m.ms" "/work/equiv/${m}_${c}.bin" "/work/equiv/ms/${m}_${c}"
  done
done
