// Pruebas de gestures/gesture_tracker con secuencias SINTETICAS de rasgos (sin datos biometricos).
// Se simula un flujo de fotogramas a un FPS dado y se comprueban los eventos emitidos.

#include <cstdint>
#include <vector>

#include "common/mini_test.h"
#include "gestures/gesture_tracker.h"

using namespace motionaccess;

namespace {

struct Sim {
    GestureTracker tracker;
    std::vector<GestureEventOut> events;
    int64_t t = 1000;
    int fps = 30;
    bool mirrored = true;

    FaceFeatures Face(float yaw, float mar, float ear) const
    {
        FaceFeatures f;
        f.valid = true;
        f.eyeDistance = 100;
        f.yawDeg = yaw;
        f.mar = mar;
        f.earA = ear;
        f.earB = ear;
        return f;
    }

    // Mantiene los rasgos `ms` milisegundos.
    void Hold(float yaw, float mar, float ear, int ms, bool tracking = true)
    {
        const int step = 1000 / fps;
        for (int e = 0; e < ms; e += step) {
            FrameObservation o;
            o.timestampMs = t;
            o.tracking = tracking;
            o.features = tracking ? Face(yaw, mar, ear) : FaceFeatures();
            o.imageMirrored = mirrored;
            tracker.Update(o, &events);
            t += step;
        }
    }
    void Rest(int ms) { Hold(0, 0.02f, 0.30f, ms); }

    int Count(Gesture g) const
    {
        int n = 0;
        for (const auto &e : events) n += (e.gesture == g);
        return n;
    }
};

void test_head_right_held_emits_one_event()
{
    Sim s;
    s.Rest(500);
    s.Hold(30, 0.02f, 0.30f, 3000);  // mirado hacia la derecha de la imagen, imagen en espejo => HEAD_RIGHT
    s.Rest(500);
    CHECK(s.events.size() == 1);
    CHECK(s.Count(Gesture::HeadRight) == 1);
    CHECK(s.events[0].durationMs >= 300 && s.events[0].durationMs < 400);
    CHECK(s.events[0].confidence >= 0.5f && s.events[0].confidence <= 1.0f);
}

void test_mirror_flag_swaps_left_right()
{
    Sim a;
    a.mirrored = true;
    a.Rest(300);
    a.Hold(-30, 0.02f, 0.30f, 1000);
    CHECK(a.Count(Gesture::HeadLeft) == 1 && a.Count(Gesture::HeadRight) == 0);

    Sim b;
    b.mirrored = false;
    b.Rest(300);
    b.Hold(-30, 0.02f, 0.30f, 1000);
    CHECK(b.Count(Gesture::HeadRight) == 1 && b.Count(Gesture::HeadLeft) == 0);
}

// ---- Armado: un gesto solo puede empezar tras ver la senal en reposo ----
void test_face_first_seen_mid_turn_does_not_fire_until_it_returns_to_rest()
{
    Sim s;
    s.Hold(30, 0.02f, 0.30f, 2000);  // la cara aparece (o el programa arranca) con la cabeza ya girada
    CHECK(s.events.empty());          // sin haber visto reposo no hubo ningun movimiento
    s.Rest(600);
    s.Hold(30, 0.02f, 0.30f, 1000);  // ahora si: reposo -> giro
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_face_regained_while_still_turned_does_not_fire()
{
    Sim s;
    s.Rest(500);
    s.Hold(30, 0.02f, 0.30f, 800);               // giro confirmado (1 evento)
    CHECK(s.Count(Gesture::HeadRight) == 1);
    s.Hold(0, 0, 0, 1500, false);                // el rostro se pierde (de perfil) > gracia: se reinicia todo
    CHECK(s.tracker.TrackingLost());
    s.Hold(30, 0.02f, 0.30f, 2000);              // reaparece con la cabeza todavia girada
    CHECK(s.Count(Gesture::HeadRight) == 1);      // no es un giro nuevo
}

void test_long_absence_requires_seeing_rest_again()
{
    Sim s;
    s.Rest(500);                                  // en reposo y armado
    s.Hold(0, 0, 0, 3000, false);                 // se va 3 s (> kRearmAfterLossMs)
    s.Hold(30, 0.02f, 0.30f, 2000);               // vuelve con la cabeza girada: no es un giro
    CHECK(s.events.empty());
    s.Rest(600);
    s.Hold(30, 0.02f, 0.30f, 800);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_gesture_after_arming_still_fires_normally_and_repeats_after_rest()
{
    Sim s;
    s.Rest(500);
    s.Hold(30, 0.02f, 0.30f, 800);
    s.Rest(1200);
    s.Hold(30, 0.02f, 0.30f, 800);
    CHECK(s.Count(Gesture::HeadRight) == 2);
}

void test_short_head_turn_below_hold_is_ignored()
{
    Sim s;
    s.Rest(300);
    s.Hold(30, 0.02f, 0.30f, 150);  // menos que holdMs (300)
    s.Rest(1000);
    CHECK(s.events.empty());
}

void test_natural_blink_does_not_trigger_eyes_closed()
{
    Sim s;
    s.Rest(500);
    s.Hold(0, 0.02f, 0.08f, 200);  // parpadeo de ~200 ms
    s.Rest(500);
    s.Hold(0, 0.02f, 0.08f, 250);
    s.Rest(500);
    CHECK(s.Count(Gesture::EyesClosed) == 0);
}

void test_sustained_eye_closure_triggers_once()
{
    Sim s;
    s.Rest(500);
    s.Hold(0, 0.02f, 0.08f, 2500);
    s.Rest(500);
    CHECK(s.Count(Gesture::EyesClosed) == 1);
    CHECK(s.events[0].durationMs >= 600);
}

void test_mouth_open_once_even_if_kept_open()
{
    Sim s;
    s.Rest(500);
    s.Hold(0, 0.6f, 0.30f, 5000);
    CHECK(s.Count(Gesture::MouthOpen) == 1);
}

void test_hysteresis_no_repeat_when_signal_jitters_near_threshold()
{
    Sim s;
    s.Rest(300);
    // Oscila entre 13 y 17 grados alrededor del umbral de activacion (15), siempre por encima del de liberacion (8).
    for (int i = 0; i < 60; ++i) s.Hold((i % 2 == 0) ? 17.0f : 13.0f, 0.02f, 0.30f, 100);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_cooldown_blocks_fast_repeat_then_allows()
{
    Sim s;
    s.Rest(300);
    s.Hold(30, 0.02f, 0.30f, 500);   // evento 1
    s.Rest(200);                      // liberado, aun en cooldown (800 ms)
    s.Hold(30, 0.02f, 0.30f, 600);   // intento dentro del cooldown: ignorado
    s.Rest(300);
    CHECK(s.Count(Gesture::HeadRight) == 1);
    s.Rest(1000);                     // cooldown cumplido
    s.Hold(30, 0.02f, 0.30f, 600);   // ahora si
    CHECK(s.Count(Gesture::HeadRight) == 2);
}

void test_tracking_loss_resets_and_blocks_events()
{
    Sim s;
    s.Rest(300);
    s.Hold(30, 0.02f, 0.30f, 150);                  // candidato a medias
    s.Hold(0, 0, 0, 600, /*tracking=*/false);       // se pierde el rostro > gracia
    CHECK(s.tracker.TrackingLost());
    s.Hold(30, 0.02f, 0.30f, 100);                  // vuelve con el giro, pero hay que cumplir holdMs de nuevo
    CHECK(s.events.empty());
    CHECK(!s.tracker.TrackingLost());
    s.Hold(30, 0.02f, 0.30f, 600);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_short_detector_dropout_does_not_pause()
{
    Sim s;
    s.Rest(300);
    s.Hold(30, 0.02f, 0.30f, 200);
    s.Hold(0, 0, 0, 100, false);   // fallo suelto del detector (< gracia 400 ms)
    CHECK(!s.tracker.TrackingLost());
    s.Hold(30, 0.02f, 0.30f, 400);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_disabled_gesture_emits_nothing()
{
    Sim s;
    s.tracker.SetEnabled(Gesture::MouthOpen, false);
    s.Rest(300);
    s.Hold(0, 0.6f, 0.30f, 2000);
    CHECK(s.events.empty());
}

void test_low_fps_still_works_time_based()
{
    Sim s;
    s.fps = 8;  // ~8 FPS reales en el movil
    s.Rest(1000);
    s.Hold(30, 0.02f, 0.30f, 2000);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

// ---- Una sola senal a la vez: gana la que empieza antes (en empate, la que mas supera su umbral) ----
void test_simultaneous_turn_and_mouth_give_a_single_event_the_stronger_one()
{
    Sim s;
    s.Rest(500);
    s.Hold(30, 0.40f, 0.30f, 1500);  // giro + boca a la vez; el giro supera mas su umbral (2,0x frente a 1,4x)
    CHECK(s.Count(Gesture::HeadRight) == 1);
    CHECK(s.Count(Gesture::MouthOpen) == 0);
    CHECK(s.events.size() == 1);
}

void test_the_gesture_that_starts_first_wins_mouth_then_head()
{
    Sim s;
    s.Rest(500);
    s.Hold(0, 0.55f, 0.30f, 500);   // empieza la boca
    s.Hold(30, 0.55f, 0.30f, 1200); // se une el giro: ya hay un gesto en curso
    CHECK(s.Count(Gesture::MouthOpen) == 1);
    CHECK(s.Count(Gesture::HeadRight) == 0);
    CHECK(s.events.size() == 1);
}

void test_the_gesture_that_starts_first_wins_head_then_mouth()
{
    Sim s;
    s.Rest(500);
    s.Hold(30, 0.02f, 0.30f, 500);  // empieza el giro
    s.Hold(30, 0.55f, 0.30f, 1200); // se abre la boca: bloqueada
    CHECK(s.Count(Gesture::HeadRight) == 1);
    CHECK(s.Count(Gesture::MouthOpen) == 0);
}

void test_a_blocked_gesture_must_return_to_rest_before_it_can_fire()
{
    Sim s;
    s.Rest(500);
    s.Hold(30, 0.02f, 0.30f, 500);   // giro (evento)
    s.Hold(30, 0.55f, 0.30f, 600);   // boca abierta durante el giro: bloqueada y desarmada
    s.Hold(0, 0.55f, 0.30f, 1500);   // el giro termina, la boca sigue abierta: no es un eco
    CHECK(s.Count(Gesture::MouthOpen) == 0);
    s.Rest(600);                      // cierra la boca
    s.Hold(0, 0.55f, 0.30f, 800);    // ahora si: abre de nuevo
    CHECK(s.Count(Gesture::MouthOpen) == 1);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_sequential_gestures_both_fire()
{
    Sim s;
    s.Rest(500);
    s.Hold(30, 0.02f, 0.30f, 700);
    s.Rest(1200);
    s.Hold(0, 0.55f, 0.30f, 700);
    s.Rest(600);
    CHECK(s.Count(Gesture::HeadRight) == 1);
    CHECK(s.Count(Gesture::MouthOpen) == 1);
}

void test_timestamp_going_backwards_does_not_crash_or_emit_spurious()
{
    Sim s;
    s.Rest(300);
    s.Hold(30, 0.02f, 0.30f, 150);
    s.t = 100;  // reloj retrocede
    s.Rest(300);
    CHECK(s.events.empty());
}

void test_signal_mapping()
{
    FaceFeatures f;
    f.valid = true;
    f.yawDeg = 20;
    f.mar = 0.4f;
    f.earA = 0.3f;
    f.earB = 0.1f;
    float out[kGestureCount];
    ComputeSignals(f, true, out);
    CHECK_NEAR(out[static_cast<int>(Gesture::HeadRight)], 20, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::HeadLeft)], -20, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::MouthOpen)], 0.4, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::EyesClosed)], 0.3, 1e-5);  // el ojo mas abierto
    ComputeSignals(f, false, out);
    CHECK_NEAR(out[static_cast<int>(Gesture::HeadRight)], -20, 1e-5);
}

}  // namespace

void test_wink_and_gaze_signal_mapping()
{
    FaceFeatures f;
    f.valid = true;
    f.earA = 0.10f;  // ojo A cerrado, ojo B abierto
    f.earB = 0.30f;
    f.gazeH = 0.4f;  // iris hacia la derecha de la imagen
    f.gazeV = 0.2f;  // iris hacia abajo
    float out[kGestureCount];
    ComputeSignals(f, true, out);  // con espejo: B = ojo derecho del usuario, A = izquierdo
    CHECK_NEAR(out[static_cast<int>(Gesture::WinkLeft)], 0.20, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::WinkRight)], -0.20, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::GazeRight)], 0.4, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::GazeLeft)], -0.4, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::GazeUp)], -0.2, 1e-5);
    ComputeSignals(f, false, out);  // sin espejo se invierte lo lateral
    CHECK_NEAR(out[static_cast<int>(Gesture::WinkLeft)], -0.20, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::WinkRight)], 0.20, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::GazeLeft)], 0.4, 1e-5);
    // Los dos ojos cerrados a la vez (parpadeo) no son un guiño.
    f.earA = 0.10f;
    f.earB = 0.10f;
    ComputeSignals(f, true, out);
    CHECK_NEAR(out[static_cast<int>(Gesture::WinkLeft)], 0.0, 1e-5);
    CHECK_NEAR(out[static_cast<int>(Gesture::WinkRight)], 0.0, 1e-5);
}

void test_new_gestures_start_disabled_and_need_calibration()
{
    for (Gesture g : {Gesture::HeadUp, Gesture::HeadDown, Gesture::WinkLeft, Gesture::WinkRight, Gesture::GazeLeft,
                      Gesture::GazeRight, Gesture::GazeUp}) {
        CHECK(GestureNeedsCalibration(g));
        CHECK(!DefaultParams(g).enabled);
        Gesture back;
        CHECK(GestureFromName(GestureName(g), &back) && back == g);
    }
    CHECK(!GestureNeedsCalibration(Gesture::EyesClosed));
}

void test_wink_event_after_enabling()
{
    GestureTracker tr;
    tr.SetEnabled(Gesture::WinkLeft, true);
    std::vector<GestureEventOut> events;
    int64_t t = 1000;
    auto frame = [&](float earA, float earB) {
        FrameObservation o;
        o.timestampMs = t;
        o.tracking = true;
        o.imageMirrored = true;
        o.features.valid = true;
        o.features.eyeDistance = 100;
        o.features.earA = earA;
        o.features.earB = earB;
        tr.Update(o, &events);
        t += 33;
    };
    for (int i = 0; i < 15; ++i) frame(0.30f, 0.30f);
    for (int i = 0; i < 25; ++i) frame(0.10f, 0.30f);  // ~800 ms con el ojo izquierdo del usuario cerrado
    for (int i = 0; i < 15; ++i) frame(0.30f, 0.30f);
    int wl = 0, wr = 0, ec = 0;
    for (const auto &e : events) {
        wl += (e.gesture == Gesture::WinkLeft);
        wr += (e.gesture == Gesture::WinkRight);
        ec += (e.gesture == Gesture::EyesClosed);
    }
    CHECK(wl == 1);
    CHECK(wr == 0);
    CHECK(ec == 0);  // el ojo abierto impide que cuente como ojos cerrados
}

// ---- Repeticion sin volver al centro: un nuevo pico tras una bajada clara cuenta como otro gesto ----
void test_two_quick_turns_without_returning_to_centre_count_twice()
{
    Sim s;
    s.Rest(600);
    s.Hold(35, 0.02f, 0.30f, 450);  // primer giro a la derecha
    s.Hold(20, 0.02f, 0.30f, 350);  // relaja (sin llegar al centro: sigue por encima del umbral de liberacion)
    s.Hold(35, 0.02f, 0.30f, 450);  // segundo giro
    s.Rest(800);
    CHECK(s.Count(Gesture::HeadRight) == 2);
}

void test_three_quick_turns_count_three()
{
    Sim s;
    s.Rest(600);
    for (int i = 0; i < 3; ++i) {
        s.Hold(35, 0.02f, 0.30f, 450);
        if (i < 2) s.Hold(20, 0.02f, 0.30f, 350);
    }
    s.Rest(800);
    CHECK(s.Count(Gesture::HeadRight) == 3);
}

void test_held_turn_with_small_wobble_is_still_one_event()
{
    Sim s;
    s.Rest(600);
    s.Hold(35, 0.02f, 0.30f, 500);
    for (int i = 0; i < 8; ++i) s.Hold((i % 2 == 0) ? 31.0f : 35.0f, 0.02f, 0.30f, 150);  // temblor de ~4 grados
    s.Hold(35, 0.02f, 0.30f, 500);
    s.Rest(800);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_shallow_dip_does_not_count_as_a_second_turn()
{
    Sim s;
    s.Rest(600);
    s.Hold(35, 0.02f, 0.30f, 450);
    s.Hold(29, 0.02f, 0.30f, 350);  // baja solo ~17 % de la amplitud
    s.Hold(35, 0.02f, 0.30f, 450);
    s.Rest(800);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_repeat_faster_than_the_minimum_gap_is_ignored()
{
    Sim s;
    s.Rest(600);
    s.Hold(35, 0.02f, 0.30f, 400);
    s.Hold(15, 0.02f, 0.30f, 60);   // bajada y subida en menos de 0,4 s desde el primer evento
    s.Hold(35, 0.02f, 0.30f, 450);
    s.Rest(800);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_repeat_on_a_new_peak_applies_only_to_head_axis_gestures()
{
    Sim s;
    s.Rest(600);
    s.Hold(0, 0.55f, 0.30f, 450);   // boca abierta
    s.Hold(0, 0.30f, 0.30f, 350);   // baja a media apertura (sigue sobre el umbral de liberacion 0,15)
    s.Hold(0, 0.55f, 0.30f, 450);   // vuelve a abrir
    s.Rest(800);
    CHECK(s.Count(Gesture::MouthOpen) == 1);  // abrir la boca no se repite sin volver a cerrar
}

// ---- Gestos diagonales de la cabeza: min(componente horizontal, componente vertical) ----
struct DiagSim {
    GestureTracker tr;
    std::vector<GestureEventOut> events;
    int64_t t = 1000;
    // yaw + = nariz a la derecha de la imagen (HEAD_RIGHT con espejo); pitch + = arriba.
    void Frame(float yaw, float pitch)
    {
        FrameObservation o;
        o.timestampMs = t;
        o.tracking = true;
        o.imageMirrored = true;
        o.features.valid = true;
        o.features.eyeDistance = 100;
        o.features.yawDeg = yaw;
        o.features.pitchDeg = pitch;
        o.features.mar = 0.02f;
        o.features.earA = o.features.earB = 0.30f;
        tr.Update(o, &events);
        t += 33;
    }
    void Hold(float yaw, float pitch, int ms)
    {
        for (int e = 0; e < ms; e += 33) Frame(yaw, pitch);
    }
    int Count(Gesture g) const
    {
        int n = 0;
        for (const auto &e : events) n += (e.gesture == g);
        return n;
    }
    int Total() const { return static_cast<int>(events.size()); }
};

void test_diagonal_signals_are_the_min_of_both_components()
{
    FaceFeatures f;
    f.valid = true;
    f.yawDeg = 20.0f;   // con espejo: derecha
    f.pitchDeg = 14.0f; // arriba
    float out[kGestureCount];
    ComputeSignals(f, true, out);
    CHECK_NEAR(out[static_cast<int>(Gesture::HeadUpRight)], 14.0, 1e-4);
    CHECK_NEAR(out[static_cast<int>(Gesture::HeadUpLeft)], -20.0, 1e-4);   // izquierda = -yaw
    CHECK_NEAR(out[static_cast<int>(Gesture::HeadDownRight)], -14.0, 1e-4);
    CHECK_NEAR(out[static_cast<int>(Gesture::HeadDownLeft)], -20.0, 1e-4);
    f.pitchDeg = 30.0f;
    ComputeSignals(f, true, out);
    CHECK_NEAR(out[static_cast<int>(Gesture::HeadUpRight)], 20.0, 1e-4);   // limita el componente menor
}

void test_diagonal_gestures_start_disabled_need_calibration_and_roundtrip_names()
{
    for (Gesture g : {Gesture::HeadUpLeft, Gesture::HeadUpRight, Gesture::HeadDownLeft, Gesture::HeadDownRight}) {
        CHECK(GestureNeedsCalibration(g));
        CHECK(!DefaultParams(g).enabled);
        CHECK(!GestureActivatesBelow(g));
        Gesture back;
        CHECK(GestureFromName(GestureName(g), &back) && back == g);
    }
    CHECK(kGestureCount == 15);
}

void test_diagonal_up_right_fires_once_and_the_axis_gestures_stay_silent()
{
    DiagSim s;
    s.tr.SetEnabled(Gesture::HeadRight, true);
    s.tr.SetEnabled(Gesture::HeadUp, true);
    s.tr.SetEnabled(Gesture::HeadUpRight, true);
    s.Hold(0, 0, 600);
    s.Hold(22, 18, 1200);  // diagonal arriba-derecha, mantenida
    s.Hold(0, 0, 600);
    CHECK(s.Count(Gesture::HeadUpRight) == 1);
    CHECK(s.Count(Gesture::HeadRight) == 0);  // el componente no dispara aparte
    CHECK(s.Count(Gesture::HeadUp) == 0);
    CHECK(s.Total() == 1);
}

void test_pure_horizontal_turn_does_not_fire_the_diagonal()
{
    DiagSim s;
    s.tr.SetEnabled(Gesture::HeadUpRight, true);
    s.Hold(0, 0, 600);
    s.Hold(30, 0, 1200);  // giro puro a la derecha
    s.Hold(0, 0, 600);
    CHECK(s.Count(Gesture::HeadUpRight) == 0);
    CHECK(s.Count(Gesture::HeadRight) == 1);  // el gesto de eje si
}

void test_aborted_diagonal_lets_the_axis_gesture_through()
{
    DiagSim s;
    s.tr.SetEnabled(Gesture::HeadUpRight, true);
    s.Hold(0, 0, 600);
    s.Hold(25, 12, 150);   // empieza diagonal (ambos > 10 grados)...
    s.Hold(25, 0, 1000);   // ...pero el componente vertical vuelve a 0: queda un giro lateral puro
    s.Hold(0, 0, 600);
    CHECK(s.Count(Gesture::HeadUpRight) == 0);
    CHECK(s.Count(Gesture::HeadRight) == 1);
}

void test_each_diagonal_maps_to_its_own_quadrant()
{
    struct Case {
        float yaw, pitch;
        Gesture expect;
    };
    const Case cases[] = {
        {22, 18, Gesture::HeadUpRight}, {-22, 18, Gesture::HeadUpLeft},
        {22, -18, Gesture::HeadDownRight}, {-22, -18, Gesture::HeadDownLeft},
    };
    for (const Case &c : cases) {
        DiagSim s;
        for (Gesture g : {Gesture::HeadUpLeft, Gesture::HeadUpRight, Gesture::HeadDownLeft, Gesture::HeadDownRight}) {
            s.tr.SetEnabled(g, true);
        }
        s.Hold(0, 0, 600);
        s.Hold(c.yaw, c.pitch, 1200);
        s.Hold(0, 0, 600);
        CHECK(s.Count(c.expect) == 1);
        int diagonals = 0;
        for (Gesture g : {Gesture::HeadUpLeft, Gesture::HeadUpRight, Gesture::HeadDownLeft, Gesture::HeadDownRight}) {
            diagonals += s.Count(g);
        }
        CHECK(diagonals == 1);  // y ninguna otra diagonal
    }
}

int main()
{
    RUN(test_two_quick_turns_without_returning_to_centre_count_twice);
    RUN(test_three_quick_turns_count_three);
    RUN(test_held_turn_with_small_wobble_is_still_one_event);
    RUN(test_shallow_dip_does_not_count_as_a_second_turn);
    RUN(test_repeat_faster_than_the_minimum_gap_is_ignored);
    RUN(test_repeat_on_a_new_peak_applies_only_to_head_axis_gestures);
    RUN(test_diagonal_signals_are_the_min_of_both_components);
    RUN(test_diagonal_gestures_start_disabled_need_calibration_and_roundtrip_names);
    RUN(test_diagonal_up_right_fires_once_and_the_axis_gestures_stay_silent);
    RUN(test_pure_horizontal_turn_does_not_fire_the_diagonal);
    RUN(test_aborted_diagonal_lets_the_axis_gesture_through);
    RUN(test_each_diagonal_maps_to_its_own_quadrant);
    RUN(test_head_right_held_emits_one_event);
    RUN(test_mirror_flag_swaps_left_right);
    RUN(test_face_first_seen_mid_turn_does_not_fire_until_it_returns_to_rest);
    RUN(test_face_regained_while_still_turned_does_not_fire);
    RUN(test_long_absence_requires_seeing_rest_again);
    RUN(test_gesture_after_arming_still_fires_normally_and_repeats_after_rest);
    RUN(test_short_head_turn_below_hold_is_ignored);
    RUN(test_natural_blink_does_not_trigger_eyes_closed);
    RUN(test_sustained_eye_closure_triggers_once);
    RUN(test_mouth_open_once_even_if_kept_open);
    RUN(test_hysteresis_no_repeat_when_signal_jitters_near_threshold);
    RUN(test_cooldown_blocks_fast_repeat_then_allows);
    RUN(test_tracking_loss_resets_and_blocks_events);
    RUN(test_short_detector_dropout_does_not_pause);
    RUN(test_disabled_gesture_emits_nothing);
    RUN(test_low_fps_still_works_time_based);
    RUN(test_simultaneous_turn_and_mouth_give_a_single_event_the_stronger_one);
    RUN(test_the_gesture_that_starts_first_wins_mouth_then_head);
    RUN(test_the_gesture_that_starts_first_wins_head_then_mouth);
    RUN(test_a_blocked_gesture_must_return_to_rest_before_it_can_fire);
    RUN(test_sequential_gestures_both_fire);
    RUN(test_timestamp_going_backwards_does_not_crash_or_emit_spurious);
    RUN(test_signal_mapping);
    RUN(test_wink_and_gaze_signal_mapping);
    RUN(test_new_gestures_start_disabled_and_need_calibration);
    RUN(test_wink_event_after_enabling);
    TEST_MAIN_END();
}
