#include "engine/engine_host.h"

#include <memory>
#include <mutex>
#include <utility>

namespace motionaccess {
namespace {

std::mutex g_mtx;
std::unique_ptr<IGestureEngine> g_engine;

} // namespace

int32_t EngineHostInit(const std::vector<std::string> &modelPaths, EventSink onGesture, StatusSink onStatus,
                       std::string &name)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    if (g_engine) {
        g_engine->release();
        g_engine.reset();
    }
    std::unique_ptr<IGestureEngine> engine = CreateGestureEngine();
    EngineOptions options;
    options.modelPaths = modelPaths;
    const int32_t rc = engine->initialize(options, std::move(onGesture), std::move(onStatus));
    if (rc != kOk) {
        return rc;
    }
    name = engine->name();
    g_engine = std::move(engine);
    return kOk;
}

bool EngineHostProcessFrame(const FrameView &frame)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    if (!g_engine) {
        return false;
    }
    g_engine->processFrame(frame);
    return true;
}

bool EngineHostActive()
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine != nullptr;
}

int32_t EngineHostStartCalibration(const std::string &gesture)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine ? g_engine->startCalibration(gesture) : kErrNotInitialized;
}

CalibrationSampleResult EngineHostCaptureSample(int32_t windowMs)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine ? g_engine->captureCalibrationSample(windowMs) : CalibrationSampleResult();
}

std::string EngineHostFinishCalibration()
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine ? g_engine->finishCalibration() : std::string();
}

std::string EngineHostGetProfile()
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine ? g_engine->getCalibrationProfile() : std::string();
}

int32_t EngineHostSetProfile(const std::string &profileJson)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine ? g_engine->setCalibrationProfile(profileJson) : kErrNotInitialized;
}

int32_t EngineHostSetVoluntaryFilter(float minScore)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine ? g_engine->setVoluntaryFilter(minScore) : kErrNotInitialized;
}

int32_t EngineHostSetVoluntaryModel(const std::string &modelJson)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine ? g_engine->setVoluntaryModel(modelJson) : kErrNotInitialized;
}

std::string EngineHostDiagnostics()
{
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_engine ? g_engine->diagnosticsJson() : std::string("{}");
}

void EngineHostReset()
{
    std::lock_guard<std::mutex> lk(g_mtx);
    if (g_engine) {
        g_engine->reset();
    }
}

void EngineHostRelease()
{
    std::lock_guard<std::mutex> lk(g_mtx);
    if (g_engine) {
        g_engine->release();
        g_engine.reset();
    }
}

} // namespace motionaccess
