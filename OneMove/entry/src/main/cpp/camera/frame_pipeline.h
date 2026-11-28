// Camera frame pipeline: native ImageReceiver -> single-slot queue -> worker thread.
//
// Frame contract (to agree with group 1, see docs/integration-contract.md):
//   - Format: YUV 4:2:0 semi-planar (camera preview CAMERA_FORMAT_YUV_420_SP).
//     Only the Y (luma) plane is guaranteed to be read in v0.
//   - Size: the analysis preview profile chosen in ArkTS (landscape sensor orientation).
//   - rowStride may be > width: always index rows with rowStride.
//   - rotationDeg: camera sensor orientation (CameraDevice.cameraOrientation). Front camera
//     frames are NOT mirrored here; consumers must apply rotation/mirroring themselves.
//   - Memory: FrameView points into the camera buffer and is only valid during ProcessFrame().
//   - Back-pressure: if the worker is busy, new frames are DROPPED, never queued.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

namespace motionaccess {

struct FrameView {
    const uint8_t *data = nullptr; // start of the buffer (Y plane first)
    size_t size = 0;               // total buffer size in bytes
    int32_t width = 0;
    int32_t height = 0;
    int32_t rowStride = 0;
    int32_t rotationDeg = 0;
    int64_t timestampNs = 0;
};

struct FrameStats {
    uint64_t received = 0;
    uint64_t processed = 0;
    uint64_t dropped = 0;
    uint64_t errors = 0;
    int32_t width = 0;
    int32_t height = 0;
    int32_t rowStride = 0;
    int32_t rotationDeg = 0;
    double processedFps = 0.0;
    double meanLuma = 0.0;      // placeholder "engine" output
    double lastProcessMs = 0.0; // time spent in ProcessFrame
    bool running = false;
};

// Creates the receiver and the worker thread. Returns the receiving surface id
// (decimal string) to be used with CameraManager.createPreviewOutput, or "" on error.
std::string StartFramePipeline(int32_t width, int32_t height, int32_t rotationDeg, std::string &error);

// Unregisters the callback, stops the worker and releases the receiver. Idempotent.
void StopFramePipeline();

FrameStats GetFrameStats();

} // namespace motionaccess
