# the minimum version of CMake.
cmake_minimum_required(VERSION 3.5.0)
project(OneMove)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

include_directories(${NATIVERENDER_ROOT_PATH}
                    ${NATIVERENDER_ROOT_PATH}/include)

# Grupo 1 (vision): motor de inferencia con MindSpore Lite
add_library(entry SHARED
    napi_init.cpp
    vision/ms_model.cpp
    vision/ms_selftest.cpp
    vision/preprocess.cpp
    vision/face_pipeline.cpp
    gestures/face_features.cpp
    vision/static_image_test.cpp
    vision/live_engine.cpp
    vision/live_napi.cpp
    gestures/gesture_tracker.cpp
    calibration/calibrator.cpp
    calibration/profile_json.cpp
    common/mini_json.cpp
    engine/gesture_engine.cpp)

target_link_libraries(entry PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
    librawfile.z.so
    libmindspore_lite_ndk.so)
