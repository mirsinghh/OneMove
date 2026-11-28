# the minimum version of CMake.
cmake_minimum_required(VERSION 3.5.0)
project(OneMove)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

include_directories(${NATIVERENDER_ROOT_PATH}
                    ${NATIVERENDER_ROOT_PATH}/include)

add_library(entry SHARED
    napi_init.cpp
    # Grupo 1 (vision): motor de inferencia con MindSpore Lite
    vision/ms_model.cpp
    vision/ms_selftest.cpp
    vision/preprocess.cpp
    vision/face_pipeline.cpp
    gestures/face_features.cpp
    vision/static_image_test.cpp
    vision/live_engine.cpp
    vision/live_napi.cpp
    gestures/gesture_tracker.cpp
    gestures/voluntary_model.cpp
    calibration/calibrator.cpp
    calibration/profile_json.cpp
    common/mini_json.cpp
    engine/gesture_engine.cpp
    engine/engine_host.cpp
    engine/engine_napi.cpp
    # Grupo 2 (camara): ImageReceiver nativo -> hilo de trabajo
    camera/frame_pipeline.cpp)

# El perfil debug de DevEco compila con -O0: la conversion de imagen y el preprocesado propios van ~3-5x mas
# lentos. Se fuerza -O2 tambien en debug (el flag del target va despues de los de CMAKE_CXX_FLAGS_DEBUG).
target_compile_options(entry PRIVATE -O2)

target_link_libraries(entry PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
    librawfile.z.so
    libmindspore_lite_ndk.so
    # Grupo 2 (camara)
    libimage_receiver.so
    libohimage.so
    libnative_buffer.so)
