// Motor REAL del grupo 1 tras el contrato IGestureEngine (engine_api.h, version 1):
//   FrameView (NV21/NV12/RGBA) -> LiveEngine (conversion, detector, landmarks, rasgos) -> GestureTracker
//   (EMA, histeresis, holdMs, cooldown, calidad) -> GestureEventNative.  Calibracion: Calibrator.
// Concurrencia: el puente (grupo 2) serializa todas las llamadas con un mutex y llama a processFrame siempre desde
// el mismo hilo; este fichero no usa hilos propios. Sin almacenamiento de imagenes.

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <deque>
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
        homeRotation_ = -1;
        preferredRotation_ = -1;
        faceStreak_ = 0;
        tiltedFrames_ = 0;
        probing_ = false;
        probeStep_ = 0;
        win_ = WindowStats();
        recent_.clear();
        lastFaceFound_ = false;
        lastFps_ = lastAvgMs_ = 0;
        lastFacePct_ = 0;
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
        if (rotationHint_ < 0) {
            rotationHint_ = ((f.rotationDeg % 360) + 360) % 360;
            preferredRotation_ = rotationHint_;
            OH_LOG_INFO(LOG_APP, "rotacion inicial de la camara: %{public}d (frame %{public}dx%{public}d)", rotationHint_,
                        f.width, f.height);
        }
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

        UpdateRotation(r.faceFound, r.features.rollDeg);
        CollectStats(r);
        lastFeatures_ = r.features;
        lastFaceFound_ = r.faceFound;
        lastPresence_ = r.presence;

        FrameObservation obs;
        obs.timestampMs = f.timestampMs;
        obs.tracking = r.faceFound;
        obs.features = r.features;
        obs.imageMirrored = f.mirrored;

        float sig[kGestureCount] = {};
        if (r.faceFound) ComputeSignals(r.features, f.mirrored, sig);
        UpdateCalibrationDisplay(r.faceFound, sig, f.timestampMs);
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
                            "evento %{public}s vol=%{public}d%% f=[%{public}d %{public}d %{public}d %{public}d] worst=%{public}s%{public}s",
                            n.gesture.c_str(), static_cast<int>(e.voluntary * 100),
                            static_cast<int>(e.voluntaryFeatures.v[0] * 100),
                            static_cast<int>(e.voluntaryFeatures.v[1] * 100),
                            static_cast<int>(e.voluntaryFeatures.v[2] * 100),
                            static_cast<int>(e.voluntaryFeatures.v[3] * 100),
                            e.voluntaryFeatures.worstSignal >= 0
                                ? GestureName(static_cast<Gesture>(e.voluntaryFeatures.worstSignal))
                                : "-",
                            e.voluntary < minVoluntary_ ? " DESCARTADO" : "");
                PushRecentEvent(n.gesture, e.voluntary, e.voluntary >= minVoluntary_);
                if (e.voluntary < minVoluntary_) continue;  // movimiento natural, no una orden
                onGesture_(n);
            }
        }

        const EngineState want = tracker_.TrackingLost() ? EngineState::TrackingLost : EngineState::Running;
        if (want != state_) {
            SetState(want, want == EngineState::Running ? "rostro detectado" : "rostro perdido: gestos en pausa",
                     f.timestampMs, false);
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

    CalibrationSampleResult captureCalibrationSample(int32_t windowMs) override
    {
        CalibrationSampleResult out;
        const CaptureResult c = calib_.Capture(windowMs);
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

    std::string diagnosticsJson() override
    {
        // Solo numeros y nombres fijos (sin texto libre): no hace falta escapar nada. Sin imagenes ni landmarks.
        char b[640];
        std::string out;
        std::snprintf(b, sizeof(b),
                      "{\"state\":%d,\"faceFound\":%s,\"presence\":%.3f,\"fps\":%.1f,\"avgMs\":%.1f,\"facePct\":%d,"
                      "\"rotation\":%d,\"home\":%d,\"voluntaryMin\":%.2f,",
                      static_cast<int>(state_), lastFaceFound_ ? "true" : "false", static_cast<double>(lastPresence_),
                      lastFps_, lastAvgMs_, lastFacePct_, rotationHint_, homeRotation_,
                      static_cast<double>(minVoluntary_));
        out += b;
        const FaceFeatures &f = lastFeatures_;
        std::snprintf(b, sizeof(b),
                      "\"features\":{\"valid\":%s,\"yaw\":%.1f,\"pitch\":%.1f,\"roll\":%.1f,\"earA\":%.3f,\"earB\":%.3f,"
                      "\"mar\":%.3f,\"gazeH\":%.2f,\"gazeV\":%.2f},",
                      f.valid ? "true" : "false", static_cast<double>(f.yawDeg), static_cast<double>(f.pitchDeg),
                      static_cast<double>(f.rollDeg), static_cast<double>(f.earA), static_cast<double>(f.earB),
                      static_cast<double>(f.mar), static_cast<double>(f.gazeH), static_cast<double>(f.gazeV));
        out += b;
        {
            // Estado de la calibracion en curso (para la pantalla guiada): gesto, reposo medido y senal actual suavizada.
            const bool inGesture = calib_.InGesture();
            const int cur = inGesture ? static_cast<int>(calib_.Current()) : -1;
            std::snprintf(b, sizeof(b),
                          "\"calibration\":{\"active\":%s,\"step\":\"%s\",\"hasRest\":%s,\"valid\":%s,"
                          "\"signal\":%.4f,\"restMean\":%.4f,\"restStd\":%.4f},",
                          calib_.Active() ? "true" : "false",
                          calib_.InRest() ? "REST" : (inGesture ? GestureName(calib_.Current()) : ""),
                          calib_.HasRest() ? "true" : "false", (calibFace_ && calibEmaValid_) ? "true" : "false",
                          cur >= 0 ? static_cast<double>(calibEma_[cur]) : 0.0,
                          cur >= 0 ? static_cast<double>(calib_.RestMean(calib_.Current())) : 0.0,
                          cur >= 0 ? static_cast<double>(calib_.RestStd(calib_.Current())) : 0.0);
            out += b;
        }
        out += "\"gestures\":[";
        for (int i = 0; i < kGestureCount; ++i) {
            const Gesture g = static_cast<Gesture>(i);
            const GestureParams &p = tracker_.Params(g);
            std::snprintf(b, sizeof(b),
                          "%s{\"id\":\"%s\",\"enabled\":%s,\"signal\":%.3f,\"baseline\":%.3f,\"activation\":%.3f,"
                          "\"release\":%.3f,\"state\":%d,\"holdMs\":%d,\"needsCalibration\":%s}",
                          i == 0 ? "" : ",", GestureName(g), p.enabled ? "true" : "false",
                          static_cast<double>(tracker_.Signal(g)), static_cast<double>(p.baseline),
                          static_cast<double>(p.activationThreshold), static_cast<double>(p.releaseThreshold),
                          static_cast<int>(tracker_.State(g)), p.holdMs, GestureNeedsCalibration(g) ? "true" : "false");
            out += b;
        }
        out += "],\"events\":[";
        const auto now = std::chrono::steady_clock::now();
        bool first = true;
        for (auto it = recent_.rbegin(); it != recent_.rend(); ++it) {  // el mas reciente primero
            const long long ageMs = std::chrono::duration_cast<std::chrono::milliseconds>(now - it->at).count();
            std::snprintf(b, sizeof(b), "%s{\"id\":\"%s\",\"voluntary\":%.2f,\"delivered\":%s,\"ageMs\":%lld}",
                          first ? "" : ",", it->gesture.c_str(), static_cast<double>(it->voluntary),
                          it->delivered ? "true" : "false", ageMs);
            out += b;
            first = false;
        }
        out += "]}";
        return out;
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
    // Orientacion del fotograma. La camara frontal de un telefono entrega siempre la misma rotacion, asi que en cuanto
    // hay una cara estable (kLockStreak fotogramas seguidos) esa rotacion se da por buena ("home"). Si luego se pierde la
    // cara (el paciente se mueve, una mano tapa la camara...) se sigue con la rotacion buena casi todo el tiempo y solo se
    // sondea brevemente otra de vez en cuando, para no tardar en reenganchar cuando la cara vuelve. Antes se giraba cada
    // 6 fotogramas sin cara: al volver la cara se tardaba hasta ~0,6 s en recuperarla.
    //
    // "Cara" no basta para fijar la rotacion: el modelo de landmarks alinea la cara con la rotacion de su region, asi
    // que da landmarks correctos aunque la imagen llegue de lado o boca abajo, y el detector (BlazeFace) a veces
    // tambien. Pero con la cara de lado el detector pierde mucho recall y no reengancha al girar la cabeza. Por eso la
    // rotacion solo se fija si la cara sale DERECHA (inclinacion de la linea de los ojos < kUprightDeg); si sale inclinada
    // se prueba la siguiente rotacion. Con la rotacion fijada, una inclinacion sostenida (paciente tumbado de lado)
    // vuelve a abrir la busqueda para realinear la imagen con la cara.
    void UpdateRotation(bool faceFound, float rollDeg)
    {
        constexpr int kLockStreak = 5;       // fotogramas seguidos con cara derecha para fiarse de la orientacion
        constexpr int kHomeDwell = 45;       // sin cara: fotogramas en la rotacion buena antes de sondear otra (~1,5 s)
        constexpr int kProbeDwell = 6;       // fotogramas por rotacion sondeada, o por rotacion mientras no hay "home"
        constexpr int kTiltedDwell = 8;      // cara hallada pero inclinada, aun sin fijar: fotogramas antes de rotar
        constexpr int kRelockFrames = 90;    // con rotacion fijada: inclinacion sostenida (~3 s) que reabre la busqueda
        constexpr float kUprightDeg = 35.0f;
        constexpr float kTiltedDeg = 50.0f;
        if (faceFound) {
            noFaceFrames_ = 0;
            const float tilt = std::fabs(rollDeg);
            const bool locked = homeRotation_ >= 0 && !probing_ && homeRotation_ == rotationHint_;
            if (locked) {
                if (tilt >= kTiltedDeg) {
                    if (++tiltedFrames_ >= kRelockFrames) {
                        homeRotation_ = -1;
                        tiltedFrames_ = 0;
                        faceStreak_ = 0;
                        OH_LOG_INFO(LOG_APP, "cara inclinada de forma sostenida (%{public}d grados): se reabre la busqueda",
                                    static_cast<int>(tilt));
                    }
                } else {
                    tiltedFrames_ = 0;
                }
                return;
            }
            if (tilt < kUprightDeg) {
                tiltedFrames_ = 0;
                if (++faceStreak_ >= kLockStreak) {
                    homeRotation_ = rotationHint_;
                    preferredRotation_ = rotationHint_;
                    probing_ = false;
                    OH_LOG_INFO(LOG_APP, "orientacion fijada: rot=%{public}d (inclinacion %{public}d)", rotationHint_,
                                static_cast<int>(tilt));
                }
            } else {
                faceStreak_ = 0;
                if (++tiltedFrames_ >= kTiltedDwell) {
                    tiltedFrames_ = 0;
                    rotationHint_ = (rotationHint_ + 90) % 360;
                    vision_->ResetTracking();
                }
            }
            return;
        }
        tiltedFrames_ = 0;
        faceStreak_ = 0;
        // Sin cara se pasa casi todo el tiempo en la rotacion "preferida": la que indica la camara al arrancar, o la
        // ultima confirmada con una cara derecha. Las otras tres solo se sondean un momento de vez en cuando.
        const bool atPreferred = preferredRotation_ >= 0 && rotationHint_ == preferredRotation_;
        const int dwell = atPreferred ? kHomeDwell : kProbeDwell;
        if (++noFaceFrames_ < dwell) return;
        noFaceFrames_ = 0;
        if (preferredRotation_ < 0) {
            rotationHint_ = (rotationHint_ + 90) % 360;  // sin ninguna pista: se prueban todas
        } else if (atPreferred) {
            probeStep_ = probeStep_ % 3 + 1;  // 1..3: las tres rotaciones distintas de la preferida
            rotationHint_ = (preferredRotation_ + 90 * probeStep_) % 360;
            probing_ = true;
        } else {
            rotationHint_ = preferredRotation_;
            probing_ = false;
        }
        vision_->ResetTracking();  // la orientacion de la imagen cambia: la region anterior ya no vale
    }

    // Senal suavizada (EMA ~80 ms) de cada gesto SOLO para mostrarla en vivo durante la calibracion: mientras se calibra el
    // tracker no se actualiza (no hay eventos), asi que su senal quedaria congelada.
    void UpdateCalibrationDisplay(bool faceFound, const float sig[kGestureCount], int64_t ts)
    {
        calibFace_ = faceFound;
        if (!faceFound) {
            calibEmaValid_ = false;
            return;
        }
        if (!calibEmaValid_ || ts - calibEmaTs_ > 500 || ts < calibEmaTs_) {
            for (int i = 0; i < kGestureCount; ++i) calibEma_[i] = sig[i];
        } else {
            const float alpha = 1.0f - std::exp(-static_cast<float>(ts - calibEmaTs_) / 80.0f);
            for (int i = 0; i < kGestureCount; ++i) calibEma_[i] += alpha * (sig[i] - calibEma_[i]);
        }
        calibEmaTs_ = ts;
        calibEmaValid_ = true;
    }

    // Metricas por ventana de ~2 s: FPS del motor (fotogramas procesados por segundo), % con cara, cuantas veces
    // hubo que usar el detector, cuantas se perdio el seguimiento y la presencia minima. Sirven para medir mejoras.
    struct WindowStats {
        int frames = 0, faceFrames = 0, detectorRuns = 0, trackingLosses = 0;
        double sumMs = 0, maxMs = 0, sumTilt = 0;
        float minPresence = 1.0f;      // presencia minima entre los fotogramas CON cara
        float minLostPresence = 1.0f;  // presencia minima entre los fotogramas donde el modelo de landmarks corrio y se rechazo
        std::chrono::steady_clock::time_point start = std::chrono::steady_clock::now();
    };

    struct RecentEvent {
        std::string gesture;
        float voluntary = 0;
        bool delivered = false;
        std::chrono::steady_clock::time_point at;
    };

    // Ultimos eventos (tambien los descartados por el filtro voluntario) para la pantalla de diagnostico.
    void PushRecentEvent(const std::string &gesture, float voluntary, bool delivered)
    {
        constexpr size_t kMaxRecent = 8;
        RecentEvent e;
        e.gesture = gesture;
        e.voluntary = voluntary;
        e.delivered = delivered;
        e.at = std::chrono::steady_clock::now();
        recent_.push_back(e);
        while (recent_.size() > kMaxRecent) recent_.pop_front();
    }

    void CollectStats(const LiveResult &r)
    {
        ++win_.frames;
        if (r.faceFound) {
            ++win_.faceFrames;
            win_.sumTilt += std::fabs(r.features.rollDeg);
            win_.minPresence = std::min(win_.minPresence, r.presence);
        } else if (r.presence > 0.0f) {
            win_.minLostPresence = std::min(win_.minLostPresence, r.presence);
        }
        if (r.usedDetector) ++win_.detectorRuns;
        if (r.lostTracking) ++win_.trackingLosses;
        win_.sumMs += r.totalMs;
        win_.maxMs = std::max(win_.maxMs, r.totalMs);
        const double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - win_.start).count();
        if (secs < 2.0) return;
        lastFps_ = static_cast<float>(win_.frames / secs);
        lastAvgMs_ = win_.frames > 0 ? static_cast<float>(win_.sumMs / win_.frames) : 0.0f;
        lastFacePct_ = win_.frames > 0 ? win_.faceFrames * 100 / win_.frames : 0;
        OH_LOG_INFO(LOG_APP,
                    "stats: fps=%{public}d.%{public}d frames=%{public}d face=%{public}d%% det=%{public}d lost=%{public}d "
                    "avg=%{public}dus max=%{public}dus presMin=%{public}d%% rejPres=%{public}d%% tilt=%{public}d rot=%{public}d home=%{public}d",
                    static_cast<int>(win_.frames / secs), static_cast<int>(win_.frames * 10 / secs) % 10, win_.frames,
                    win_.frames > 0 ? win_.faceFrames * 100 / win_.frames : 0, win_.detectorRuns, win_.trackingLosses,
                    win_.frames > 0 ? static_cast<int>(win_.sumMs * 1000.0 / win_.frames) : 0,
                    static_cast<int>(win_.maxMs * 1000.0), win_.faceFrames > 0 ? static_cast<int>(win_.minPresence * 100) : -1,
                    win_.minLostPresence < 1.0f ? static_cast<int>(win_.minLostPresence * 100) : -1,
                    win_.faceFrames > 0 ? static_cast<int>(win_.sumTilt / win_.faceFrames) : -1, rotationHint_,
                    homeRotation_);
        win_ = WindowStats();
    }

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
    int homeRotation_ = -1;       // rotacion confirmada con una cara DERECHA y estable (-1: aun no)
    int preferredRotation_ = -1;  // rotacion en la que se espera a la cara: la de la camara al arrancar o "home"
    int faceStreak_ = 0;
    int tiltedFrames_ = 0;
    bool probing_ = false;   // sin cara: se esta sondeando una rotacion distinta de "home"
    int probeStep_ = 0;
    WindowStats win_;
    // Ultima medicion, para diagnosticsJson().
    FaceFeatures lastFeatures_;
    bool lastFaceFound_ = false;
    float lastPresence_ = 0;
    float lastFps_ = 0, lastAvgMs_ = 0;
    int lastFacePct_ = 0;
    std::deque<RecentEvent> recent_;
    float calibEma_[kGestureCount] = {};
    bool calibEmaValid_ = false;
    bool calibFace_ = false;
    int64_t calibEmaTs_ = 0;
    float minVoluntary_ = 0.35f;  // filtro conservador por defecto: un temblor o un gesto debil no debe perderse
};

}  // namespace

std::unique_ptr<IGestureEngine> CreateGestureEngine()
{
    return std::make_unique<GestureEngine>();
}

}  // namespace motionaccess
