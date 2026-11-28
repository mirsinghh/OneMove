// Pruebas de calibration/ (calibrador, perfil JSON, lector JSON) con senales SINTETICAS.

#include <cmath>
#include <string>

#include "calibration/calibrator.h"
#include "calibration/profile_json.h"
#include "common/mini_json.h"
#include "common/mini_test.h"

using namespace motionaccess;

namespace {

// Alimenta `frames` fotogramas a 30 fps con las senales dadas (con un pequeno ruido determinista).
void Feed(Calibrator *c, int64_t *t, int frames, const float base[kGestureCount], float noise)
{
    for (int i = 0; i < frames; ++i) {
        float s[kGestureCount];
        const float n = ((i * 37) % 11 - 5) / 5.0f * noise;
        for (int k = 0; k < kGestureCount; ++k) s[k] = base[k] + n * (k == 0 || k == 1 ? 1.0f : 0.01f);
        c->Observe(*t, true, s);
        *t += 33;
    }
}

constexpr int H_L = static_cast<int>(Gesture::HeadLeft);
constexpr int H_R = static_cast<int>(Gesture::HeadRight);
constexpr int MOUTH = static_cast<int>(Gesture::MouthOpen);
constexpr int EYES = static_cast<int>(Gesture::EyesClosed);

void test_calibration_flow_adapts_thresholds_to_a_small_movement()
{
    // Una persona que solo puede girar la cabeza ~12 grados (el valor por defecto 15 no se alcanzaria).
    Calibrator c;
    GestureParams cur[kGestureCount], out[kGestureCount];
    for (int i = 0; i < kGestureCount; ++i) cur[i] = DefaultParams(static_cast<Gesture>(i));
    int64_t t = 0;
    float rest[kGestureCount] = {0, 0, 0.02f, 0.30f};
    CHECK(c.Start("REST") == 0);
    Feed(&c, &t, 45, rest, 0.3f);
    CaptureResult r = c.Capture();
    CHECK(r.samplesCollected == 1 && r.trackingOk && r.quality > 0.8f);

    CHECK(c.Start("HEAD_RIGHT") == 0);
    for (int rep = 0; rep < 3; ++rep) {
        float mv[kGestureCount] = {-12, 12, 0.02f, 0.30f};
        Feed(&c, &t, 45, mv, 0.3f);
        r = c.Capture();
        CHECK(r.quality > 0.5f);
    }
    CHECK(r.samplesCollected == 3);
    c.Finish(cur, out);

    CHECK(out[H_R].enabled);
    CHECK(out[H_R].activationThreshold < 12.0f);   // alcanzable por esta persona
    CHECK(out[H_R].activationThreshold > 3.0f);
    CHECK(out[H_R].releaseThreshold < out[H_R].activationThreshold);  // histeresis
    // Sin repeticiones de HEAD_LEFT solo se traslada el reposo medido (~0 grados con ruido): umbral casi intacto.
    CHECK_NEAR(out[H_L].activationThreshold, cur[H_L].activationThreshold, 0.5);
    CHECK(out[H_L].enabled);
    CHECK(!c.Active());
}

void test_unreliable_gesture_is_disabled_instead_of_inventing_a_threshold()
{
    Calibrator c;
    GestureParams cur[kGestureCount], out[kGestureCount];
    for (int i = 0; i < kGestureCount; ++i) cur[i] = DefaultParams(static_cast<Gesture>(i));
    int64_t t = 0;
    float rest[kGestureCount] = {0, 0, 0.02f, 0.30f};
    c.Start("REST");
    Feed(&c, &t, 45, rest, 0.3f);
    c.Capture();
    c.Start("MOUTH_OPEN");
    float tiny[kGestureCount] = {0, 0, 0.04f, 0.30f};  // casi no abre la boca
    Feed(&c, &t, 45, tiny, 0.3f);
    CaptureResult r = c.Capture();
    CHECK(r.quality < 0.5f);
    c.Finish(cur, out);
    CHECK(!out[MOUTH].enabled);
}

void test_eyes_closed_calibrates_below_threshold()
{
    Calibrator c;
    GestureParams cur[kGestureCount], out[kGestureCount];
    for (int i = 0; i < kGestureCount; ++i) cur[i] = DefaultParams(static_cast<Gesture>(i));
    int64_t t = 0;
    float rest[kGestureCount] = {0, 0, 0.02f, 0.30f};
    c.Start("REST");
    Feed(&c, &t, 45, rest, 0.3f);
    c.Capture();
    c.Start("EYES_CLOSED");
    float closed[kGestureCount] = {0, 0, 0.02f, 0.10f};
    Feed(&c, &t, 45, closed, 0.3f);
    c.Capture();
    c.Finish(cur, out);
    CHECK(out[EYES].enabled);
    CHECK(out[EYES].activationThreshold < out[EYES].baseline);
    CHECK(out[EYES].releaseThreshold > out[EYES].activationThreshold);
    CHECK(out[EYES].releaseThreshold < out[EYES].baseline);
}

void test_rest_only_shifts_head_baseline()
{
    Calibrator c;
    GestureParams cur[kGestureCount], out[kGestureCount];
    for (int i = 0; i < kGestureCount; ++i) cur[i] = DefaultParams(static_cast<Gesture>(i));
    int64_t t = 0;
    float rest[kGestureCount] = {-5, 5, 0.02f, 0.30f};  // la persona mira ~5 grados a un lado
    c.Start("REST");
    Feed(&c, &t, 45, rest, 0.0f);
    c.Capture();
    c.Finish(cur, out);
    CHECK_NEAR(out[H_R].baseline, 5.0, 0.1);
    CHECK_NEAR(out[H_R].activationThreshold, 20.0, 0.1);  // 15 + 5
    CHECK_NEAR(out[H_L].activationThreshold, 10.0, 0.1);  // 15 - 5
}

void test_capture_with_too_few_valid_frames_is_rejected()
{
    Calibrator c;
    int64_t t = 0;
    c.Start("REST");
    float s[kGestureCount] = {0, 0, 0.02f, 0.30f};
    for (int i = 0; i < 3; ++i) {  // solo 3 fotogramas validos
        c.Observe(t, true, s);
        t += 33;
    }
    CaptureResult r = c.Capture();
    CHECK(r.samplesCollected == 0);
    CHECK(r.quality == 0.0f);
}

void test_capture_without_face_reports_tracking_not_ok()
{
    Calibrator c;
    int64_t t = 0;
    c.Start("REST");
    float s[kGestureCount] = {0, 0, 0.02f, 0.30f};
    for (int i = 0; i < 20; ++i) {
        c.Observe(t, false, s);
        t += 33;
    }
    CaptureResult r = c.Capture();
    CHECK(!r.trackingOk);
    CHECK(r.samplesCollected == 0);
}

// ---- Calibracion mejorada: pico sostenido, holdMs personal, repetibilidad y margen sobre el ruido ----
// Alimenta `ms` ms a ~30 fps; la senal `idx` vale f(ms desde el inicio del tramo) y el resto, `base`.
template <class F>
void FeedFn(Calibrator *c, int64_t *t, int ms, int idx, const float base[kGestureCount], F f)
{
    for (int e = 0; e < ms; e += 33) {
        float s[kGestureCount];
        for (int k = 0; k < kGestureCount; ++k) s[k] = base[k];
        s[idx] = f(e);
        c->Observe(*t, true, s);
        *t += 33;
    }
}

struct CalSetup {
    Calibrator c;
    GestureParams cur[kGestureCount], out[kGestureCount];
    int64_t t = 0;
    float rest[kGestureCount] = {0, 0, 0.02f, 0.30f};
    CalSetup(float restNoise = 0.0f)
    {
        for (int i = 0; i < kGestureCount; ++i) cur[i] = DefaultParams(static_cast<Gesture>(i));
        c.Start("REST");
        Feed(&c, &t, 60, rest, restNoise);
        c.Capture();
    }
};

void test_sustained_peak_ignores_a_short_spike()
{
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    for (int rep = 0; rep < 3; ++rep) {
        // 10 grados mantenidos y un espasmo de ~100 ms a 40 grados: el umbral no debe salir de 40.
        FeedFn(&s.c, &s.t, 1500, H_R, s.rest, [](int e) { return (e >= 600 && e < 700) ? 40.0f : 10.0f; });
        s.c.Capture();
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    CHECK(s.out[H_R].activationThreshold < 10.0f);  // alcanzable de forma sostenida
    CHECK(s.out[H_R].activationThreshold > 3.0f);
}

void test_hold_time_is_reduced_for_a_person_who_can_only_hold_briefly()
{
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    for (int rep = 0; rep < 3; ++rep) {
        FeedFn(&s.c, &s.t, 1500, H_R, s.rest, [](int e) { return (e >= 600 && e < 870) ? 12.0f : 0.0f; });  // ~0,3 s
        s.c.Capture();
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    CHECK(s.out[H_R].holdMs < s.cur[H_R].holdMs);   // mas corto que la plantilla (300)
    CHECK(s.out[H_R].holdMs >= 250);                 // pero nunca por debajo del suelo
}

void test_hold_time_is_never_raised_above_the_template()
{
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    for (int rep = 0; rep < 3; ++rep) {
        FeedFn(&s.c, &s.t, 1500, H_R, s.rest, [](int e) { return (e >= 200 && e < 1300) ? 12.0f : 0.0f; });  // 1,1 s
        s.c.Capture();
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    CHECK(s.out[H_R].holdMs == s.cur[H_R].holdMs);
}

void test_eyes_closed_hold_keeps_a_floor_above_a_blink()
{
    CalSetup s;
    s.c.Start("EYES_CLOSED");
    for (int rep = 0; rep < 3; ++rep) {
        FeedFn(&s.c, &s.t, 1500, EYES, s.rest, [](int e) { return (e >= 300 && e < 1000) ? 0.08f : 0.30f; });  // 0,7 s
        s.c.Capture();
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[EYES].enabled);
    CHECK(s.out[EYES].holdMs >= 500);  // un parpadeo natural dura ~100-400 ms
}

void test_a_repetition_that_does_not_separate_from_rest_is_ignored_not_fatal()
{
    // Calibracion graduada: la repeticion "ligera" puede quedarse corta. Se calibra con las que si se separan del reposo.
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    const float amps[3] = {12.0f, 12.0f, 2.0f};
    for (int rep = 0; rep < 3; ++rep) {
        const float a = amps[rep];
        FeedFn(&s.c, &s.t, 1500, H_R, s.rest, [a](int e) { return (e >= 300 && e < 1300) ? a : 0.0f; });
        s.c.Capture();
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    CHECK(s.out[H_R].activationThreshold > 6.0f);  // el umbral sale de los 12, no del 2
}

void test_all_repetitions_below_the_minimum_disable_the_gesture()
{
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    const float amps[3] = {3.0f, 2.0f, 2.0f};
    for (int rep = 0; rep < 3; ++rep) {
        const float a = amps[rep];
        FeedFn(&s.c, &s.t, 1500, H_R, s.rest, [a](int e) { return (e >= 300 && e < 1300) ? a : 0.0f; });
        s.c.Capture();
    }
    s.c.Finish(s.cur, s.out);
    CHECK(!s.out[H_R].enabled);
}

void test_capture_window_restricts_the_analysis_to_the_recent_frames()
{
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    // 0,7 s a 20 grados y luego 0,9 s a 7: con una ventana de 0,9 s solo cuenta lo ultimo.
    FeedFn(&s.c, &s.t, 1650, H_R, s.rest, [](int e) { return e < 700 ? 20.0f : 7.0f; });
    s.c.Capture(900);
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    CHECK(s.out[H_R].activationThreshold < 6.0f);  // ~0,55 x 7; con 20 habria salido ~11
}

void test_graded_calibration_sets_the_threshold_below_the_lightest_capture()
{
    // 100 %, 65 % y 35 % del movimiento de la persona (aqui 20, 13 y 7 grados): el umbral debe dejar pasar el ligero.
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    const float amps[3] = {20.0f, 13.0f, 7.0f};
    for (int rep = 0; rep < 3; ++rep) {
        const float a = amps[rep];
        FeedFn(&s.c, &s.t, 1300, H_R, s.rest, [a](int e) { return e >= 300 ? a : 0.0f; });
        s.c.Capture(900);
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    CHECK(s.out[H_R].activationThreshold < 7.0f);   // el movimiento ligero (7) lo activa
    CHECK(s.out[H_R].activationThreshold > 2.0f);   // pero sigue por encima del reposo
    CHECK(s.out[H_R].releaseThreshold < s.out[H_R].activationThreshold);
}

void test_graded_calibration_falls_back_when_the_lightest_capture_is_too_small()
{
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    const float amps[3] = {20.0f, 13.0f, 3.0f};  // el 35 % (3 grados) no se separa del reposo (minimo 6)
    for (int rep = 0; rep < 3; ++rep) {
        const float a = amps[rep];
        FeedFn(&s.c, &s.t, 1300, H_R, s.rest, [a](int e) { return e >= 300 ? a : 0.0f; });
        s.c.Capture(900);
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    CHECK(s.out[H_R].activationThreshold > 6.0f);   // se calibra con el 65 % (13): ~7
    CHECK(s.out[H_R].activationThreshold < 9.0f);
}

void test_slightly_varying_repetitions_still_calibrate_below_the_weakest()
{
    CalSetup s;
    s.c.Start("HEAD_RIGHT");
    const float amps[3] = {12.0f, 11.0f, 10.0f};
    for (int rep = 0; rep < 3; ++rep) {
        const float a = amps[rep];
        FeedFn(&s.c, &s.t, 1500, H_R, s.rest, [a](int e) { return (e >= 300 && e < 1300) ? a : 0.0f; });
        s.c.Capture();
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    CHECK(s.out[H_R].activationThreshold < 10.0f);  // la repeticion mas debil (10) tambien lo activa
}

void test_activation_keeps_a_margin_over_the_noise_at_rest()
{
    CalSetup s(3.5f);  // reposo ruidoso (landmarks inestables, temblor)
    s.c.Start("HEAD_RIGHT");
    for (int rep = 0; rep < 3; ++rep) {
        FeedFn(&s.c, &s.t, 1500, H_R, s.rest, [](int e) { return (e >= 300 && e < 1300) ? 12.0f : 0.0f; });
        s.c.Capture();
    }
    s.c.Finish(s.cur, s.out);
    CHECK(s.out[H_R].enabled);
    // Con ese ruido la desviacion tipica en reposo es ~2,2 grados: el umbral debe quedar ~4 sigmas por encima del reposo.
    CHECK(s.out[H_R].activationThreshold - s.out[H_R].baseline >= 3.9f * 2.2f);
}

void test_unknown_gesture_start_fails()
{
    Calibrator c;
    CHECK(c.Start("WINK") == -4);
    CHECK(!c.Active());
}

void test_profile_json_roundtrip()
{
    GestureParams p[kGestureCount];
    for (int i = 0; i < kGestureCount; ++i) p[i] = DefaultParams(static_cast<Gesture>(i));
    p[MOUTH].enabled = false;
    p[H_R].activationThreshold = 11.5f;
    const std::string json = ProfileToJson("p_test\"1", p);

    GestureParams q[kGestureCount];
    std::string id;
    CHECK(ProfileFromJson(json, &id, q));
    CHECK(id == "p_test\"1");
    CHECK(!q[MOUTH].enabled);
    CHECK_NEAR(q[H_R].activationThreshold, 11.5, 1e-3);
    CHECK(q[EYES].holdMs == p[EYES].holdMs);
}

void test_profile_json_contract_example_and_unknown_gesture()
{
    const std::string json =
        "{\"schemaVersion\":1,\"profileId\":\"p_abc123\",\"gestures\":["
        "{\"gesture\":\"HEAD_LEFT\",\"enabled\":true,\"baseline\":0.02,\"activationThreshold\":18,"
        "\"releaseThreshold\":9,\"holdMs\":300,\"cooldownMs\":800},"
        "{\"gesture\":\"WINK_LEFT\",\"enabled\":true,\"baseline\":0,\"activationThreshold\":1,"
        "\"releaseThreshold\":0.5,\"holdMs\":1,\"cooldownMs\":1}]}";
    GestureParams q[kGestureCount];
    for (int i = 0; i < kGestureCount; ++i) q[i] = DefaultParams(static_cast<Gesture>(i));
    std::string id;
    CHECK(ProfileFromJson(json, &id, q));
    CHECK(id == "p_abc123");
    CHECK_NEAR(q[H_L].activationThreshold, 18, 1e-4);
    CHECK_NEAR(q[H_R].activationThreshold, 15, 1e-4);  // no mencionado: intacto
}

void test_profile_json_rejects_bad_input_and_leaves_params_untouched()
{
    GestureParams q[kGestureCount];
    for (int i = 0; i < kGestureCount; ++i) q[i] = DefaultParams(static_cast<Gesture>(i));
    const float before = q[H_L].activationThreshold;
    std::string id = "keep";
    CHECK(!ProfileFromJson("", &id, q));
    CHECK(!ProfileFromJson("{", &id, q));
    CHECK(!ProfileFromJson("{\"schemaVersion\":2,\"gestures\":[]}", &id, q));
    CHECK(!ProfileFromJson("{\"schemaVersion\":1}", &id, q));
    // histeresis incoherente (liberacion por encima de la activacion en un gesto "por encima")
    CHECK(!ProfileFromJson("{\"schemaVersion\":1,\"gestures\":[{\"gesture\":\"HEAD_LEFT\",\"enabled\":true,"
                           "\"baseline\":0,\"activationThreshold\":10,\"releaseThreshold\":12,\"holdMs\":300,"
                           "\"cooldownMs\":800}]}", &id, q));
    // holdMs absurdo
    CHECK(!ProfileFromJson("{\"schemaVersion\":1,\"gestures\":[{\"gesture\":\"HEAD_LEFT\",\"enabled\":true,"
                           "\"baseline\":0,\"activationThreshold\":10,\"releaseThreshold\":5,\"holdMs\":99999999,"
                           "\"cooldownMs\":800}]}", &id, q));
    CHECK(id == "keep");
    CHECK(q[H_L].activationThreshold == before);
}

void test_mini_json_edge_cases()
{
    JsonValue v;
    CHECK(ParseJson("  {\"a\":[1,2.5e1,-3],\"b\":\"x\\u0041\\n\",\"c\":null,\"d\":true}  ", &v));
    CHECK(v.Get("a") != nullptr && v.Get("a")->a.size() == 3);
    CHECK_NEAR(v.Get("a")->a[1].n, 25.0, 1e-9);
    CHECK(v.Get("b")->s == "xA\n");
    CHECK(v.Get("d")->b);
    CHECK(!ParseJson("[1,2", &v));
    CHECK(!ParseJson("{\"a\":1,}", &v));
    CHECK(!ParseJson("[1] trailing", &v));
    CHECK(!ParseJson("nul", &v));
    std::string deep;
    for (int i = 0; i < 40; ++i) deep += "[";
    for (int i = 0; i < 40; ++i) deep += "]";
    CHECK(!ParseJson(deep, &v));  // profundidad limitada
    CHECK(!ParseJson("1e999", &v));  // no finito
}

}  // namespace

int main()
{
    RUN(test_calibration_flow_adapts_thresholds_to_a_small_movement);
    RUN(test_unreliable_gesture_is_disabled_instead_of_inventing_a_threshold);
    RUN(test_eyes_closed_calibrates_below_threshold);
    RUN(test_rest_only_shifts_head_baseline);
    RUN(test_capture_with_too_few_valid_frames_is_rejected);
    RUN(test_capture_without_face_reports_tracking_not_ok);
    RUN(test_sustained_peak_ignores_a_short_spike);
    RUN(test_hold_time_is_reduced_for_a_person_who_can_only_hold_briefly);
    RUN(test_hold_time_is_never_raised_above_the_template);
    RUN(test_eyes_closed_hold_keeps_a_floor_above_a_blink);
    RUN(test_a_repetition_that_does_not_separate_from_rest_is_ignored_not_fatal);
    RUN(test_all_repetitions_below_the_minimum_disable_the_gesture);
    RUN(test_capture_window_restricts_the_analysis_to_the_recent_frames);
    RUN(test_graded_calibration_sets_the_threshold_below_the_lightest_capture);
    RUN(test_graded_calibration_falls_back_when_the_lightest_capture_is_too_small);
    RUN(test_slightly_varying_repetitions_still_calibrate_below_the_weakest);
    RUN(test_activation_keeps_a_margin_over_the_noise_at_rest);
    RUN(test_unknown_gesture_start_fails);
    RUN(test_profile_json_roundtrip);
    RUN(test_profile_json_contract_example_and_unknown_gesture);
    RUN(test_profile_json_rejects_bad_input_and_leaves_params_untouched);
    RUN(test_mini_json_edge_cases);
    TEST_MAIN_END();
}
