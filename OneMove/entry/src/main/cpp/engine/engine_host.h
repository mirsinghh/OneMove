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

void EngineHostRelease();

} // namespace motionaccess
