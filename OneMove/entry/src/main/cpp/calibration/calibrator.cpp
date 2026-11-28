#include "calibration/calibrator.h"

#include <algorithm>
#include <cmath>

namespace motionaccess {
namespace {

// Diferencia minima, reposo -> movimiento, para considerar un gesto distinguible (en unidades de la senal).
float MinDelta(Gesture g)
{
    switch (g) {
        case Gesture::HeadLeft:
        case Gesture::HeadRight:
        case Gesture::HeadUp:
        case Gesture::HeadDown: return 6.0f;   // grados
        case Gesture::WinkLeft:
        case Gesture::WinkRight: return 0.06f;  // asimetria de EAR
        case Gesture::GazeLeft:
        case Gesture::GazeRight:
        case Gesture::GazeUp: return 0.08f;     // semianchos de ojo
        case Gesture::MouthOpen: return 0.08f;  // MAR
        case Gesture::EyesClosed: return 0.06f; // EAR
    }
    return 1.0f;
}

float Clamp01(float v)
{
    return std::max(0.0f, std::min(1.0f, v));
}

}  // namespace

void Calibrator::Observe(int64_t ts, bool tracking, const float signals[kGestureCount])
{
    Frame f;
    f.ts = ts;
    f.ok = tracking;
    for (int i = 0; i < kGestureCount; ++i) f.s[i] = signals[i];
    if (!window_.empty() && ts < window_.back().ts) window_.clear();  // el reloj retrocedio
    window_.push_back(f);
    while (!window_.empty() && ts - window_.front().ts > kWindowMs) window_.pop_front();
}

int Calibrator::Start(const std::string &name)
{
    window_.clear();  // que una captura no reutilice fotogramas de la fase anterior
    if (name == "REST") {
        mode_ = Mode::Rest;
        restCaptures_ = 0;
        for (int i = 0; i < kGestureCount; ++i) {
            restMean_[i] = 0;
            restStd_[i] = 0;
        }
        return 0;
    }
    Gesture g;
    if (!GestureFromName(name, &g)) return -4;
    mode_ = Mode::Gesture;
    current_ = g;
    peaks_[static_cast<int>(g)].clear();
    return 0;
}

CaptureResult Calibrator::Capture()
{
    CaptureResult r;
    if (mode_ == Mode::None) return r;
    r.gesture = (mode_ == Mode::Rest) ? "REST" : GestureName(current_);
    r.trackingOk = !window_.empty() && window_.back().ok;

    std::vector<const Frame *> ok;
    for (const Frame &f : window_) {
        if (f.ok) ok.push_back(&f);
    }
    const float tf = window_.empty() ? 0.0f : static_cast<float>(ok.size()) / static_cast<float>(window_.size());
    const int n = static_cast<int>(ok.size());

    if (mode_ == Mode::Rest) {
        r.samplesCollected = restCaptures_;
        if (n < kMinFrames) return r;
        for (int i = 0; i < kGestureCount; ++i) {
            double sum = 0;
            for (const Frame *f : ok) sum += f->s[i];
            const double mean = sum / n;
            double var = 0;
            for (const Frame *f : ok) var += (f->s[i] - mean) * (f->s[i] - mean);
            const float sd = static_cast<float>(std::sqrt(var / n));
            restMean_[i] = (restMean_[i] * restCaptures_ + static_cast<float>(mean)) / (restCaptures_ + 1);
            restStd_[i] = std::max(restStd_[i], sd);  // conservador: la peor variabilidad observada
        }
        ++restCaptures_;
        r.samplesCollected = restCaptures_;
        r.quality = tf * std::min(1.0f, static_cast<float>(n) / 10.0f);
        return r;
    }

    const int gi = static_cast<int>(current_);
    r.samplesCollected = static_cast<int>(peaks_[gi].size());
    if (n < kMinFrames) return r;
    const bool below = GestureActivatesBelow(current_);
    std::vector<float> vals;
    for (const Frame *f : ok) vals.push_back(f->s[gi]);
    std::sort(vals.begin(), vals.end());
    // Pico robusto: el segundo valor mas extremo (descarta un unico fotograma espurio).
    float peak;
    if (below) peak = vals.size() >= 2 ? vals[1] : vals[0];
    else peak = vals.size() >= 2 ? vals[vals.size() - 2] : vals[vals.size() - 1];
    peaks_[gi].push_back(peak);
    r.samplesCollected = static_cast<int>(peaks_[gi].size());

    float base, denom;
    if (HasRest()) {
        base = restMean_[gi];
        denom = std::max(3.0f * restStd_[gi], MinDelta(current_));
    } else {
        const GestureParams d = DefaultParams(current_);
        base = d.baseline;
        denom = std::max(1e-6f, std::fabs(d.activationThreshold - d.baseline));
    }
    const float signedDelta = below ? (base - peak) : (peak - base);
    r.quality = tf * Clamp01(signedDelta / denom);
    return r;
}

void Calibrator::Finish(const GestureParams current[kGestureCount], GestureParams out[kGestureCount])
{
    for (int i = 0; i < kGestureCount; ++i) {
        const Gesture g = static_cast<Gesture>(i);
        GestureParams p = current[i];
        const bool below = GestureActivatesBelow(g);
        const float dir = below ? -1.0f : 1.0f;
        if (!peaks_[i].empty()) {
            std::vector<float> v = peaks_[i];
            std::sort(v.begin(), v.end());
            const size_t m = v.size();
            const float amp = (m % 2 == 1) ? v[m / 2] : 0.5f * (v[m / 2 - 1] + v[m / 2]);
            const float base = HasRest() ? restMean_[i] : p.baseline;
            const float delta = below ? (base - amp) : (amp - base);
            const float need = std::max(MinDelta(g), HasRest() ? 3.0f * restStd_[i] : 0.0f);
            if (delta >= need) {
                p.enabled = true;  // calibrado con exito (los gestos que requieren calibracion arrancan desactivados)
                p.baseline = base;
                p.activationThreshold = base + dir * 0.55f * delta;
                p.releaseThreshold = base + dir * 0.30f * delta;
            } else {
                p.enabled = false;  // no se separa del reposo con claridad: poco fiable
            }
        } else if (HasRest()) {
            // Sin repeticiones: solo se traslada el reposo (p. ej. el usuario no mira recto a la camara).
            const float shift = restMean_[i] - p.baseline;
            p.baseline = restMean_[i];
            p.activationThreshold += shift;
            p.releaseThreshold += shift;
        }
        out[i] = p;
    }
    Cancel();
}

void Calibrator::Cancel()
{
    mode_ = Mode::None;
    window_.clear();
    restCaptures_ = 0;
    for (int i = 0; i < kGestureCount; ++i) {
        restMean_[i] = 0;
        restStd_[i] = 0;
        peaks_[i].clear();
    }
}

}  // namespace motionaccess
