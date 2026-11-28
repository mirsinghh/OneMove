// Holds the single IGestureEngine instance shared by the camera pipeline (group 2) and the N-API
// bridge. It serialises every engine call with one mutex, as engine_api.h requires.
#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include "engine_api.h"

namespace motionaccess {

// Creates the real engine and loads the models (absolute sandbox paths). Returns ResultCode.
// Replaces any engine already running.
int32_t EngineHostInit(const std::vector<std::string> &modelPaths, EventSink onGesture, StatusSink onStatus,
                       std::string &name);

// Runs one frame through the engine. Returns false when no engine is initialised, so the caller
// can fall back to its placeholder. Called from the pipeline worker thread only.
bool EngineHostProcessFrame(const FrameView &frame);

bool EngineHostActive();

// Calibration and profile (thin, locked wrappers over IGestureEngine). They return kErrNotInitialized,
// an empty result or "" when no engine is running.
int32_t EngineHostStartCalibration(const std::string &gesture); // "REST" or a gesture name
CalibrationSampleResult EngineHostCaptureSample(int32_t windowMs = 0);
std::string EngineHostFinishCalibration(); // CalibrationProfile JSON, "" on error
std::string EngineHostGetProfile();
int32_t EngineHostSetProfile(const std::string &profileJson);
void EngineHostReset(); // cancels any calibration session and clears tracker state
int32_t EngineHostSetVoluntaryFilter(float minScore);
int32_t EngineHostSetVoluntaryModel(const std::string &modelJson);
std::string EngineHostDiagnostics(); // live engine snapshot as JSON ("{}" when no engine is running)

void EngineHostRelease();

} // namespace motionaccess
