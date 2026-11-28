// Pruebas del clasificador voluntario / involuntario (gestures/voluntary_model + su integracion en el tracker) con
// secuencias SINTETICAS. No prueban que acierte con personas reales (los pesos son provisionales, ver
// voluntary_model.h): comprueban que reacciona en la direccion esperada y que el modelo se puede sustituir.

#include <cmath>
#include <cstdint>
#include <vector>

#include "common/mini_test.h"
#include "gestures/gesture_tracker.h"
#include "gestures/voluntary_model.h"

using namespace motionaccess;

namespace {

constexpr float kDefaultFilter = 0.35f;  // el mismo que el motor

struct Sim {
    GestureTracker tracker;
    std::vector<GestureEventOut> events;
    int64_t t = 1000;
    int fps = 30;

    void Frame(float yaw, float mar, float ear)
    {
        FaceFeatures f;
        f.valid = true;
        f.eyeDistance = 100;
        f.yawDeg = yaw;
        f.mar = mar;
        f.earA = ear;
        f.earB = ear;
        FrameObservation o;
        o.timestampMs = t;
        o.tracking = true;
        o.features = f;
        o.imageMirrored = true;
        tracker.Update(o, &events);
        t += 1000 / fps;
    }
    void Hold(float yaw, float mar, float ear, int ms)
    {
        for (int e = 0; e < ms; e += 1000 / fps) Frame(yaw, mar, ear);
    }
    void Rest(int ms) { Hold(0, 0.02f, 0.30f, ms); }

    std::vector<GestureEventOut> Of(Gesture g) const
    {
        std::vector<GestureEventOut> out;
        for (const auto &e : events) {
            if (e.gesture == g) out.push_back(e);
        }
        return out;
    }
};

void test_clean_isolated_gesture_scores_high()
{
    Sim s;
    s.Rest(600);
    s.Hold(0, 0.55f, 0.30f, 1200);  // boca bien abierta, todo lo demas quieto
    s.Rest(600);
    const auto ev = s.Of(Gesture::MouthOpen);
    CHECK(ev.size() == 1);
    CHECK(ev[0].voluntary > 0.8f);
    CHECK(ev[0].voluntaryFeatures.v[3] < 0.2f);  // sin movimiento en las otras senales
    CHECK(ev[0].voluntaryFeatures.v[2] == 0.0f); // acto aislado
}

void test_speech_like_burst_scores_low_and_is_filtered()
{
    Sim s;
    s.Rest(600);
    // Hablar: la boca se abre y se cierra varias veces mientras la cabeza se mueve un poco.
    for (int cycle = 0; cycle < 5; ++cycle) {
        for (int i = 0; i < 4; ++i) s.Hold((i % 2 == 0) ? 8.0f : -8.0f, 0.5f, 0.30f, 90);
        for (int i = 0; i < 3; ++i) s.Hold((i % 2 == 0) ? 8.0f : -8.0f, 0.02f, 0.30f, 90);
    }
    s.Rest(600);
    const auto ev = s.Of(Gesture::MouthOpen);
    CHECK(ev.size() >= 2);
    int kept = 0;
    for (const auto &e : ev) kept += (e.voluntary >= kDefaultFilter);
    CHECK(kept == 0);  // ninguno pasaria el filtro por defecto
    // Y se nota la repeticion: los rasgos de "inicios recientes" crecen a lo largo de la rafaga.
    CHECK(ev.back().voluntaryFeatures.v[2] > ev.front().voluntaryFeatures.v[2]);
}

void test_tremor_but_strong_gesture_still_passes_default_filter()
{
    Sim s;
    s.Rest(600);
    for (int i = 0; i < 40; ++i) s.Frame((i % 2 == 0) ? 36.0f : 26.0f, 0.02f, 0.30f);  // giro firme con temblor
    s.Rest(600);
    const auto ev = s.Of(Gesture::HeadRight);
    CHECK(ev.size() == 1);
    CHECK(ev[0].voluntary >= kDefaultFilter);  // un temblor no debe descartar una orden clara
}

void test_more_instability_never_raises_the_score()
{
    const VoluntaryModel m;
    float prev = 2.0f;
    for (float inst = 0.0f; inst <= 1.0f; inst += 0.1f) {
        VoluntaryFeatures f;
        f.v[0] = 0.5f;
        f.v[1] = inst;
        const float score = VoluntaryScore(m, f);
        CHECK(score >= 0.0f && score <= 1.0f);
        CHECK(score <= prev + 1e-6f);
        prev = score;
    }
}

void test_event_is_always_emitted_filtering_is_the_callers_choice()
{
    Sim s;
    s.Rest(600);
    for (int cycle = 0; cycle < 4; ++cycle) {
        for (int i = 0; i < 4; ++i) s.Hold((i % 2 == 0) ? 8.0f : -8.0f, 0.5f, 0.30f, 90);
        s.Hold(0, 0.02f, 0.30f, 300);
    }
    CHECK(s.Of(Gesture::MouthOpen).size() >= 2);  // el tracker no descarta: solo puntua (el cooldown ya espacia los eventos)
}

void test_model_json_roundtrip_and_replacement_changes_scores()
{
    VoluntaryModel m;
    const std::string json = VoluntaryModelToJson(m);
    VoluntaryModel back;
    back.bias = 99.0f;
    CHECK(VoluntaryModelFromJson(json, &back));
    for (int i = 0; i < kVoluntaryFeatureCount; ++i) CHECK_NEAR(back.w[i], m.w[i], 1e-4);
    CHECK_NEAR(back.bias, m.bias, 1e-4);

    // Un modelo que lo ve todo como voluntario cambia la puntuacion del mismo evento.
    Sim a;
    a.Rest(600);
    for (int cycle = 0; cycle < 4; ++cycle) {
        for (int i = 0; i < 4; ++i) a.Hold((i % 2 == 0) ? 8.0f : -8.0f, 0.5f, 0.30f, 90);
        a.Hold(0, 0.02f, 0.30f, 300);
    }
    VoluntaryModel all;
    all.bias = 10.0f;
    all.w[0] = all.w[1] = all.w[2] = all.w[3] = 0.0f;
    Sim b;
    b.tracker.SetVoluntaryModel(all);
    b.Rest(600);
    for (int cycle = 0; cycle < 4; ++cycle) {
        for (int i = 0; i < 4; ++i) b.Hold((i % 2 == 0) ? 8.0f : -8.0f, 0.5f, 0.30f, 90);
        b.Hold(0, 0.02f, 0.30f, 300);
    }
    CHECK(!a.Of(Gesture::MouthOpen).empty() && !b.Of(Gesture::MouthOpen).empty());
    CHECK(b.Of(Gesture::MouthOpen).back().voluntary > 0.99f);
    CHECK(a.Of(Gesture::MouthOpen).back().voluntary < 0.5f);
}

void test_model_json_rejects_bad_input_and_leaves_model_untouched()
{
    VoluntaryModel m;
    m.bias = 1.25f;
    const char *bad[] = {
        "", "not json", "[]", "{}",
        "{\"schemaVersion\":2,\"weights\":[1,2,3,4],\"bias\":0}",
        "{\"schemaVersion\":1,\"weights\":[1,2,3],\"bias\":0}",
        "{\"schemaVersion\":1,\"weights\":[1,2,3,4,5],\"bias\":0}",
        "{\"schemaVersion\":1,\"weights\":[1,2,\"x\",4],\"bias\":0}",
        "{\"schemaVersion\":1,\"weights\":[1,2,3,4]}",
        "{\"schemaVersion\":1,\"weights\":[1,2,3,100],\"bias\":0}",
        "{\"schemaVersion\":1,\"weights\":[1,2,3,4],\"bias\":1e9}",
    };
    for (const char *j : bad) {
        CHECK(!VoluntaryModelFromJson(j, &m));
        CHECK_NEAR(m.bias, 1.25, 1e-6);
    }
    CHECK(!VoluntaryModelFromJson("{\"schemaVersion\":1,\"weights\":[1,2,3,4],\"bias\":0}", nullptr));
}

void test_reset_clears_history_so_old_onsets_do_not_count()
{
    Sim s;
    s.Rest(600);
    for (int cycle = 0; cycle < 3; ++cycle) {
        s.Hold(0, 0.5f, 0.30f, 400);
        s.Hold(0, 0.02f, 0.30f, 300);
    }
    s.tracker.Reset();
    s.events.clear();
    s.Rest(600);
    s.Hold(0, 0.55f, 0.30f, 1000);
    s.Rest(400);
    const auto ev = s.Of(Gesture::MouthOpen);
    CHECK(ev.size() == 1);
    CHECK(ev[0].voluntaryFeatures.v[2] == 0.0f);
}

}  // namespace

int main()
{
    RUN(test_clean_isolated_gesture_scores_high);
    RUN(test_speech_like_burst_scores_low_and_is_filtered);
    RUN(test_tremor_but_strong_gesture_still_passes_default_filter);
    RUN(test_more_instability_never_raises_the_score);
    RUN(test_event_is_always_emitted_filtering_is_the_callers_choice);
    RUN(test_model_json_roundtrip_and_replacement_changes_scores);
    RUN(test_model_json_rejects_bad_input_and_leaves_model_untouched);
    RUN(test_reset_clears_history_so_old_onsets_do_not_count);
    TEST_MAIN_END();
}
