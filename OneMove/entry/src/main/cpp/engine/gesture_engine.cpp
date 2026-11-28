// Motor REAL del grupo 1 tras el contrato IGestureEngine (engine_api.h, version 1):
//   FrameView (NV21/NV12/RGBA) -> LiveEngine (conversion, detector, landmarks, rasgos) -> GestureTracker
//   (EMA, histeresis, holdMs, cooldown, calidad) -> GestureEventNative.  Calibracion: Calibrator.
// Concurrencia: el puente (grupo 2) serializa todas las llamadas con un mutex y llama a processFrame siempre desde
// el mismo hilo; este fichero no usa hilos propios. Sin almacenamiento de imagenes.

#include <cstdio>
#include <fstream>
#include <memory>
#include <string>
#include <vector>

#include "calibration/calibrator.h"
#include "calibration/profile_json.h"
#include "engine_api.h"
#include "gestures/gesture_tracker.h"
#include "gestures/voluntary_model.h"
#include "hilog/log.h"
#include "vision/live_engine.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "MotionAccessEngine"

namespace motionaccess {
namespace {

bool ReadFile(const std::string &path, std::vector<uint8_t> *out)
{
    std::ifstream f(path, std::ios::binary | std::ios::ate);
    if (!f) return false;
    const std::streamsize n = f.tellg();
    if (n <= 0 || n > (64 << 20)) return false;
    out->resize(static_cast<size_t>(n));
    f.seekg(0);
    return static_cast<bool>(f.read(reinterpret_cast<char *>(out->data()), n));
}

class GestureEngine : public IGestureEngine {
public:
    const char *name() const override { return "MotionAccess MindSpore Lite (BlazeFace + FaceMesh)"; }
    bool isReal() const override { return true; }

    int32_t initialize(const EngineOptions &options, EventSink onGesture, StatusSink onStatus) override
    {
        release();
        std::vector<uint8_t> det, lmk;
        bool haveDet = false, haveLmk = false;
        for (const std::string &p : options.modelPaths) {
            // "face_landmarks_detector.ms" contiene "detector": comprobar primero "landmarks".
            const bool isLmk = p.find("landmarks") != std::string::npos;
            const bool isDet = !isLmk && p.find("detector") != std::string::npos;
            if (isLmk && !haveLmk) {
                haveLmk = ReadFile(p, &lmk);
            } else if (isDet && !haveDet) {
                haveDet = ReadFile(p, &det);
            }
        }
        if (!haveDet || !haveLmk) {
            OH_LOG_ERROR(LOG_APP, "modelos no encontrados (detector=%{public}d landmarks=%{public}d)", haveDet ? 1 : 0,
                         haveLmk ? 1 : 0);
            return kErrModelLoad;
        }
        auto vision = std::make_unique<LiveEngine>();
        std::string err;
        if (!vision->InitFromBuffers(det, lmk, &err)) {
            OH_LOG_ERROR(LOG_APP, "carga de modelos: %{public}s", err.c_str());
            return kErrModelLoad;
        }
        vision_ = std::move(vision);
        onGesture_ = std::move(onGesture);
        onStatus_ = std::move(onStatus);
        tracker_.Reset();
        calib_.Cancel();
        noFaceFrames_ = 0;
        rotationHint_ = -1;
        statsFrames_ = 0;
        statsMs_ = 0;
        SetState(EngineState::Idle, "motor listo, esperando rostro", 0, true);
        return kOk;
    }

    void processFrame(const FrameView &f) override
    {
        if (!vision_ || f.data == nullptr || f.width <= 0 || f.height <= 0) return;

        LiveFrame lf;
        lf.width = f.width;
        lf.height = f.height;
        lf.mirror = f.mirrored;
        lf.wantOverlay = false;
        if (rotationHint_ < 0) rotationHint_ = ((f.rotationDeg % 360) + 360) % 360;
        lf.rotation = rotationHint_;
        if (f.format == PixelFormat::RGBA8888) {
            lf.format = FrameFormat::kRgba;
            lf.y = {f.data, f.size, f.rowStride, 1};
        } else {
            lf.format = FrameFormat::kYuv420;
            lf.y = {f.data, f.size, f.rowStride, 1};
            const size_t off = static_cast<size_t>(f.rowStride) * static_cast<size_t>(f.height);
            if (off + 2 > f.size) return;  // buffer incompleto
            // NV21: V,U entrelazados (V primero). NV12: U primero.
            const bool nv12 = (f.format == PixelFormat::NV12);
            const uint8_t *chroma = f.data + off;
            const size_t chromaSize = f.size - off;
            Plane first{chroma, chromaSize, f.rowStride, 2};
            Plane second{chroma + 1, chromaSize - 1, f.rowStride, 2};
            lf.u = nv12 ? first : second;
            lf.v = nv12 ? second : first;
        }

        const LiveResult r = vision_->Process(lf);
        if (!r.ok) {
            OH_LOG_ERROR(LOG_APP, "frame: %{public}s", r.status.c_str());
            return;
        }

        // Busqueda de orientacion: sin rostro 6 fotogramas seguidos se prueba la siguiente rotacion.
        if (r.faceFound) {
            noFaceFrames_ = 0;
        } else if (++noFaceFrames_ >= 6) {
            noFaceFrames_ = 0;
            rotationHint_ = (rotationHint_ + 90) % 360;
            vision_->ResetTracking();  // la orientacion de la imagen cambia: la region anterior ya no vale
        }

        FrameObservation obs;
        obs.timestampMs = f.timestampMs;
        obs.tracking = r.faceFound;
        obs.features = r.features;
        obs.imageMirrored = f.mirrored;

        float sig[kGestureCount] = {};
        if (r.faceFound) ComputeSignals(r.features, f.mirrored, sig);
        calib_.Observe(f.timestampMs, r.faceFound, sig);

        if (calib_.Active()) {
            // Durante la calibracion no se emiten gestos.
            return;
        }

        events_.clear();
        tracker_.Update(obs, &events_);
        for (const GestureEventOut &e : events_) {
            if (onGesture_) {
                GestureEventNative n;
                n.gesture = GestureName(e.gesture);
                n.confidence = e.confidence;
                n.durationMs = e.durationMs;
                n.timestampMs = e.timestampMs;
                n.voluntary = e.voluntary;
                // Registro de rasgos y puntuacion: material para entrenar/afinar el clasificador con datos reales.
                OH_LOG_INFO(LOG_APP,
                            "evento %{public}s vol=%{public}d%% f=[%{public}d %{public}d %{public}d %{public}d]%{public}s",
                            n.gesture.c_str(), static_cast<int>(e.voluntary * 100),
                            static_cast<int>(e.voluntaryFeatures.v[0] * 100),
                            static_cast<int>(e.voluntaryFeatures.v[1] * 100),
                            static_cast<int>(e.voluntaryFeatures.v[2] * 100),
                            static_cast<int>(e.voluntaryFeatures.v[3] * 100),
                            e.voluntary < minVoluntary_ ? " DESCARTADO" : "");
                if (e.voluntary < minVoluntary_) continue;  // movimiento natural, no una orden
                onGesture_(n);
            }
        }

        const EngineState want = tracker_.TrackingLost() ? EngineState::TrackingLost : EngineState::Running;
        if (want != state_) {
            SetState(want, want == EngineState::Running ? "rostro detectado" : "rostro perdido: gestos en pausa",
                     f.timestampMs, false);
        }

        statsMs_ += r.totalMs;
        if (++statsFrames_ >= 120) {
            OH_LOG_INFO(LOG_APP,
                        "motor: %{public}d fotogramas, media %{public}d us (ultimo: conv %{public}d det %{public}d lmk %{public}d us), rot=%{public}d",
                        statsFrames_, static_cast<int>(statsMs_ * 1000.0 / statsFrames_),
                        static_cast<int>(r.convertMs * 1000), static_cast<int>(r.detectMs * 1000),
                        static_cast<int>(r.landmarkMs * 1000), rotationHint_);
            statsFrames_ = 0;
            statsMs_ = 0;
        }
    }

    int32_t startCalibration(const std::string &gesture) override
    {
        if (!vision_) return kErrNotInitialized;
        const int rc = calib_.Start(gesture);
        if (rc != 0) return kErrUnknownGesture;
        SetState(EngineState::Calibrating, "calibrando: " + gesture, 0, true);
        return kOk;
    }

    CalibrationSampleResult captureCalibrationSample() override
    {
        CalibrationSampleResult out;
        const CaptureResult c = calib_.Capture();
        out.gesture = c.gesture;
        out.samplesCollected = c.samplesCollected;
        out.quality = c.quality;
        out.trackingOk = c.trackingOk;
        return out;
    }

    std::string finishCalibration() override
    {
        if (!calib_.Active()) return "";
        GestureParams cur[kGestureCount], out[kGestureCount];
        for (int i = 0; i < kGestureCount; ++i) cur[i] = tracker_.Params(static_cast<Gesture>(i));
        calib_.Finish(cur, out);
        for (int i = 0; i < kGestureCount; ++i) tracker_.SetParams(static_cast<Gesture>(i), out[i]);
        SetState(tracker_.TrackingLost() ? EngineState::TrackingLost : EngineState::Running, "calibracion terminada",
                 0, true);
        return ProfileToJson(profileId_, out);
    }

    std::string getCalibrationProfile() override
    {
        GestureParams cur[kGestureCount];
        for (int i = 0; i < kGestureCount; ++i) cur[i] = tracker_.Params(static_cast<Gesture>(i));
        return ProfileToJson(profileId_, cur);
    }

    int32_t setCalibrationProfile(const std::string &json) override
    {
        GestureParams p[kGestureCount];
        for (int i = 0; i < kGestureCount; ++i) p[i] = tracker_.Params(static_cast<Gesture>(i));
        std::string id = profileId_;
        if (!ProfileFromJson(json, &id, p)) return kErrInvalidArgument;
        profileId_ = id;
        for (int i = 0; i < kGestureCount; ++i) tracker_.SetParams(static_cast<Gesture>(i), p[i]);
        return kOk;
    }

    int32_t setGestureEnabled(const std::string &gesture, bool enabled) override
    {
        Gesture g;
        if (!GestureFromName(gesture, &g)) return kErrUnknownGesture;
        tracker_.SetEnabled(g, enabled);
        return kOk;
    }

    int32_t setVoluntaryFilter(float minScore) override
    {
        if (!(minScore >= 0.0f && minScore <= 1.0f)) return kErrInvalidArgument;
        minVoluntary_ = minScore;
        return kOk;
    }

    int32_t setVoluntaryModel(const std::string &modelJson) override
    {
        VoluntaryModel m;
        if (!VoluntaryModelFromJson(modelJson, &m)) return kErrInvalidArgument;
        tracker_.SetVoluntaryModel(m);
        return kOk;
    }

    void reset() override
    {
        tracker_.Reset();
        calib_.Cancel();
        noFaceFrames_ = 0;
    }

    void release() override
    {
        vision_.reset();
        onGesture_ = nullptr;
        onStatus_ = nullptr;
        state_ = EngineState::Idle;
    }

private:
    void SetState(EngineState s, const std::string &msg, int64_t ts, bool force)
    {
        if (!force && s == state_) return;
        state_ = s;
        if (onStatus_) {
            StatusEventNative e;
            e.state = s;
            e.message = msg;
            e.timestampMs = ts;
            onStatus_(e);
        }
    }

    std::unique_ptr<LiveEngine> vision_;
    GestureTracker tracker_;
    Calibrator calib_;
    EventSink onGesture_;
    StatusSink onStatus_;
    EngineState state_ = EngineState::Idle;
    std::string profileId_ = "default";
    std::vector<GestureEventOut> events_;
    int noFaceFrames_ = 0;
    int rotationHint_ = -1;
    float minVoluntary_ = 0.35f;  // filtro conservador por defecto: un temblor o un gesto debil no debe perderse
    int statsFrames_ = 0;
    double statsMs_ = 0;
};

}  // namespace

std::unique_ptr<IGestureEngine> CreateGestureEngine()
{
    return std::make_unique<GestureEngine>();
}

}  // namespace motionaccess
