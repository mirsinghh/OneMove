#!/bin/bash
# Se ejecuta DENTRO de un contenedor Linux (ver run_tests.ps1). /src = raiz del proyecto OneMove.
# Compila y ejecuta las pruebas en C++ puro (gestures/, vision/ sin dependencias de OpenHarmony).
set -eu
if ! command -v g++ >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq g++ >/dev/null
fi
g++ --version | head -1
CPP=/src/entry/src/main/cpp
OUT=/tmp/motionaccess_tests
mkdir -p "$OUT"
FLAGS="-std=c++17 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-sanitize-recover=undefined -I$CPP -I/src/tests"

build_run() {
  name="$1"; shift
  echo "== $name"
  g++ $FLAGS "$@" -o "$OUT/$name"
  "$OUT/$name"
}

build_run test_face_features /src/tests/gestures/test_face_features.cpp $CPP/gestures/face_features.cpp
build_run test_face_pipeline /src/tests/vision/test_face_pipeline.cpp $CPP/vision/face_pipeline.cpp $CPP/vision/preprocess.cpp
build_run test_gesture_tracker /src/tests/gestures/test_gesture_tracker.cpp $CPP/gestures/gesture_tracker.cpp $CPP/gestures/face_features.cpp $CPP/gestures/voluntary_model.cpp $CPP/common/mini_json.cpp
build_run test_voluntary /src/tests/gestures/test_voluntary.cpp $CPP/gestures/voluntary_model.cpp $CPP/gestures/gesture_tracker.cpp $CPP/gestures/face_features.cpp $CPP/common/mini_json.cpp
build_run test_calibration /src/tests/calibration/test_calibration.cpp $CPP/calibration/calibrator.cpp $CPP/calibration/profile_json.cpp $CPP/gestures/gesture_tracker.cpp $CPP/gestures/face_features.cpp $CPP/gestures/voluntary_model.cpp $CPP/common/mini_json.cpp
echo "TODAS LAS PRUEBAS OK"
