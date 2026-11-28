#include "common/mini_json.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace motionaccess {
namespace {

constexpr int kMaxDepth = 16;
constexpr size_t kMaxSize = 1u << 20;

class Parser {
public:
    explicit Parser(const std::string &t) : t_(t) {}

    bool Parse(JsonValue *out)
    {
        SkipWs();
        if (!Value(out, 0)) return false;
        SkipWs();
        return pos_ == t_.size();
    }

private:
    void SkipWs()
    {
        while (pos_ < t_.size() && (t_[pos_] == ' ' || t_[pos_] == '\t' || t_[pos_] == '\n' || t_[pos_] == '\r')) ++pos_;
    }

    bool Literal(const char *lit)
    {
        size_t i = 0;
        while (lit[i] != '\0') {
            if (pos_ + i >= t_.size() || t_[pos_ + i] != lit[i]) return false;
            ++i;
        }
        pos_ += i;
        return true;
    }

    bool Value(JsonValue *v, int depth)
    {
        if (depth > kMaxDepth || pos_ >= t_.size()) return false;
        const char c = t_[pos_];
        if (c == '{') return Object(v, depth);
        if (c == '[') return Array(v, depth);
        if (c == '"') {
            v->type = JsonValue::Type::String;
            return String(&v->s);
        }
        if (c == 't') { v->type = JsonValue::Type::Bool; v->b = true; return Literal("true"); }
        if (c == 'f') { v->type = JsonValue::Type::Bool; v->b = false; return Literal("false"); }
        if (c == 'n') { v->type = JsonValue::Type::Null; return Literal("null"); }
        return Number(v);
    }

    bool Number(JsonValue *v)
    {
        const size_t start = pos_;
        if (pos_ < t_.size() && t_[pos_] == '-') ++pos_;
        bool digits = false;
        while (pos_ < t_.size() && ((t_[pos_] >= '0' && t_[pos_] <= '9') || t_[pos_] == '.' || t_[pos_] == 'e' ||
                                    t_[pos_] == 'E' || t_[pos_] == '+' || t_[pos_] == '-')) {
            if (t_[pos_] >= '0' && t_[pos_] <= '9') digits = true;
            ++pos_;
        }
        if (!digits) return false;
        const std::string tok = t_.substr(start, pos_ - start);
        char *end = nullptr;
        const double d = std::strtod(tok.c_str(), &end);
        if (end == nullptr || *end != '\0' || !std::isfinite(d)) return false;
        v->type = JsonValue::Type::Number;
        v->n = d;
        return true;
    }

    static void AppendUtf8(std::string *out, unsigned cp)
    {
        if (cp < 0x80) {
            out->push_back(static_cast<char>(cp));
        } else if (cp < 0x800) {
            out->push_back(static_cast<char>(0xC0 | (cp >> 6)));
            out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        } else {
            out->push_back(static_cast<char>(0xE0 | (cp >> 12)));
            out->push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
            out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        }
    }

    bool String(std::string *out)
    {
        if (t_[pos_] != '"') return false;
        ++pos_;
        out->clear();
        while (pos_ < t_.size()) {
            const char c = t_[pos_++];
            if (c == '"') return true;
            if (static_cast<unsigned char>(c) < 0x20) return false;
            if (c != '\\') {
                out->push_back(c);
                continue;
            }
            if (pos_ >= t_.size()) return false;
            const char e = t_[pos_++];
            switch (e) {
                case '"': out->push_back('"'); break;
                case '\\': out->push_back('\\'); break;
                case '/': out->push_back('/'); break;
                case 'b': out->push_back('\b'); break;
                case 'f': out->push_back('\f'); break;
                case 'n': out->push_back('\n'); break;
                case 'r': out->push_back('\r'); break;
                case 't': out->push_back('\t'); break;
                case 'u': {
                    if (pos_ + 4 > t_.size()) return false;
                    unsigned cp = 0;
                    for (int i = 0; i < 4; ++i) {
                        const char h = t_[pos_++];
                        cp <<= 4;
                        if (h >= '0' && h <= '9') cp |= static_cast<unsigned>(h - '0');
                        else if (h >= 'a' && h <= 'f') cp |= static_cast<unsigned>(h - 'a' + 10);
                        else if (h >= 'A' && h <= 'F') cp |= static_cast<unsigned>(h - 'A' + 10);
                        else return false;
                    }
                    AppendUtf8(out, cp);  // los pares sustitutos no se combinan: basta para perfiles
                    break;
                }
                default: return false;
            }
        }
        return false;
    }

    bool Array(JsonValue *v, int depth)
    {
        v->type = JsonValue::Type::Array;
        ++pos_;
        SkipWs();
        if (pos_ < t_.size() && t_[pos_] == ']') { ++pos_; return true; }
        while (true) {
            JsonValue item;
            SkipWs();
            if (!Value(&item, depth + 1)) return false;
            v->a.push_back(std::move(item));
            SkipWs();
            if (pos_ >= t_.size()) return false;
            if (t_[pos_] == ',') { ++pos_; continue; }
            if (t_[pos_] == ']') { ++pos_; return true; }
            return false;
        }
    }

    bool Object(JsonValue *v, int depth)
    {
        v->type = JsonValue::Type::Object;
        ++pos_;
        SkipWs();
        if (pos_ < t_.size() && t_[pos_] == '}') { ++pos_; return true; }
        while (true) {
            SkipWs();
            if (pos_ >= t_.size() || t_[pos_] != '"') return false;
            std::string key;
            if (!String(&key)) return false;
            SkipWs();
            if (pos_ >= t_.size() || t_[pos_] != ':') return false;
            ++pos_;
            SkipWs();
            JsonValue item;
            if (!Value(&item, depth + 1)) return false;
            v->o.emplace_back(std::move(key), std::move(item));
            SkipWs();
            if (pos_ >= t_.size()) return false;
            if (t_[pos_] == ',') { ++pos_; continue; }
            if (t_[pos_] == '}') { ++pos_; return true; }
            return false;
        }
    }

    const std::string &t_;
    size_t pos_ = 0;
};

}  // namespace

bool ParseJson(const std::string &text, JsonValue *out)
{
    if (out == nullptr || text.size() > kMaxSize) return false;
    *out = JsonValue();
    Parser p(text);
    return p.Parse(out);
}

std::string JsonEscape(const std::string &s)
{
    std::string r;
    for (const char c : s) {
        switch (c) {
            case '"': r += "\\\""; break;
            case '\\': r += "\\\\"; break;
            case '\n': r += "\\n"; break;
            case '\r': r += "\\r"; break;
            case '\t': r += "\\t"; break;
            default:
                if (static_cast<unsigned char>(c) < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned>(static_cast<unsigned char>(c)));
                    r += buf;
                } else {
                    r.push_back(c);
                }
        }
    }
    return r;
}

}  // namespace motionaccess
