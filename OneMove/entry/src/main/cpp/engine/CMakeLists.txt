# Motor real del grupo 1: libreria estatica `gesture_engine` (contrato: docs/integration-contract.md del grupo 2).
# Se activa desde el CMakeLists de la app con -DMOTION_REAL_ENGINE=ON y add_subdirectory(engine).
# Las fuentes de vision/, gestures/, calibration/ y common/ viven en ../ (C++ puro salvo vision/ms_model y live_engine).
set(CPP_ROOT ${CMAKE_CURRENT_SOURCE_DIR}/..)

add_library(gesture_engine STATIC
    gesture_engine.cpp
    ${CPP_ROOT}/vision/ms_model.cpp
    ${CPP_ROOT}/vision/ms_selftest.cpp
    ${CPP_ROOT}/vision/preprocess.cpp
    ${CPP_ROOT}/vision/face_pipeline.cpp
    ${CPP_ROOT}/vision/live_engine.cpp
    ${CPP_ROOT}/gestures/face_features.cpp
    ${CPP_ROOT}/gestures/gesture_tracker.cpp
    ${CPP_ROOT}/gestures/voluntary_model.cpp
    ${CPP_ROOT}/calibration/calibrator.cpp
    ${CPP_ROOT}/calibration/profile_json.cpp
    ${CPP_ROOT}/common/mini_json.cpp)

target_include_directories(gesture_engine PUBLIC ${CPP_ROOT})
target_link_libraries(gesture_engine PUBLIC
    libhilog_ndk.z.so
    librawfile.z.so
    libmindspore_lite_ndk.so)
