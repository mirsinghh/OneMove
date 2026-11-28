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
        case Gesture::HeadUpLeft: return "HEAD_UP_LEFT";
        case Gesture::HeadUpRight: return "HEAD_UP_RIGHT";
        case Gesture::HeadDownLeft: return "HEAD_DOWN_LEFT";
        case Gesture::HeadDownRight: return "HEAD_DOWN_RIGHT";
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
           g == Gesture::GazeLeft || g == Gesture::GazeRight || g == Gesture::GazeUp || g == Gesture::HeadUpLeft ||
           g == Gesture::HeadUpRight || g == Gesture::HeadDownLeft || g == Gesture::HeadDownRight;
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
        case Gesture::HeadUpLeft:
        case Gesture::HeadUpRight:
        case Gesture::HeadDownLeft:
        case Gesture::HeadDownRight:
            // Ambos ejes deben pasar el umbral (min de los dos): un poco menor que el de un giro puro, porque pedir
            // 15 grados a la vez en dos ejes es mucho. Desactivadas hasta calibrar (el reposo de la inclinacion varia).
            p.baseline = 0.0f; p.activationThreshold = 10.0f; p.releaseThreshold = 5.0f;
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
    // Ojo del usuario: con imagen en espejo el ojo B (a la derecha de la imagen) es el DERECHO del usuario.
    const float earUserRight = imageMirrored ? f.earB : f.earA;
    const float earUserLeft = imageMirrored ? f.earA : f.earB;
    out[static_cast<int>(Gesture::WinkLeft)] = earUserRight - earUserLeft;   // izquierdo cerrado, derecho abierto
    out[static_cast<int>(Gesture::WinkRight)] = earUserLeft - earUserRight;
    const float userGazeH = imageMirrored ? f.gazeH : -f.gazeH;              // + = hacia la derecha del usuario
    out[static_cast<int>(Gesture::GazeLeft)] = -userGazeH;
    out[static_cast<int>(Gesture::GazeRight)] = userGazeH;
    out[static_cast<int>(Gesture::GazeUp)] = -f.gazeV;
    // Diagonales: el menor de los dos componentes (solo es positivo si ambos lo son).
    const float left = out[static_cast<int>(Gesture::HeadLeft)], right = out[static_cast<int>(Gesture::HeadRight)];
    const float up = out[static_cast<int>(Gesture::HeadUp)], down = out[static_cast<int>(Gesture::HeadDown)];
    out[static_cast<int>(Gesture::HeadUpLeft)] = std::min(left, up);
    out[static_cast<int>(Gesture::HeadUpRight)] = std::min(right, up);
    out[static_cast<int>(Gesture::HeadDownLeft)] = std::min(left, down);
    out[static_cast<int>(Gesture::HeadDownRight)] = std::min(right, down);
}

namespace {

// Los dos gestos de eje que componen una diagonal (a, b); false si `d` no es diagonal.
bool DiagonalComponents(Gesture d, Gesture *a, Gesture *b)
{
    switch (d) {
        case Gesture::HeadUpLeft: *a = Gesture::HeadLeft; *b = Gesture::HeadUp; return true;
        case Gesture::HeadUpRight: *a = Gesture::HeadRight; *b = Gesture::HeadUp; return true;
        case Gesture::HeadDownLeft: *a = Gesture::HeadLeft; *b = Gesture::HeadDown; return true;
        case Gesture::HeadDownRight: *a = Gesture::HeadRight; *b = Gesture::HeadDown; return true;
        default: return false;
    }
}

}  // namespace

bool GestureTracker::DiagonalIn(Gesture g, GestureState s) const
{
    for (int i = 0; i < kGestureCount; ++i) {
        Gesture a, b;
        if (!DiagonalComponents(static_cast<Gesture>(i), &a, &b)) continue;
        if ((a == g || b == g) && params_[i].enabled && state_[i].state == s) return true;
    }
    return false;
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
            // Se reinicia todo, pero un gesto que estaba en reposo o a medias (sin haber disparado) sigue armado: si la
            // cara se pierde en pleno giro (de perfil) y vuelve aun girada, el giro deliberado no se pierde. Uno que ya
            // disparo (Confirmed/Cooldown) vuelve desarmado: no se repite sin pasar por reposo.
            for (auto &s : state_) {
                const bool keep = s.armed && (s.state == GestureState::Idle || s.state == GestureState::Candidate);
                s = PerGesture();
                s.armed = keep;
            }
            haveSmoothed_ = false;
        }
        lastTs_ = ts;
        return;
    }

    float raw[kGestureCount];
    ComputeSignals(obs.features, obs.imageMirrored, raw);

    // Tras una pausa larga sin rostro ya no se puede dar por hecho que seguia en reposo: hay que verlo de nuevo.
    if (lost_ && anyValid_ && ts - lastValidTs_ > kRearmAfterLossMs) {
        for (auto &s : state_) s.armed = false;
    }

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

    // Una sola senal a la vez. Dueno = el gesto en curso (candidato/confirmado) que empezo antes. Sin dueno, de los que
    // empezarian en este fotograma gana el que mas supera su umbral (|valor - reposo| / |umbral - reposo|).
    int owner = -1;
    int64_t ownerStart = 0;
    for (int i = 0; i < kGestureCount; ++i) {
        const PerGesture &st = state_[i];
        if (params_[i].enabled && (st.state == GestureState::Candidate || st.state == GestureState::Confirmed) &&
            (owner < 0 || st.startMs < ownerStart)) {
            owner = i;
            ownerStart = st.startMs;
        }
    }
    int winner = -1;
    if (owner < 0) {
        float best = -1.0f;
        for (int i = 0; i < kGestureCount; ++i) {
            const GestureParams &p = params_[i];
            if (!p.enabled || state_[i].state != GestureState::Idle || !state_[i].armed) continue;
            const bool below = GestureActivatesBelow(static_cast<Gesture>(i));
            const bool active = below ? smoothed_[i] <= p.activationThreshold : smoothed_[i] >= p.activationThreshold;
            if (!active) continue;
            const float ratio = std::fabs(smoothed_[i] - p.baseline) / std::max(1e-6f, std::fabs(p.activationThreshold - p.baseline));
            if (ratio > best) {
                best = ratio;
                winner = i;
            }
        }
    }
    for (int i = 0; i < kGestureCount; ++i) Step(i, smoothed_[i], ts, events, owner < 0 && i == winner);
}

namespace {

// Gestos que se pueden repetir con un nuevo pico sin volver al reposo: los de eje de la cabeza (navegacion). Ojos y boca no:
// cerrar los ojos dos veces seguidas son parpadeos, y la boca se mueve sola al hablar.
bool RepeatsOnNewPeak(Gesture g)
{
    return g == Gesture::HeadLeft || g == Gesture::HeadRight || g == Gesture::HeadUp || g == Gesture::HeadDown;
}

}  // namespace

GestureEventOut GestureTracker::MakeEvent(int idx, const PerGesture &st, int64_t ts) const
{
    const GestureParams &p = params_[idx];
    GestureEventOut ev;
    ev.gesture = static_cast<Gesture>(idx);
    ev.durationMs = static_cast<int>(ts - st.startMs);
    ev.timestampMs = ts;
    const float span = std::max(1e-6f, std::fabs(p.activationThreshold - p.baseline));
    const float excess = std::fabs(st.peak - p.activationThreshold);
    ev.confidence = std::min(1.0f, 0.5f + 0.5f * excess / span);
    ev.voluntaryFeatures = VoluntaryFeaturesFor(idx, st, ts);
    ev.voluntary = VoluntaryScore(voluntaryModel_, ev.voluntaryFeatures);
    return ev;
}

void GestureTracker::Step(int idx, float value, int64_t ts, std::vector<GestureEventOut> *events, bool allowStart)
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

    if (s.state == GestureState::Idle && released) s.armed = true;

    switch (s.state) {
        case GestureState::Idle:
            if (active && s.armed && !allowStart) {
                s.armed = false;  // forma parte del movimiento de otro gesto: no cuenta, y no debe salir como eco despues
                break;
            }
            if (active && s.armed) {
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
                s.armed = true;  // acaba de estar en reposo
                break;
            }
            if (more(value, s.peak)) s.peak = value;
            if (ts - s.startMs >= p.holdMs) {
                // Un gesto de eje que forma parte de una diagonal en curso espera a que se resuelva: si la diagonal se
                // confirma, este se consume en silencio (un movimiento = un evento); si se aborta, sigue y dispara.
                if (DiagonalIn(g, GestureState::Candidate)) break;
                const bool consumed = DiagonalIn(g, GestureState::Confirmed);
                s.state = GestureState::Confirmed;
                s.lastEventMs = ts;
                if (events != nullptr && !consumed) events->push_back(MakeEvent(idx, s, ts));
            }
            break;
        case GestureState::Confirmed:
            if (more(value, s.peak)) s.peak = value;
            if (RepeatsOnNewPeak(g) && !released) {
                // "Derecha, derecha" seguidos sin pasar por el centro: tras una bajada clara (>= 30 % de la amplitud, minimo
                // 5 grados) y una subida de la misma magnitud se cuenta otro gesto, con al menos kRepeatMinMs desde el
                // anterior. Un giro mantenido con temblor no baja tanto, y por eso sigue siendo un solo evento.
                const float amp = std::fabs(s.peak - p.baseline);
                const float depth = std::max(kRepeatMinDepth, kRepeatDepthFrac * amp);
                const float dip = below ? (value - s.peak) : (s.peak - value);  // cuanto menos activo que el pico
                if (!s.inDip) {
                    if (dip >= depth) {
                        s.inDip = true;
                        s.valley = value;
                        s.valleyMs = ts;
                    }
                } else {
                    if (more(s.valley, value)) {  // aun mas abajo: el valle es el valor menos activo
                        s.valley = value;
                        s.valleyMs = ts;
                    }
                    const float rise = below ? (s.valley - value) : (value - s.valley);
                    if (rise >= depth) {
                        s.inDip = false;  // la subida se resuelve ahora: o es una repeticion, o se descarta (no queda pendiente)
                        s.peak = value;
                        if (ts - s.lastEventMs >= kRepeatMinMs) {
                            PerGesture again = s;
                            again.startMs = s.valleyMs;
                            onsets_[idx].push_back(s.valleyMs);
                            if (events != nullptr) events->push_back(MakeEvent(idx, again, ts));
                            s.lastEventMs = ts;
                        }
                    }
                }
            }
            if (released) {
                s.inDip = false;
                s.state = GestureState::Cooldown;
                s.releasedMs = ts;
            }
            break;
        case GestureState::Cooldown:
            if (ts - s.releasedMs >= p.cooldownMs && released) {
                s = PerGesture();
                s.armed = true;
            }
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
        case Gesture::HeadUpLeft: return Gesture::HeadUpRight;
        case Gesture::HeadUpRight: return Gesture::HeadUpLeft;
        case Gesture::HeadDownLeft: return Gesture::HeadDownRight;
        case Gesture::HeadDownRight: return Gesture::HeadDownLeft;
        default: return g;
    }
}

float Clamp01(float v)
{
    return std::max(0.0f, std::min(1.0f, v));
}

// Familias de senales que se mueven JUNTAS por la propia mecanica de la cara y del modelo de landmarks, no porque la
// persona haga otra cosa a la vez: al girar la cabeza cambian un poco el EAR/MAR medidos (perspectiva) y el iris; al
// cerrar un ojo cambian la asimetria y la mirada. Dentro de una familia no cuenta como "otro movimiento".
enum class Family { Head, Eye, Mouth };

Family FamilyOf(Gesture g)
{
    switch (g) {
        case Gesture::HeadLeft:
        case Gesture::HeadRight:
        case Gesture::HeadUp:
        case Gesture::HeadDown:
        case Gesture::HeadUpLeft:
        case Gesture::HeadUpRight:
        case Gesture::HeadDownLeft:
        case Gesture::HeadDownRight: return Family::Head;
        case Gesture::MouthOpen: return Family::Mouth;
        default: return Family::Eye;  // EyesClosed, WinkLeft/Right, GazeLeft/Right/Up
    }
}

// true si la senal de `other` no debe contar como "otro movimiento" al valorar un evento de `g`.
bool Coupled(Gesture g, Gesture other)
{
    if (FamilyOf(g) == FamilyOf(other)) return true;
    // Al girar la cabeza TODAS las medidas de ojos (apertura, asimetria entre ojos, iris) cambian por perspectiva y porque
    // la malla se degrada con el angulo: medido en el telefono, `worst=EYES_CLOSED` en todos los giros deliberados que el
    // filtro descartaba. No es otra accion del paciente, asi que un gesto de cabeza no cuenta las senales de ojos. Tampoco la
    // boca (los 4 giros que seguian descartados tenian `worst=MOUTH_OPEN`): con una sola senal a la vez, lo que se mueva
    // mientras dura un giro ya no puede disparar nada por su cuenta.
    return FamilyOf(g) == Family::Head && (FamilyOf(other) == Family::Eye || FamilyOf(other) == Family::Mouth);
}

// Desviacion tipica del RUIDO de la senal respecto a su tendencia lineal en la ventana (minimos cuadrados sobre el
// tiempo). Una rampa limpia (un giro que sube) tiene ruido ~0; una oscilacion o un temblor, alto.
float DetrendedStd(const std::vector<double> &t, const std::vector<double> &s)
{
    const double n = static_cast<double>(s.size());
    double tm = 0, sm = 0;
    for (size_t i = 0; i < s.size(); ++i) {
        tm += t[i];
        sm += s[i];
    }
    tm /= n;
    sm /= n;
    double stt = 0, sts = 0;
    for (size_t i = 0; i < s.size(); ++i) {
        stt += (t[i] - tm) * (t[i] - tm);
        sts += (t[i] - tm) * (s[i] - sm);
    }
    const double slope = stt > 1e-9 ? sts / stt : 0.0;
    double var = 0;
    for (size_t i = 0; i < s.size(); ++i) {
        const double r = s[i] - (sm + slope * (t[i] - tm));
        var += r * r;
    }
    return static_cast<float>(std::sqrt(var / n));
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

    // 1 instability: RUIDO de la senal alrededor de su tendencia en la ventana (desviacion tipica de los residuos de
    // un ajuste lineal) respecto a la amplitud del gesto. Un giro limpio sube de forma suave y casi no tiene ruido (antes
    // se medio la desviacion total, que incluia la propia subida y marcaba como "inestable" cualquier giro claro); una
    // oscilacion o un temblor si.
    if (win.size() >= 3) {
        std::vector<double> t, v;
        t.reserve(win.size());
        v.reserve(win.size());
        for (const HistoryFrame *h : win) {
            t.push_back(static_cast<double>(h->ts - win.front()->ts));
            v.push_back(h->s[idx]);
        }
        // Respecto a la amplitud ALCANZADA (no solo al umbral): un giro grande tiene mas ruido absoluto (la estimacion
        // del giro se degrada con el angulo) y no por eso es inestable.
        const float amplitude = std::max(span, std::fabs(s.peak - p.baseline));
        f.v[1] = Clamp01(DetrendedStd(t, v) / amplitude);
    }

    // 2 recentOnsets: inicios previos de este gesto en los kOnsetWindowMs anteriores al actual; los del gesto contrario
    // (mirar a un lado y a otro, hablar moviendo la cabeza) cuentan la mitad.
    const Gesture mirror = MirrorOf(static_cast<Gesture>(idx));
    float prior = 0;
    for (int64_t t : onsets_[idx]) {
        if (t < s.startMs && s.startMs - t <= kOnsetWindowMs) prior += 1.0f;
    }
    if (static_cast<int>(mirror) != idx) {
        for (int64_t t : onsets_[static_cast<int>(mirror)]) {
            if (t < s.startMs && s.startMs - t <= kOnsetWindowMs) prior += 0.5f;
        }
    }
    f.v[2] = std::min(prior, 4.0f) / 4.0f;

    // 3 otherMotion: cuanto se mueven las demas senales en la ventana = rango (max - min) / amplitud de esa senal, con
    // una zona muerta (kOtherDeadband) que absorbe el ruido de los landmarks y el acoplamiento normal. Se ignoran las
    // senales acopladas con esta (Coupled) y las que aun no estan calibradas (su ruido no es movimiento). Antes se sumaba
    // la variacion total por segundo, que el ruido solo ya saturaba (otroMovimiento = 100 % en casi todos los gestos reales).
    float worst = 0;
    if (win.size() >= 2) {
        constexpr float kOtherDeadband = 0.35f;
        for (int j = 0; j < kGestureCount; ++j) {
            if (j == idx || Coupled(static_cast<Gesture>(idx), static_cast<Gesture>(j))) continue;
            if (!params_[j].enabled && GestureNeedsCalibration(static_cast<Gesture>(j))) continue;
            float lo = win.front()->s[j], hi = lo;
            for (const HistoryFrame *h : win) {
                lo = std::min(lo, h->s[j]);
                hi = std::max(hi, h->s[j]);
            }
            const float spanJ = std::max(1e-6f, std::fabs(params_[j].activationThreshold - params_[j].baseline));
            const float m = std::max(0.0f, (hi - lo) / spanJ - kOtherDeadband) / (1.0f - kOtherDeadband);
            if (m > worst) {
                worst = m;
                f.worstSignal = j;
            }
        }
    }
    f.v[3] = Clamp01(worst);
    return f;
}

}  // namespace motionaccess
