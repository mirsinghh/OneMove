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
        case Gesture::HeadDown:
        case Gesture::HeadUpLeft:
        case Gesture::HeadUpRight:
        case Gesture::HeadDownLeft:
        case Gesture::HeadDownRight: return 6.0f;   // grados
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

// Suelo del holdMs personalizado: por debajo, un movimiento natural (un parpadeo dura ~100-400 ms) se confundiria con la orden.
int HoldFloorMs(Gesture g)
{
    switch (g) {
        case Gesture::EyesClosed: return 500;
        case Gesture::WinkLeft:
        case Gesture::WinkRight: return 400;
        case Gesture::GazeLeft:
        case Gesture::GazeRight:
        case Gesture::GazeUp: return 300;
        default: return 250;
    }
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
    reps_[static_cast<int>(g)].clear();
    return 0;
}

CaptureResult Calibrator::Capture(int windowMs)
{
    CaptureResult r;
    if (mode_ == Mode::None) return r;
    r.gesture = (mode_ == Mode::Rest) ? "REST" : GestureName(current_);
    r.trackingOk = !window_.empty() && window_.back().ok;

    const int64_t cutoff = (windowMs > 0 && !window_.empty()) ? window_.back().ts - windowMs : INT64_MIN;
    std::vector<const Frame *> ok;
    size_t considered = 0;
    for (const Frame &f : window_) {
        if (f.ts < cutoff) continue;
        ++considered;
        if (f.ok) ok.push_back(&f);
    }
    const float tf = considered == 0 ? 0.0f : static_cast<float>(ok.size()) / static_cast<float>(considered);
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
    r.samplesCollected = static_cast<int>(reps_[gi].size());
    if (n < kMinFrames) return r;
    const bool below = GestureActivatesBelow(current_);

    // Pico SOSTENIDO: sobre una ventana deslizante de kSustainMs se toma el valor menos extremo (lo que de verdad se
    // mantiene) y de todas esas ventanas la mejor. Un espasmo de uno o dos fotogramas no cuenta.
    bool haveSustained = false;
    float peak = 0;
    const int64_t t0 = ok.front()->ts;
    for (size_t i = 0; i < ok.size(); ++i) {
        if (ok[i]->ts - t0 < kSustainMs * 4 / 5) continue;  // aun no hay una ventana casi completa
        float worst = ok[i]->s[gi];
        for (size_t j = i; j-- > 0 && ok[i]->ts - ok[j]->ts < kSustainMs;) {
            worst = below ? std::max(worst, ok[j]->s[gi]) : std::min(worst, ok[j]->s[gi]);
        }
        if (!haveSustained || (below ? worst < peak : worst > peak)) peak = worst;
        haveSustained = true;
    }
    if (!haveSustained) {  // capturas muy cortas: el segundo valor mas extremo (descarta un unico fotograma espurio)
        std::vector<float> vals;
        for (const Frame *f : ok) vals.push_back(f->s[gi]);
        std::sort(vals.begin(), vals.end());
        if (below) peak = vals.size() >= 2 ? vals[1] : vals[0];
        else peak = vals.size() >= 2 ? vals[vals.size() - 2] : vals[vals.size() - 1];
    }

    float base, denom;
    if (HasRest()) {
        base = restMean_[gi];
        denom = std::max(3.0f * restStd_[gi], MinDelta(current_));
    } else {
        const GestureParams d = DefaultParams(current_);
        base = d.baseline;
        denom = std::max(1e-6f, std::fabs(d.activationThreshold - d.baseline));
    }

    // Cuanto tiempo mantuvo el gesto: la racha mas larga de fotogramas mas alla de la mitad entre reposo y pico.
    const float half = base + 0.5f * (peak - base);
    const int64_t dt = n >= 2 ? std::max<int64_t>(1, (ok.back()->ts - ok.front()->ts) / (n - 1)) : 33;
    int64_t bestRun = 0, runStart = -1, runLast = 0;
    for (const Frame *f : ok) {
        const bool beyond = below ? f->s[gi] <= half : f->s[gi] >= half;
        if (beyond && runStart >= 0 && f->ts - runLast <= 3 * dt) {
            runLast = f->ts;
        } else if (beyond) {
            runStart = f->ts;
            runLast = f->ts;
        } else {
            runStart = -1;
        }
        if (runStart >= 0) bestRun = std::max(bestRun, runLast - runStart + dt);
    }
    Rep rep;
    rep.peak = peak;
    rep.holdMs = static_cast<int>(bestRun);
    reps_[gi].push_back(rep);
    r.samplesCollected = static_cast<int>(reps_[gi].size());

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
        if (!reps_[i].empty()) {
            const float base = HasRest() ? restMean_[i] : p.baseline;
            std::vector<float> deltas;
            std::vector<int> holds;
            for (const Rep &r : reps_[i]) {
                deltas.push_back(below ? (base - r.peak) : (r.peak - base));
                holds.push_back(r.holdMs);
            }
            std::sort(deltas.begin(), deltas.end());
            std::sort(holds.begin(), holds.end());
            const float sd = HasRest() ? restStd_[i] : 0.0f;
            const float need = std::max(MinDelta(g), 3.0f * sd);
            // Calibracion GRADUADA (100 % / 65 % / 35 % del movimiento de la persona): el umbral se fija a partir de la
            // repeticion MAS DEBIL que si se separa del reposo (>= need), de modo que su movimiento ligero tambien lo active.
            // Una repeticion que se queda corta se ignora (se cae al nivel siguiente); si ninguna llega, el gesto se desactiva.
            float delta = 0.0f;
            for (float d : deltas) {  // `deltas` va de menor a mayor: la primera valida es la mas debil
                if (d >= need) {
                    delta = d;
                    break;
                }
            }
            if (delta >= need) {
                p.enabled = true;  // calibrado con exito (los gestos que requieren calibracion arrancan desactivados)
                p.baseline = base;
                // Margen sobre el ruido en reposo: el umbral queda >= 4 sigmas (hasta el 80 % de la amplitud) por encima del
                // reposo y la liberacion >= 2 sigmas, para que el temblor o el ruido de landmarks no lo crucen solos.
                const float actFrac = sd > 0 ? std::max(0.55f, std::min(0.80f, 4.0f * sd / delta)) : 0.55f;
                const float relFrac = sd > 0 ? std::max(0.30f, std::min(actFrac - 0.15f, 2.0f * sd / delta)) : 0.30f;
                p.activationThreshold = base + dir * actFrac * delta;
                p.releaseThreshold = base + dir * relFrac * delta;
                // holdMs personal: si la persona solo mantiene el gesto un rato corto, el de la plantilla (300 ms) no se
                // alcanzaria nunca. Solo se BAJA (nunca se sube: seria mas lento), con un suelo por gesto.
                const int medHold = holds[holds.size() / 2];
                if (medHold > 0) {
                    const int wanted = std::max(HoldFloorMs(g), static_cast<int>(std::lround(0.6f * medHold)));
                    p.holdMs = std::min(p.holdMs, wanted);
                }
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
        reps_[i].clear();
    }
}

}  // namespace motionaccess
