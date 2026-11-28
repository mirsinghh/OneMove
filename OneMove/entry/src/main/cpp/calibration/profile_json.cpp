#include "calibration/profile_json.h"

#include <cmath>
#include <cstdio>

#include "common/mini_json.h"

namespace motionaccess {
namespace {

bool GetNumber(const JsonValue &obj, const char *key, double *out)
{
    const JsonValue *v = obj.Get(key);
    if (v == nullptr || v->type != JsonValue::Type::Number || !std::isfinite(v->n)) return false;
    *out = v->n;
    return true;
}

}  // namespace

std::string ProfileToJson(const std::string &profileId, const GestureParams params[kGestureCount])
{
    std::string r = "{\"schemaVersion\":1,\"profileId\":\"" + JsonEscape(profileId) + "\",\"gestures\":[";
    for (int i = 0; i < kGestureCount; ++i) {
        const GestureParams &p = params[i];
        char buf[320];
        std::snprintf(buf, sizeof(buf),
                      "%s{\"gesture\":\"%s\",\"enabled\":%s,\"baseline\":%.5g,\"activationThreshold\":%.5g,"
                      "\"releaseThreshold\":%.5g,\"holdMs\":%d,\"cooldownMs\":%d}",
                      i == 0 ? "" : ",", GestureName(static_cast<Gesture>(i)), p.enabled ? "true" : "false",
                      static_cast<double>(p.baseline), static_cast<double>(p.activationThreshold),
                      static_cast<double>(p.releaseThreshold), p.holdMs, p.cooldownMs);
        r += buf;
    }
    r += "]}";
    return r;
}

bool ProfileFromJson(const std::string &json, std::string *profileId, GestureParams params[kGestureCount])
{
    JsonValue root;
    if (!ParseJson(json, &root) || root.type != JsonValue::Type::Object) return false;
    double version = 0;
    if (!GetNumber(root, "schemaVersion", &version) || version != 1.0) return false;
    const JsonValue *gestures = root.Get("gestures");
    if (gestures == nullptr || gestures->type != JsonValue::Type::Array) return false;

    GestureParams tmp[kGestureCount];
    for (int i = 0; i < kGestureCount; ++i) tmp[i] = params[i];

    for (const JsonValue &g : gestures->a) {
        if (g.type != JsonValue::Type::Object) return false;
        const JsonValue *name = g.Get("gesture");
        if (name == nullptr || name->type != JsonValue::Type::String) return false;
        Gesture which;
        if (!GestureFromName(name->s, &which)) continue;  // gesto desconocido: se ignora

        GestureParams p = tmp[static_cast<int>(which)];
        const JsonValue *en = g.Get("enabled");
        if (en == nullptr || en->type != JsonValue::Type::Bool) return false;
        p.enabled = en->b;
        double base = 0, act = 0, rel = 0, hold = 0, cool = 0;
        if (!GetNumber(g, "baseline", &base) || !GetNumber(g, "activationThreshold", &act) ||
            !GetNumber(g, "releaseThreshold", &rel) || !GetNumber(g, "holdMs", &hold) ||
            !GetNumber(g, "cooldownMs", &cool)) {
            return false;
        }
        if (hold < 0 || hold > 10000 || cool < 0 || cool > 60000) return false;
        // Histeresis coherente: la liberacion debe quedar en el lado del reposo respecto a la activacion.
        const bool below = GestureActivatesBelow(which);
        if (below ? !(rel > act) : !(rel < act)) return false;
        p.baseline = static_cast<float>(base);
        p.activationThreshold = static_cast<float>(act);
        p.releaseThreshold = static_cast<float>(rel);
        p.holdMs = static_cast<int>(hold);
        p.cooldownMs = static_cast<int>(cool);
        tmp[static_cast<int>(which)] = p;
    }

    const JsonValue *id = root.Get("profileId");
    if (profileId != nullptr && id != nullptr && id->type == JsonValue::Type::String) *profileId = id->s;
    for (int i = 0; i < kGestureCount; ++i) params[i] = tmp[i];
    return true;
}

}  // namespace motionaccess
