#include "gestures/voluntary_model.h"

#include <cmath>
#include <cstdio>

#include "common/mini_json.h"

namespace motionaccess {
namespace {

bool InRange(double v)
{
    return std::isfinite(v) && v >= -20.0 && v <= 20.0;
}

}  // namespace

float VoluntaryScore(const VoluntaryModel &m, const VoluntaryFeatures &f)
{
    float z = m.bias;
    for (int i = 0; i < kVoluntaryFeatureCount; ++i) z += m.w[i] * f.v[i];
    return 1.0f / (1.0f + std::exp(-z));
}

std::string VoluntaryModelToJson(const VoluntaryModel &m)
{
    char buf[256];
    std::snprintf(buf, sizeof(buf), "{\"schemaVersion\":1,\"weights\":[%.6g,%.6g,%.6g,%.6g],\"bias\":%.6g}",
                  static_cast<double>(m.w[0]), static_cast<double>(m.w[1]), static_cast<double>(m.w[2]),
                  static_cast<double>(m.w[3]), static_cast<double>(m.bias));
    return buf;
}

bool VoluntaryModelFromJson(const std::string &json, VoluntaryModel *out)
{
    if (out == nullptr) return false;
    JsonValue root;
    if (!ParseJson(json, &root) || root.type != JsonValue::Type::Object) return false;
    const JsonValue *version = root.Get("schemaVersion");
    if (version == nullptr || version->type != JsonValue::Type::Number || version->n != 1.0) return false;
    const JsonValue *weights = root.Get("weights");
    const JsonValue *bias = root.Get("bias");
    if (weights == nullptr || weights->type != JsonValue::Type::Array ||
        weights->a.size() != static_cast<size_t>(kVoluntaryFeatureCount) || bias == nullptr ||
        bias->type != JsonValue::Type::Number || !InRange(bias->n)) {
        return false;
    }
    VoluntaryModel m;
    for (int i = 0; i < kVoluntaryFeatureCount; ++i) {
        const JsonValue &w = weights->a[static_cast<size_t>(i)];
        if (w.type != JsonValue::Type::Number || !InRange(w.n)) return false;
        m.w[i] = static_cast<float>(w.n);
    }
    m.bias = static_cast<float>(bias->n);
    *out = m;
    return true;
}

}  // namespace motionaccess
