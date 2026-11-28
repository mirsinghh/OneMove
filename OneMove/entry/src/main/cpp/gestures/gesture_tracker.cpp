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
        case Gesture::WinkLeft: return "WINK_LEFT";
        case Gesture::WinkRight: return "WINK_RIGHT";
        case Gesture::GazeLeft: return "GAZE_LEFT";
        case Gesture::GazeRight: return "GAZE_RIGHT";
        case Gesture::GazeUp: return "GAZE_UP";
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
    return g == Gesture::HeadUp || g == Gesture::HeadDown || g == Gesture::WinkLeft || g == Gesture::WinkRight ||
           g == Gesture::GazeLeft || g == Gesture::GazeRight || g == Gesture::GazeUp;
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
        case Gesture::WinkLeft:
        case Gesture::WinkRight:
            // Asimetria de apertura entre ojos; el reposo 0 depende de cuanto asimetricos sean sus ojos.
            p.baseline = 0.0f; p.activationThreshold = 0.12f; p.releaseThreshold = 0.06f;
            p.holdMs = 500; p.cooldownMs = 1000;
            p.enabled = false;
            break;
        case Gesture::GazeLeft:
        case Gesture::GazeRight:
            p.baseline = 0.0f; p.activationThreshold = 0.25f; p.releaseThreshold = 0.12f;
            p.holdMs = 400; p.cooldownMs = 800;
            p.enabled = false;
            break;
        case Gesture::GazeUp:
            p.baseline = 0.0f; p.activationThreshold = 0.15f; p.releaseThreshold = 0.07f;
            p.holdMs = 400; p.cooldownMs = 800;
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
    // Ojo del usuario: con imagen en espejo el ojo B (a la derecha de la imagen) es el DERECHO del usuario.
    const float earUserRight = imageMirrored ? f.earB : f.earA;
    const float earUserLeft = imageMirrored ? f.earA : f.earB;
    out[static_cast<int>(Gesture::WinkLeft)] = earUserRight - earUserLeft;   // izquierdo cerrado, derecho abierto
    out[static_cast<int>(Gesture::WinkRight)] = earUserLeft - earUserRight;
    const float userGazeH = imageMirrored ? f.gazeH : -f.gazeH;              // + = hacia la derecha del usuario
    out[static_cast<int>(Gesture::GazeLeft)] = -userGazeH;
    out[static_cast<int>(Gesture::GazeRight)] = userGazeH;
    out[static_cast<int>(Gesture::GazeUp)] = -f.gazeV;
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
    history_.clear();
    for (auto &o : onsets_) o.clear();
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

    HistoryFrame hf;
    hf.ts = ts;
    for (int i = 0; i < kGestureCount; ++i) hf.s[i] = smoothed_[i];
    history_.push_back(hf);
    while (!history_.empty() && ts - history_.front().ts > kHistoryMs) history_.pop_front();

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
                onsets_[idx].push_back(ts);
                while (!onsets_[idx].empty() && ts - onsets_[idx].front() > kOnsetWindowMs + kHistoryMs) {
                    onsets_[idx].pop_front();
                }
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
                    ev.voluntaryFeatures = VoluntaryFeaturesFor(idx, s, ts);
                    ev.voluntary = VoluntaryScore(voluntaryModel_, ev.voluntaryFeatures);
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

namespace {

// Senales que son la misma magnitud con distinto signo (giro izquierda/derecha, arriba/abajo): su movimiento
// conjunto no cuenta como "otro movimiento".
Gesture MirrorOf(Gesture g)
{
    switch (g) {
        case Gesture::HeadLeft: return Gesture::HeadRight;
        case Gesture::HeadRight: return Gesture::HeadLeft;
        case Gesture::HeadUp: return Gesture::HeadDown;
        case Gesture::HeadDown: return Gesture::HeadUp;
        case Gesture::WinkLeft: return Gesture::WinkRight;
        case Gesture::WinkRight: return Gesture::WinkLeft;
        case Gesture::GazeLeft: return Gesture::GazeRight;
        case Gesture::GazeRight: return Gesture::GazeLeft;
        default: return g;
    }
}

float Clamp01(float v)
{
    return std::max(0.0f, std::min(1.0f, v));
}

}  // namespace

VoluntaryFeatures GestureTracker::VoluntaryFeaturesFor(int idx, const PerGesture &s, int64_t ts) const
{
    VoluntaryFeatures f;
    const GestureParams &p = params_[idx];
    const float span = std::max(1e-6f, std::fabs(p.activationThreshold - p.baseline));

    // 0 excess: cuanto supera el umbral en el punto mas extremo.
    f.v[0] = Clamp01(std::fabs(s.peak - p.activationThreshold) / span);

    // Ventana del candidato: desde que cruzo el umbral hasta ahora.
    std::vector<const HistoryFrame *> win;
    for (const HistoryFrame &h : history_) {
        if (h.ts >= s.startMs && h.ts <= ts) win.push_back(&h);
    }

    // 1 instability: desviacion tipica de la senal en la ventana, respecto a la amplitud del gesto.
    if (win.size() >= 3) {
        double mean = 0;
        for (const HistoryFrame *h : win) mean += h->s[idx];
        mean /= static_cast<double>(win.size());
        double var = 0;
        for (const HistoryFrame *h : win) var += (h->s[idx] - mean) * (h->s[idx] - mean);
        var /= static_cast<double>(win.size());
        f.v[1] = Clamp01(static_cast<float>(std::sqrt(var)) / span);
    }

    // 2 recentOnsets: inicios previos de este gesto en los kOnsetWindowMs anteriores al actual.
    int prior = 0;
    for (int64_t t : onsets_[idx]) {
        if (t < s.startMs && s.startMs - t <= kOnsetWindowMs) ++prior;
    }
    f.v[2] = std::min(prior, 4) / 4.0f;

    // 3 otherMotion: movimiento (variacion total por segundo / amplitud) de las demas senales en la ventana.
    // Se ignoran las que son el espejo de esta y las que aun no estan calibradas (su ruido no es movimiento).
    float worst = 0;
    if (win.size() >= 2) {
        const double dtSec = std::max(0.2, static_cast<double>(win.back()->ts - win.front()->ts) / 1000.0);
        const Gesture mirror = MirrorOf(static_cast<Gesture>(idx));
        for (int j = 0; j < kGestureCount; ++j) {
            if (j == idx || j == static_cast<int>(mirror)) continue;
            if (!params_[j].enabled && GestureNeedsCalibration(static_cast<Gesture>(j))) continue;
            double total = 0;
            for (size_t k = 1; k < win.size(); ++k) total += std::fabs(win[k]->s[j] - win[k - 1]->s[j]);
            const float spanJ = std::max(1e-6f, std::fabs(params_[j].activationThreshold - params_[j].baseline));
            worst = std::max(worst, static_cast<float>(total / dtSec) / spanJ);
        }
    }
    f.v[3] = Clamp01(worst);
    return f;
}

}  // namespace motionaccess
