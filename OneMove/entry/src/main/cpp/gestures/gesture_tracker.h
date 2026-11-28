#ifndef MOTIONACCESS_GESTURES_GESTURE_TRACKER_H
#define MOTIONACCESS_GESTURES_GESTURE_TRACKER_H

// C++ puro (sin dependencias de OpenHarmony). Convierte rasgos por fotograma en EVENTOS de gesto:
//   rasgos -> senales -> EMA -> maquina de estados IDLE -> CANDIDATE -> CONFIRMED -> COOLDOWN -> IDLE
// con histeresis (umbral de activacion distinto del de liberacion), duracion minima (holdMs), cooldown y
// puerta de calidad (rostro perdido => se reinicia todo y no hay eventos). Un gesto mantenido genera UN solo
// evento. Emite gestos, nunca acciones del sistema.
//
// Unidades de las senales (lo que significan baseline / activationThreshold / releaseThreshold):
//   HEAD_LEFT / HEAD_RIGHT : giro estimado de la cabeza en GRADOS hacia ese lado, visto desde el USUARIO.
//   MOUTH_OPEN             : MAR = apertura de labios internos / ancho de boca (sin unidades).
//   EYES_CLOSED            : EAR del ojo MAS ABIERTO (sin unidades); se activa por DEBAJO del umbral.
//   WINK_LEFT / WINK_RIGHT : asimetria de apertura = (EAR del ojo contrario - EAR del ojo guiñado); un guiño da ~0.15-0.2,
//                            un parpadeo normal (los dos ojos a la vez) da ~0. Es el ojo del USUARIO.
//   GAZE_LEFT/RIGHT/UP     : desplazamiento del iris respecto a las esquinas del ojo, en semianchos de ojo (sin
//                            unidades); NO depende del giro de la cabeza. Experimental: requiere calibrar.
//   HEAD_UP / HEAD_DOWN    : inclinacion estimada de la cabeza en GRADOS hacia arriba / abajo. Su reposo depende de
//                            la persona y del angulo del telefono, asi que NO tienen umbral fiable sin calibrar
//                            (GestureNeedsCalibration): el motor los arranca desactivados.
//   HEAD_UP_LEFT / UP_RIGHT / DOWN_LEFT / DOWN_RIGHT : diagonales, en GRADOS = el MENOR de los dos componentes
//                            (p. ej. UP_LEFT = min(HEAD_LEFT, HEAD_UP)): solo se activa si ambos ejes pasan el umbral. Arrancan
//                            desactivados (dependen del reposo de la inclinacion). Mientras una diagonal esta pendiente o
//                            confirmada, los gestos de eje que la componen esperan o se consumen en silencio, de modo que un
//                            solo movimiento da un solo evento.
// UNA SENAL A LA VEZ: mientras un gesto esta en curso (candidato o confirmado) ningun otro puede empezar. Gana el que empezo antes
// y, si dos empiezan en el mismo fotograma, el que mas supera su umbral. Un gesto bloqueado queda desarmado: debe volver a verse
// en reposo antes de poder disparar (no sale como eco cuando termina el otro).
// Los valores por defecto son PROVISIONALES: salen de pruebas informales, no de una poblacion.

#include <cstdint>
#include <deque>
#include <string>
#include <vector>

#include "gestures/face_features.h"
#include "gestures/voluntary_model.h"

namespace motionaccess {

enum class Gesture : int {
    HeadLeft = 0, HeadRight = 1, MouthOpen = 2, EyesClosed = 3, HeadUp = 4, HeadDown = 5,
    WinkLeft = 6, WinkRight = 7, GazeLeft = 8, GazeRight = 9, GazeUp = 10,
    // Diagonales de la cabeza: giro lateral Y inclinacion a la vez. Senal = min(componente horizontal, vertical).
    HeadUpLeft = 11, HeadUpRight = 12, HeadDownLeft = 13, HeadDownRight = 14
};
constexpr int kGestureCount = 15;

const char *GestureName(Gesture g);                         // "HEAD_LEFT", ...
bool GestureFromName(const std::string &name, Gesture *g);  // false si no se conoce

// true si el gesto se activa cuando la senal BAJA del umbral (solo EYES_CLOSED).
bool GestureActivatesBelow(Gesture g);

// true si el valor de reposo de la senal depende de cada persona/montaje: arrancan desactivados hasta calibrar.
bool GestureNeedsCalibration(Gesture g);

struct GestureParams {
    bool enabled = true;
    float baseline = 0;              // valor de la senal en reposo
    float activationThreshold = 0;   // la senal lo cruza => candidato
    float releaseThreshold = 0;      // la senal vuelve a este lado => liberado (histeresis)
    int holdMs = 300;                // tiempo minimo mantenido para confirmar
    int cooldownMs = 800;            // tiempo minimo tras liberar antes de poder repetir
};

GestureParams DefaultParams(Gesture g);

// Senales crudas (una por gesto) a partir de los rasgos. `imageMirrored` como en ClassifyInstant.
void ComputeSignals(const FaceFeatures &f, bool imageMirrored, float out[kGestureCount]);

struct FrameObservation {
    int64_t timestampMs = 0;  // reloj monotono del productor
    bool tracking = false;    // hay rostro con calidad suficiente en este fotograma
    FaceFeatures features;
    bool imageMirrored = true;
};

struct GestureEventOut {
    Gesture gesture = Gesture::HeadLeft;
    float confidence = 0;  // puntuacion 0.5..1 segun cuanto supera el umbral (no es una probabilidad)
    int durationMs = 0;
    int64_t timestampMs = 0;
    // Probabilidad estimada (0..1) de que sea un gesto DELIBERADO y no un movimiento natural (voluntary_model.h).
    // El tracker SIEMPRE emite el evento: filtrar por esta puntuacion es decision del llamador.
    float voluntary = 1.0f;
    VoluntaryFeatures voluntaryFeatures;  // rasgos con los que se calculo (para registrar y entrenar)
};

enum class GestureState : int { Idle = 0, Candidate = 1, Confirmed = 2, Cooldown = 3 };

class GestureTracker {
public:
    GestureTracker();

    void SetParams(Gesture g, const GestureParams &p);
    const GestureParams &Params(Gesture g) const { return params_[static_cast<int>(g)]; }
    void SetEnabled(Gesture g, bool enabled);

    // Procesa un fotograma y anade a `events` los eventos que se confirman en el.
    void Update(const FrameObservation &obs, std::vector<GestureEventOut> *events);

    // true tras `lostGraceMs` sin rostro valido; vuelve a false con el primer fotograma valido.
    bool TrackingLost() const { return lost_; }
    float Signal(Gesture g) const { return smoothed_[static_cast<int>(g)]; }
    GestureState State(Gesture g) const { return state_[static_cast<int>(g)].state; }
    void Reset();

    void SetVoluntaryModel(const VoluntaryModel &m) { voluntaryModel_ = m; }
    const VoluntaryModel &GetVoluntaryModel() const { return voluntaryModel_; }

    static constexpr int kHistoryMs = 5000;        // ventana de senal suavizada que se conserva
    static constexpr int kOnsetWindowMs = 3000;    // "inicios recientes" del mismo gesto
    static constexpr int kLostGraceMs = 400;   // un fallo suelto del detector no pausa los gestos
    // Repeticion sin volver al reposo (gestos de eje de la cabeza): bajada y subida >= max(5 grados, 30 % de la amplitud), y
    // al menos 0,4 s desde el evento anterior.
    static constexpr float kRepeatMinDepth = 5.0f;
    static constexpr float kRepeatDepthFrac = 0.30f;
    static constexpr int kRepeatMinMs = 400;
    static constexpr int kRearmAfterLossMs = 2000;  // sin rostro mas que esto: cada gesto debe volver a verse en reposo
    static constexpr float kEmaTauMs = 50.0f;  // constante de tiempo del EMA (independiente del FPS)
    static constexpr int kMaxGapMs = 500;      // un hueco mayor reinicia el filtro

private:
    struct PerGesture {
        GestureState state = GestureState::Idle;
        int64_t startMs = 0;      // inicio del candidato
        int64_t releasedMs = 0;   // cuando paso a cooldown
        float peak = 0;           // valor mas extremo desde el inicio
        // Un gesto solo puede empezar despues de ver su senal EN REPOSO (lado "liberado") desde que hay seguimiento. Evita
        // eventos fantasma cuando el rostro aparece, o se recupera tras perderlo, con la cabeza ya girada o los ojos ya
        // cerrados: no hubo ningun movimiento, solo una primera observacion ya "activa".
        bool armed = false;
        // Repeticion sin volver al reposo (solo gestos de eje de la cabeza): tras la bajada clara de la senal y una nueva
        // subida se cuenta otro gesto aunque nunca se cruzara el umbral de liberacion (dos giros seguidos a la derecha).
        bool inDip = false;
        float valley = 0;         // valor menos activo desde el pico, mientras dura la bajada
        int64_t valleyMs = 0;
        int64_t lastEventMs = 0;  // ultimo evento de este gesto (confirmacion o repeticion)
    };

    struct HistoryFrame {
        int64_t ts = 0;
        float s[kGestureCount] = {};
    };

    // `allowStart`: false si otro gesto esta en curso (o gana el empate este fotograma): este no puede empezar.
    void Step(int idx, float value, int64_t ts, std::vector<GestureEventOut> *events, bool allowStart);
    // Crea el evento de `idx` con los rasgos de la ventana desde `st.startMs`.
    GestureEventOut MakeEvent(int idx, const PerGesture &st, int64_t ts) const;
    // true si alguna diagonal ACTIVADA que contiene al gesto de eje `g` esta en el estado `s`.
    bool DiagonalIn(Gesture g, GestureState s) const;
    VoluntaryFeatures VoluntaryFeaturesFor(int idx, const PerGesture &s, int64_t ts) const;

    GestureParams params_[kGestureCount];
    PerGesture state_[kGestureCount];
    float smoothed_[kGestureCount] = {};
    bool haveSmoothed_ = false;
    int64_t lastTs_ = 0;
    int64_t lastValidTs_ = 0;
    bool anyValid_ = false;
    bool lost_ = true;  // hasta el primer fotograma valido no hay seguimiento
    std::deque<HistoryFrame> history_;            // senal suavizada reciente (para los rasgos de voluntariedad)
    std::deque<int64_t> onsets_[kGestureCount];   // cuando empezo cada candidato recientemente
    VoluntaryModel voluntaryModel_;
};

}  // namespace motionaccess

#endif  // MOTIONACCESS_GESTURES_GESTURE_TRACKER_H
