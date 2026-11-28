#ifndef MOTIONACCESS_COMMON_MINI_JSON_H
#define MOTIONACCESS_COMMON_MINI_JSON_H

// Lector JSON minimo (C++ puro, sin dependencias) para los perfiles de calibracion que llegan por N-API.
// No es un parser general: soporta objetos, arrays, cadenas, numeros, booleanos y null; profundidad maxima 16
// y tamano maximo 1 MB. Devuelve false ante cualquier error, sin excepciones.

#include <cstddef>
#include <string>
#include <utility>
#include <vector>

namespace motionaccess {

struct JsonValue {
    enum class Type { Null, Bool, Number, String, Array, Object };
    Type type = Type::Null;
    bool b = false;
    double n = 0;
    std::string s;
    std::vector<JsonValue> a;
    std::vector<std::pair<std::string, JsonValue>> o;

    const JsonValue *Get(const std::string &key) const
    {
        if (type != Type::Object) return nullptr;
        for (const auto &kv : o) {
            if (kv.first == key) return &kv.second;
        }
        return nullptr;
    }
};

bool ParseJson(const std::string &text, JsonValue *out);

// Escapa una cadena para incrustarla entre comillas en JSON.
std::string JsonEscape(const std::string &s);

}  // namespace motionaccess

#endif  // MOTIONACCESS_COMMON_MINI_JSON_H
