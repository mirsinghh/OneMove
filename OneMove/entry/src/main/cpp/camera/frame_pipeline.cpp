#include "frame_pipeline.h"

#include "engine/engine_host.h"

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <mutex>
#include <thread>
#include <vector>

#include <hilog/log.h>
#include <multimedia/image_framework/image/image_native.h>
#include <multimedia/image_framework/image/image_receiver_native.h>
#include <native_buffer/native_buffer.h>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x4D41
#define LOG_TAG "OneMoveFrames"

namespace motionaccess {
namespace {

using Clock = std::chrono::steady_clock;

struct Pipeline {
    OH_ImageReceiverNative *receiver = nullptr;
    int32_t rotationDeg = 0;

    std::thread worker;
    std::mutex mtx;
    std::condition_variable cv;
    OH_ImageNative *pending = nullptr; // single slot, owned by the pipeline
    bool busy = false;                 // worker is processing a frame
    bool stopping = false;

    std::atomic<int> callbacksInFlight{0}; // guards against Stop() racing an in-flight callback
    std::atomic<uint64_t> received{0};
    std::atomic<uint64_t> processed{0};
    std::atomic<uint64_t> dropped{0};
    std::atomic<uint64_t> errors{0};

    std::mutex statsMtx;
    FrameStats last; // geometry + engine output of the last processed frame
    Clock::time_point fpsWindowStart = Clock::now();
    uint64_t fpsWindowCount = 0;
};

std::mutex g_lifecycleMtx;
Pipeline *g_pipeline = nullptr;

// Placeholder for group 1's engine: mean luma over a subsampled grid of the Y plane.
double ProcessFrame(const FrameView &f)
{
    constexpr int kStep = 8;
    uint64_t sum = 0;
    uint64_t n = 0;
    for (int32_t y = 0; y < f.height; y += kStep) {
        const uint8_t *row = f.data + static_cast<size_t>(y) * f.rowStride;
        if (static_cast<size_t>(y) * f.rowStride + f.width > f.size) {
            break;
        }
        for (int32_t x = 0; x < f.width; x += kStep) {
            sum += row[x];
            ++n;
        }
    }
    return n > 0 ? static_cast<double>(sum) / n : 0.0;
}

void HandleImage(Pipeline &p, OH_ImageNative *image)
{
    Image_Size size{0, 0};
    if (OH_ImageNative_GetImageSize(image, &size) != IMAGE_SUCCESS) {
        p.errors++;
        return;
    }
    // Two-call pattern: the first call only reports the count; the caller owns the array.
    size_t typeCount = 0;
    if (OH_ImageNative_GetComponentTypes(image, nullptr, &typeCount) != IMAGE_SUCCESS || typeCount == 0) {
        p.errors++;
        return;
    }
    std::vector<uint32_t> typeStorage(typeCount);
    uint32_t *types = typeStorage.data();
    if (OH_ImageNative_GetComponentTypes(image, &types, &typeCount) != IMAGE_SUCCESS || typeCount == 0) {
        p.errors++;
        return;
    }
    const uint32_t component = types[0];

    OH_NativeBuffer *buffer = nullptr;
    size_t bufferSize = 0;
    int32_t rowStride = 0;
    int64_t timestampNs = 0;
    if (OH_ImageNative_GetByteBuffer(image, component, &buffer) != IMAGE_SUCCESS ||
        OH_ImageNative_GetBufferSize(image, component, &bufferSize) != IMAGE_SUCCESS ||
        OH_ImageNative_GetRowStride(image, component, &rowStride) != IMAGE_SUCCESS || buffer == nullptr) {
        p.errors++;
        return;
    }
    OH_ImageNative_GetTimestamp(image, &timestampNs);

    void *addr = nullptr;
    if (OH_NativeBuffer_Map(buffer, &addr) != 0 || addr == nullptr) {
        p.errors++;
        return;
    }

    FrameView view;
    view.data = static_cast<const uint8_t *>(addr);
    view.size = bufferSize;
    view.width = static_cast<int32_t>(size.width);
    view.height = static_cast<int32_t>(size.height);
    view.rowStride = rowStride > 0 ? rowStride : view.width;
    view.rotationDeg = p.rotationDeg;
    view.format = PixelFormat::NV21;
    view.mirrored = true; // front camera: the buffer is not mirrored, the engine decides (contract §2)
    view.timestampMs = timestampNs / 1000000;

    const auto t0 = Clock::now();
    // Real engine (group 1) when initialised; otherwise the luma placeholder keeps the diagnostics alive.
    const double luma = EngineHostProcessFrame(view) ? 0.0 : ProcessFrame(view);
    const double ms = std::chrono::duration<double, std::milli>(Clock::now() - t0).count();
    OH_NativeBuffer_Unmap(buffer);

    p.processed++;
    std::lock_guard<std::mutex> lk(p.statsMtx);
    p.last.width = view.width;
    p.last.height = view.height;
    p.last.rowStride = view.rowStride;
    p.last.meanLuma = luma;
    p.last.lastProcessMs = ms;
    p.fpsWindowCount++;
    const double windowSec = std::chrono::duration<double>(Clock::now() - p.fpsWindowStart).count();
    if (windowSec >= 1.0) {
        p.last.processedFps = p.fpsWindowCount / windowSec;
        p.fpsWindowCount = 0;
        p.fpsWindowStart = Clock::now();
    }
}

void WorkerLoop(Pipeline *p)
{
    for (;;) {
        OH_ImageNative *image = nullptr;
        {
            std::unique_lock<std::mutex> lk(p->mtx);
            p->cv.wait(lk, [p] { return p->stopping || p->pending != nullptr; });
            if (p->stopping) {
                return;
            }
            image = p->pending;
            p->pending = nullptr;
            p->busy = true;
        }
        HandleImage(*p, image);
        OH_ImageNative_Release(image);
        {
            std::lock_guard<std::mutex> lk(p->mtx);
            p->busy = false;
        }
    }
}

// Called on the image framework's thread, never on the UI thread.
void OnImageArrive(OH_ImageReceiverNative *receiver, void *userData)
{
    auto *p = static_cast<Pipeline *>(userData);
    p->callbacksInFlight++;
    struct InFlightGuard {
        Pipeline *p;
        ~InFlightGuard() { p->callbacksInFlight--; }
    } guard{p};

    OH_ImageNative *image = nullptr;
    if (OH_ImageReceiverNative_ReadNextImage(receiver, &image) != IMAGE_SUCCESS || image == nullptr) {
        p->errors++;
        return;
    }
    p->received++;

    OH_ImageNative *toDrop = nullptr;
    {
        std::lock_guard<std::mutex> lk(p->mtx);
        if (p->stopping) {
            toDrop = image;
        } else if (p->busy || p->pending != nullptr) {
            // Engine busy: keep only the newest frame, drop the older one.
            toDrop = p->pending;
            p->pending = image;
            if (toDrop != nullptr) {
                p->dropped++;
            }
        } else {
            p->pending = image;
        }
    }
    if (toDrop != nullptr) {
        OH_ImageNative_Release(toDrop);
    }
    p->cv.notify_one();
}

} // namespace

std::string StartFramePipeline(int32_t width, int32_t height, int32_t rotationDeg, std::string &error)
{
    std::lock_guard<std::mutex> lifecycle(g_lifecycleMtx);
    if (g_pipeline != nullptr) {
        error = "frame pipeline already running";
        return "";
    }
    if (width <= 0 || height <= 0) {
        error = "invalid frame size";
        return "";
    }

    OH_ImageReceiverOptions *options = nullptr;
    if (OH_ImageReceiverOptions_Create(&options) != IMAGE_SUCCESS) {
        error = "OH_ImageReceiverOptions_Create failed";
        return "";
    }
    Image_Size size{static_cast<uint32_t>(width), static_cast<uint32_t>(height)};
    OH_ImageReceiverOptions_SetSize(options, size);
    OH_ImageReceiverOptions_SetCapacity(options, 4);

    auto *p = new Pipeline();
    p->rotationDeg = rotationDeg;
    Image_ErrorCode rc = OH_ImageReceiverNative_Create(options, &p->receiver);
    OH_ImageReceiverOptions_Release(options);
    if (rc != IMAGE_SUCCESS || p->receiver == nullptr) {
        error = "OH_ImageReceiverNative_Create failed: " + std::to_string(static_cast<int>(rc));
        delete p;
        return "";
    }

    uint64_t surfaceId = 0;
    rc = OH_ImageReceiverNative_GetReceivingSurfaceId(p->receiver, &surfaceId);
    if (rc != IMAGE_SUCCESS) {
        error = "GetReceivingSurfaceId failed: " + std::to_string(static_cast<int>(rc));
        OH_ImageReceiverNative_Release(p->receiver);
        delete p;
        return "";
    }

    p->worker = std::thread(WorkerLoop, p);
    rc = OH_ImageReceiverNative_OnImageArrive(p->receiver, OnImageArrive, p);
    if (rc != IMAGE_SUCCESS) {
        error = "OnImageArrive failed: " + std::to_string(static_cast<int>(rc));
        {
            std::lock_guard<std::mutex> lk(p->mtx);
            p->stopping = true;
        }
        p->cv.notify_all();
        p->worker.join();
        OH_ImageReceiverNative_Release(p->receiver);
        delete p;
        return "";
    }

    {
        std::lock_guard<std::mutex> lk(p->statsMtx);
        p->last.rotationDeg = rotationDeg;
        p->last.width = width;
        p->last.height = height;
    }
    g_pipeline = p;
    OH_LOG_INFO(LOG_APP, "frame pipeline started %{public}dx%{public}d rot=%{public}d", width, height, rotationDeg);
    return std::to_string(surfaceId);
}

void StopFramePipeline()
{
    std::lock_guard<std::mutex> lifecycle(g_lifecycleMtx);
    Pipeline *p = g_pipeline;
    if (p == nullptr) {
        return;
    }
    g_pipeline = nullptr;

    OH_ImageReceiverNative_OffImageArrive(p->receiver, OnImageArrive);
    {
        std::lock_guard<std::mutex> lk(p->mtx);
        p->stopping = true;
    }
    p->cv.notify_all();
    if (p->worker.joinable()) {
        p->worker.join();
    }
    // No new callbacks after OffImageArrive; wait for any that were already running.
    while (p->callbacksInFlight.load() > 0) {
        std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }
    if (p->pending != nullptr) {
        OH_ImageNative_Release(p->pending);
        p->pending = nullptr;
    }
    OH_ImageReceiverNative_Release(p->receiver);
    OH_LOG_INFO(LOG_APP, "frame pipeline stopped: received=%{public}llu processed=%{public}llu dropped=%{public}llu",
                static_cast<unsigned long long>(p->received.load()),
                static_cast<unsigned long long>(p->processed.load()),
                static_cast<unsigned long long>(p->dropped.load()));
    delete p;
}

FrameStats GetFrameStats()
{
    std::lock_guard<std::mutex> lifecycle(g_lifecycleMtx);
    FrameStats s;
    Pipeline *p = g_pipeline;
    if (p == nullptr) {
        return s;
    }
    {
        std::lock_guard<std::mutex> lk(p->statsMtx);
        s = p->last;
    }
    s.received = p->received.load();
    s.processed = p->processed.load();
    s.dropped = p->dropped.load();
    s.errors = p->errors.load();
    s.rotationDeg = p->rotationDeg;
    s.running = true;
    return s;
}

} // namespace motionaccess
