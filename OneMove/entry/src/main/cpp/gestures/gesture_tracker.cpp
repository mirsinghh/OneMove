#include "gestures/gesture_tracker.h"

#include <algorithm>
#include <cmath>

namespace motionaccess {

const char *GestureName(Gesture g)
{
    switch (g) {
        case Gesture::HeadLeft: return "HEAD_LEFT";
        case Gesture::HeadRight: return "HEAD_RIGHT";
        case Gesture::MouthOpen: return "MOUTH_OPEN";
        case Gesture::EyesClosed: return "EYES_CLOSED";
        case Gesture::HeadUp: return "HEAD_UP";
        case Gesture::HeadDown: return "HEAD_DOWN";
    }
    return "UNKNOWN";
}

bool GestureFromName(const std::string &name, Gesture *g)
{
    for (int i = 0; i < kGestureCount; ++i) {
        if (name == GestureName(static_cast<Gesture>(i))) {
            if (g != nullptr) *g = static_cast<Gesture>(i);
            return true;
        }
    }
    return false;
}

bool GestureActivatesBelow(Gesture g)
{
    return g == Gesture::EyesClosed;
}

bool GestureNeedsCalibration(Gesture g)
{
    return g == Gesture::HeadUp || g == Gesture::HeadDown;
}

GestureParams DefaultParams(Gesture g)
{
    GestureParams p;
    switch (g) {
        case Gesture::HeadLeft:
        case Gesture::HeadRight:
            p.baseline = 0.0f; p.activationThreshold = 15.0f; p.releaseThreshold = 8.0f;
            p.holdMs = 300; p.cooldownMs = 800;
            break;
        case Gesture::MouthOpen:
            p.baseline = 0.02f; p.activationThreshold = 0.30f; p.releaseThreshold = 0.15f;
            p.holdMs = 300; p.cooldownMs = 800;
            break;
        case Gesture::HeadUp:
        case Gesture::HeadDown:
            // Reposo 0 solo es un punto de partida: el reposo real sale de la calibracion (desactivados hasta entonces).
            p.baseline = 0.0f; p.activationThreshold = 12.0f; p.releaseThreshold = 6.0f;
            p.holdMs = 300; p.cooldownMs = 800;
            p.enabled = false;
            break;
        case Gesture::EyesClosed:
            // Debe superar con holgura un parpadeo natural (~100-400 ms).
            p.baseline = 0.30f; p.activationThreshold = 0.18f; p.releaseThreshold = 0.24f;
            p.holdMs = 600; p.cooldownMs = 1000;
            break;
    }
    return p;
}

void ComputeSignals(const FaceFeatures &f, bool imageMirrored, float out[kGestureCount])
{
    // Giro hacia la DERECHA del usuario: con imagen en espejo la nariz a la derecha de la imagen es la derecha
    // del usuario; sin espejo es al reves (igual que ClassifyInstant).
    const float userYaw = imageMirrored ? f.yawDeg : -f.yawDeg;
    out[static_cast<int>(Gesture::HeadLeft)] = -userYaw;
    out[static_cast<int>(Gesture::HeadRight)] = userYaw;
    out[static_cast<int>(Gesture::MouthOpen)] = f.mar;
    out[static_cast<int>(Gesture::EyesClosed)] = std::max(f.earA, f.earB);
    out[static_cast<int>(Gesture::HeadUp)] = f.pitchDeg;
    out[static_cast<int>(Gesture::HeadDown)] = -f.pitchDeg;
}

GestureTracker::GestureTracker()
{
    for (int i = 0; i < kGestureCount; ++i) params_[i] = DefaultParams(static_cast<Gesture>(i));
}

void GestureTracker::SetParams(Gesture g, const GestureParams &p)
{
    params_[static_cast<int>(g)] = p;
    state_[static_cast<int>(g)] = PerGesture();
}

void GestureTracker::SetEnabled(Gesture g, bool enabled)
{
    params_[static_cast<int>(g)].enabled = enabled;
    if (!enabled) state_[static_cast<int>(g)] = PerGesture();
}

void GestureTracker::Reset()
{
    for (auto &s : state_) s = PerGesture();
    haveSmoothed_ = false;
    anyValid_ = false;
    lost_ = true;
}

void GestureTracker::Update(const FrameObservation &obs, std::vector<GestureEventOut> *events)
{
    const int64_t ts = obs.timestampMs;
    const bool valid = obs.tracking && obs.features.valid;

    if (!valid) {
        // Sin rostro valido: tras la gracia se declara perdido y se reinicia todo (sin eventos).
        if (!lost_ && ts - lastValidTs_ >= kLostGraceMs) {
            lost_ = true;
            for (auto &s : state_) s = PerGesture();
            haveSmoothed_ = false;
        }
        lastTs_ = ts;
        return;
    }

    float raw[kGestureCount];
    ComputeSignals(obs.features, obs.imageMirrored, raw);

    if (!haveSmoothed_ || ts - lastTs_ > kMaxGapMs || ts < lastTs_) {
        for (int i = 0; i < kGestureCount; ++i) smoothed_[i] = raw[i];
        haveSmoothed_ = true;
        if (ts < lastTs_) {
            for (auto &s : state_) s = PerGesture();
        }
    } else {
        const float dt = static_cast<float>(ts - lastTs_);
        const float alpha = 1.0f - std::exp(-dt / kEmaTauMs);
        for (int i = 0; i < kGestureCount; ++i) smoothed_[i] += alpha * (raw[i] - smoothed_[i]);
    }
    lastTs_ = ts;
    lastValidTs_ = ts;
    anyValid_ = true;
    lost_ = false;

    for (int i = 0; i < kGestureCount; ++i) Step(i, smoothed_[i], ts, events);
}

void GestureTracker::Step(int idx, float value, int64_t ts, std::vector<GestureEventOut> *events)
{
    const Gesture g = static_cast<Gesture>(idx);
    const GestureParams &p = params_[idx];
    PerGesture &s = state_[idx];
    if (!p.enabled) {
        s = PerGesture();
        return;
    }
    const bool below = GestureActivatesBelow(g);
    const bool active = below ? value <= p.activationThreshold : value >= p.activationThreshold;
    const bool released = below ? value >= p.releaseThreshold : value <= p.releaseThreshold;
    auto more = [&](float a, float b) { return below ? a < b : a > b; };  // a es "mas activo" que b

    switch (s.state) {
        case GestureState::Idle:
            if (active) {
                s.state = GestureState::Candidate;
                s.startMs = ts;
                s.peak = value;
            }
            break;
        case GestureState::Candidate:
            if (released) {  // abortado antes de cumplir holdMs (p. ej. un parpadeo)
                s = PerGesture();
                break;
            }
            if (more(value, s.peak)) s.peak = value;
            if (ts - s.startMs >= p.holdMs) {
                s.state = GestureState::Confirmed;
                if (events != nullptr) {
                    GestureEventOut ev;
                    ev.gesture = g;
                    ev.durationMs = static_cast<int>(ts - s.startMs);
                    ev.timestampMs = ts;
                    const float span = std::max(1e-6f, std::fabs(p.activationThreshold - p.baseline));
                    const float excess = std::fabs(s.peak - p.activationThreshold);
                    ev.confidence = std::min(1.0f, 0.5f + 0.5f * excess / span);
                    events->push_back(ev);
                }
            }
            break;
        case GestureState::Confirmed:
            if (more(value, s.peak)) s.peak = value;
            if (released) {
                s.state = GestureState::Cooldown;
                s.releasedMs = ts;
            }
            break;
        case GestureState::Cooldown:
            if (ts - s.releasedMs >= p.cooldownMs && released) s = PerGesture();
            break;
    }
}

}  // namespace motionaccess
