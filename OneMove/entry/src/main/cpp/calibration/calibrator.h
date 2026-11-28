#ifndef MOTIONACCESS_CALIBRATION_CALIBRATOR_H
#define MOTIONACCESS_CALIBRATION_CALIBRATOR_H

// Calibracion individual (C++ puro). Flujo: Start("REST") + varias Capture() con el usuario quieto; luego
// Start(<gesto>) + varias Capture() repitiendo el movimiento; Finish() devuelve los parametros por gesto.
// Cada Capture() analiza una ventana de los ULTIMOS ~1,5 s de fotogramas ya procesados (no espera a la camara).
// No hay diagnostico medico: solo se ajustan umbrales a lo que la persona puede hacer. Un gesto cuyo
// movimiento no se separa con claridad del reposo se DESACTIVA (poco fiable) en vez de dejar un umbral inventado.

#include <cstdint>
#include <deque>
#include <string>
#include <vector>

#include "gestures/gesture_tracker.h"

namespace motionaccess {

struct CaptureResult {
    std::string gesture;
    int samplesCollected = 0;  // capturas validas acumuladas para el gesto actual
    float quality = 0;         // 0..1: fraccion de fotogramas con rostro x separacion respecto al reposo
    bool trackingOk = false;
};

class Calibrator {
public:
    static constexpr int kWindowMs = 1500;
    static constexpr int kMinFrames = 5;  // fotogramas validos minimos para aceptar una captura
    // El pico de una repeticion es el mejor valor que se MANTIENE esta duracion, no uno instantaneo: en uso el gesto debe
    // sostenerse holdMs, y un espasmo o parpadeo suelto no debe inflar el umbral. Menor que los suelos de holdMs (250 ms).
    static constexpr int kSustainMs = 200;

    // Alimentar con las senales CRUDAS (ComputeSignals) de cada fotograma.
    void Observe(int64_t timestampMs, bool tracking, const float signals[kGestureCount]);

    // `name` = "REST" o un gesto conocido. Devuelve 0, o -4 si el gesto no se conoce.
    int Start(const std::string &name);
    // `windowMs` > 0 limita el analisis a los ultimos windowMs ms (calibracion graduada: solo la meseta mantenida, sin el
    // movimiento anterior); 0 = toda la ventana (kWindowMs).
    CaptureResult Capture(int windowMs = 0);
    bool Active() const { return mode_ != Mode::None; }
    bool InRest() const { return mode_ == Mode::Rest; }
    bool InGesture() const { return mode_ == Mode::Gesture; }
    Gesture Current() const { return current_; }

    // Calcula los parametros calibrados a partir de `current`. No modifica `current`. Termina la sesion.
    void Finish(const GestureParams current[kGestureCount], GestureParams out[kGestureCount]);
    void Cancel();

    // Para pruebas / UI de depuracion
    bool HasRest() const { return restCaptures_ > 0; }
    float RestMean(Gesture g) const { return restMean_[static_cast<int>(g)]; }
    float RestStd(Gesture g) const { return restStd_[static_cast<int>(g)]; }

private:
    enum class Mode { None, Rest, Gesture };
    struct Frame {
        int64_t ts = 0;
        bool ok = false;
        float s[kGestureCount] = {};
    };

    std::deque<Frame> window_;
    Mode mode_ = Mode::None;
    Gesture current_ = Gesture::HeadLeft;

    int restCaptures_ = 0;
    float restMean_[kGestureCount] = {};
    float restStd_[kGestureCount] = {};
    // Una repeticion capturada: el mejor valor que la persona MANTUVO (kSustainMs) y cuanto tiempo mantuvo el gesto.
    struct Rep {
        float peak = 0;
        int holdMs = 0;
    };
    std::vector<Rep> reps_[kGestureCount];
};

}  // namespace motionaccess

#endif  // MOTIONACCESS_CALIBRATION_CALIBRATOR_H
