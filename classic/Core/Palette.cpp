#include "Palette.h"
#include "MacRoman.h"
#include <stdio.h>
#include <string.h>

// Swift reads these files as Unicode text, splitting lines and words the way Swift's String
// does, and Immij JSON with Foundation's JSONDecoder. This follows both closely enough to agree on
// every case in the fixtures, quirks included: the decoder accepts trailing commas, keeps the
// first of two keys with the same name, and checks little in values it doesn't decode.

namespace immij {

namespace {

typedef std::vector<uint32_t> Text;

bool DecodeUTF8(const uint8_t *p, const uint8_t *end, Text &out) {
    while (p < end) {
        uint8_t c = *p++;
        if (c < 0x80) {
            out.push_back(c);
            continue;
        }
        int extra = c >= 0xC2 && c <= 0xDF ? 1 : c >= 0xE0 && c <= 0xEF ? 2 : c >= 0xF0 && c <= 0xF4 ? 3 : -1;
        if (extra < 0 || end - p < extra) return false;
        uint32_t v = c & (0x3F >> extra);
        for (int i = 0; i < extra; i++) {
            if ((p[i] & 0xC0) != 0x80) return false;
            v = (v << 6) | (p[i] & 0x3F);
        }
        static const uint32_t least[4] = {0, 0x80, 0x800, 0x10000};
        if (v < least[extra] || v > 0x10FFFF || (v >= 0xD800 && v <= 0xDFFF)) return false;
        p += extra;
        out.push_back(v);
    }
    return true;
}

void AppendUTF8(uint32_t v, Bytes &out) {
    if (v < 0x80) {
        out.push_back((uint8_t)v);
    } else if (v < 0x800) {
        out.push_back((uint8_t)(0xC0 | v >> 6));
        out.push_back((uint8_t)(0x80 | (v & 0x3F)));
    } else if (v < 0x10000) {
        out.push_back((uint8_t)(0xE0 | v >> 12));
        out.push_back((uint8_t)(0x80 | ((v >> 6) & 0x3F)));
        out.push_back((uint8_t)(0x80 | (v & 0x3F)));
    } else {
        out.push_back((uint8_t)(0xF0 | v >> 18));
        out.push_back((uint8_t)(0x80 | ((v >> 12) & 0x3F)));
        out.push_back((uint8_t)(0x80 | ((v >> 6) & 0x3F)));
        out.push_back((uint8_t)(0x80 | (v & 0x3F)));
    }
}

Bytes UTF8(const uint32_t *p, const uint32_t *end) {
    Bytes out;
    while (p < end) AppendUTF8(*p++, out);
    return out;
}

/// Foundation's CharacterSet.whitespaces: tab and the space separators.
bool IsSpace(uint32_t c) {
    return c == 0x09 || c == 0x20 || c == 0xA0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200A) || c == 0x202F || c == 0x205F ||
           c == 0x3000;
}

/// Swift's Character.isNewline.
bool IsNewline(uint32_t c) { return (c >= 0x0A && c <= 0x0D) || c == 0x85 || c == 0x2028 || c == 0x2029; }

/// Marks that join the character before them into one Swift Character: the common ones. A
/// space followed by one still counts as a space, and "Name:" followed by one isn't "Name:".
bool IsExtending(uint32_t c) {
    return (c >= 0x0300 && c <= 0x036F) || (c >= 0x1AB0 && c <= 0x1AFF) || (c >= 0x1DC0 && c <= 0x1DFF) || c == 0x200C ||
           c == 0x200D || (c >= 0x20D0 && c <= 0x20FF) || (c >= 0xFE00 && c <= 0xFE0F) || (c >= 0xFE20 && c <= 0xFE2F) ||
           (c >= 0x1F3FB && c <= 0x1F3FF) || (c >= 0xE0020 && c <= 0xE007F) || (c >= 0xE0100 && c <= 0xE01EF);
}

Text Trimmed(const uint32_t *p, const uint32_t *end) {
    while (p < end && IsSpace(*p)) p++;
    while (end > p && IsSpace(end[-1])) end--;
    return Text(p, end);
}

bool HasPrefix(const Text &line, const char *prefix) {
    size_t n = strlen(prefix);
    if (line.size() < n) return false;
    for (size_t i = 0; i < n; i++)
        if (line[i] != (uint8_t)prefix[i]) return false;
    return line.size() == n || !IsExtending(line[n]);
}

bool Is(const Text &line, const char *s) { return line.size() == strlen(s) && HasPrefix(line, s); }

int HexDigit(uint32_t c) {
    if (c >= '0' && c <= '9') return (int)(c - '0');
    if (c >= 'a' && c <= 'f') return (int)(c - 'a' + 10);
    if (c >= 'A' && c <= 'F') return (int)(c - 'A' + 10);
    return -1;
}

/// RGB(hex:): six hex digits, after an optional "#", with spaces around.
bool HexColor(const uint32_t *p, const uint32_t *end, Color &out) {
    Text t = Trimmed(p, end);
    size_t i = !t.empty() && t[0] == '#' ? 1 : 0;
    if (t.size() - i != 6) return false;
    uint8_t v[3];
    for (int k = 0; k < 3; k++) {
        int hi = HexDigit(t[i + 2 * k]), lo = HexDigit(t[i + 2 * k + 1]);
        if (hi < 0 || lo < 0) return false;
        v[k] = (uint8_t)(hi * 16 + lo);
    }
    out = Color{v[0], v[1], v[2]};
    return true;
}

/// UInt8("..."): an optional sign, then decimal digits; minus only for zero.
bool Byte(const Text &word, uint8_t &out) {
    size_t i = 0;
    bool negative = false;
    if (!word.empty() && (word[0] == '+' || word[0] == '-')) negative = word[0] == '-', i = 1;
    if (i == word.size()) return false;
    unsigned v = 0;
    for (; i < word.size(); i++) {
        if (word[i] < '0' || word[i] > '9') return false;
        v = v * 10 + (word[i] - '0');
        if (v > 255) return false;
    }
    if (negative && v != 0) return false;
    out = (uint8_t)v;
    return true;
}

/// The first three words of a line as a color, as GIMP and JASC write them.
bool Triple(const Text &line, Color &out) {
    std::vector<Text> words;
    size_t i = 0;
    while (i < line.size() && words.size() < 3) {
        if (IsSpace(line[i])) {
            for (i++; i < line.size() && IsExtending(line[i]); i++) {}
            continue;
        }
        Text word;
        while (i < line.size() && !IsSpace(line[i])) word.push_back(line[i++]);
        words.push_back(word);
    }
    uint8_t v[3];
    if (words.size() < 3 || !Byte(words[0], v[0]) || !Byte(words[1], v[1]) || !Byte(words[2], v[2])) return false;
    out = Color{v[0], v[1], v[2]};
    return true;
}

/// JSON, read as JSONDecoder reads an Immij palette.
struct JSON {
    const uint8_t *p, *end;

    void Space() {
        while (p < end && (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r')) p++;
    }
    bool Take(char c) {
        if (p == end || *p != (uint8_t)c) return false;
        p++;
        return true;
    }
    bool Word(const char *w) {
        size_t n = strlen(w);
        if ((size_t)(end - p) < n || memcmp(p, w, n)) return false;
        p += n;
        return true;
    }
    bool Hex4(uint32_t &v) {
        if (end - p < 4) return false;
        v = 0;
        for (int i = 0; i < 4; i++) {
            int d = HexDigit(p[i]);
            if (d < 0) return false;
            v = v * 16 + (uint32_t)d;
        }
        p += 4;
        return true;
    }

    /// A string it won't decode: only \u needs to be well formed.
    bool SkipString() {
        if (!Take('"')) return false;
        while (p < end) {
            uint8_t c = *p++;
            if (c == '"') return true;
            if (c == '\\') {
                if (p == end) return false;
                uint32_t v;
                if (*p++ == 'u' && !Hex4(v)) return false;
            }
        }
        return false;
    }

    /// A string it decodes, strictly.
    bool String(Bytes &out) {
        if (!Take('"')) return false;
        out.clear();
        const uint8_t *run = p;
        Bytes raw;
        while (p < end) {
            uint8_t c = *p;
            if (c == '"') {
                raw.insert(raw.end(), run, p);
                p++;
                Text check;
                if (!DecodeUTF8(raw.data(), raw.data() + raw.size(), check)) return false;
                out = raw;
                return true;
            }
            if (c < 0x20) return false;
            if (c != '\\') {
                p++;
                continue;
            }
            raw.insert(raw.end(), run, p);
            p++;
            if (p == end) return false;
            uint32_t v;
            switch (*p++) {
            case '"': raw.push_back('"'); break;
            case '\\': raw.push_back('\\'); break;
            case '/': raw.push_back('/'); break;
            case 'b': raw.push_back('\b'); break;
            case 'f': raw.push_back('\f'); break;
            case 'n': raw.push_back('\n'); break;
            case 'r': raw.push_back('\r'); break;
            case 't': raw.push_back('\t'); break;
            case 'u':
                if (!Hex4(v)) return false;
                if (v >= 0xDC00 && v <= 0xDFFF) return false;
                if (v >= 0xD800 && v <= 0xDBFF) {
                    uint32_t low;
                    if (!Word("\\u") || !Hex4(low) || low < 0xDC00 || low > 0xDFFF) return false;
                    v = 0x10000 + ((v - 0xD800) << 10) + (low - 0xDC00);
                }
                AppendUTF8(v, raw);
                break;
            default:
                return false;
            }
            run = p;
        }
        return false;
    }

    /// Any value it won't decode. Numbers are whatever starts with a digit or minus and runs on
    /// through digits, signs, points and exponents.
    bool Skip() {
        if (p == end) return false;
        switch (*p) {
        case '"': return SkipString();
        case '{': return Members(nullptr);
        case '[': return Elements(nullptr);
        case 't': return Word("true");
        case 'f': return Word("false");
        case 'n': return Word("null");
        default:
            if (*p != '-' && (*p < '0' || *p > '9')) return false;
            for (p++; p < end && ((*p >= '0' && *p <= '9') || *p == '.' || *p == 'e' || *p == 'E' || *p == '+' || *p == '-'); p++) {}
            return true;
        }
    }

    /// An object; with `found`, notes where the first "name" and "colors" values start.
    bool Members(const uint8_t **found) {
        if (!Take('{')) return false;
        Space();
        if (Take('}')) return true;
        for (;;) {
            Space();
            const uint8_t *key = p;
            if (!SkipString()) return false;
            if (found) {
                const uint8_t *after = p;
                p = key;
                Bytes k;
                bool decoded = String(k);
                p = after;
                if (decoded) {
                    for (int i = 0; i < 2; i++)
                        if (!found[i] && k.size() == strlen(i ? "colors" : "name") && !memcmp(k.data(), i ? "colors" : "name", k.size()))
                            found[i] = (const uint8_t *)1;  // the value comes next
                }
            }
            Space();
            if (!Take(':')) return false;
            Space();
            if (found)
                for (int i = 0; i < 2; i++)
                    if (found[i] == (const uint8_t *)1) found[i] = p;
            if (!Skip()) return false;
            Space();
            if (Take('}')) return true;
            if (!Take(',')) return false;
            Space();
            if (Take('}')) return true;
        }
    }

    /// An array; with `colors`, decodes each element as a color.
    bool Elements(std::vector<Color> *colors) {
        if (!Take('[')) return false;
        Space();
        if (Take(']')) return true;
        for (;;) {
            Space();
            if (colors) {
                Bytes s;
                Text t;
                Color c;
                if (!String(s) || !DecodeUTF8(s.data(), s.data() + s.size(), t) || !HexColor(t.data(), t.data() + t.size(), c))
                    return false;
                colors->push_back(c);
            } else if (!Skip()) {
                return false;
            }
            Space();
            if (Take(']')) return true;
            if (!Take(',')) return false;
            Space();
            if (Take(']')) return true;
        }
    }
};

bool ReadJSON(const uint8_t *data, size_t length, Palette &out) {
    JSON j = {data, data + length};
    if (length >= 3 && !memcmp(data, "\xEF\xBB\xBF", 3)) j.p += 3;
    j.Space();
    const uint8_t *found[2] = {nullptr, nullptr};
    if (!j.Members(found)) return false;
    j.Space();
    if (j.p != j.end || !found[0] || !found[1]) return false;
    Palette p;
    JSON name = {found[0], data + length}, colors = {found[1], data + length};
    if (!name.String(p.name) || !colors.Elements(&p.colors)) return false;
    if (p.colors.empty() || p.colors.size() > 256) return false;
    out = p;
    return true;
}

}  // namespace

bool ReadPaletteJSON(const uint8_t *data, size_t length, Palette &out) { return ReadJSON(data, length, out); }

PaletteResult ReadPalette(const uint8_t *data, size_t length, const Bytes &fallbackName, Palette &out, int *count) {
    if (ReadJSON(data, length, out)) return kPaletteOK;
    Text text;
    if (!DecodeUTF8(data, data + length, text)) return kPaletteUnrecognised;
    if (!text.empty() && text[0] == 0xFEFF) text.erase(text.begin());

    // Lines, without empty ones, each trimmed.
    std::vector<Text> lines;
    for (size_t i = 0; i < text.size();) {
        size_t start = i;
        while (i < text.size() && !IsNewline(text[i])) i++;
        if (i > start) lines.push_back(Trimmed(text.data() + start, text.data() + i));
        while (i < text.size() && IsNewline(text[i])) i++;
    }

    Palette p;
    p.name = fallbackName;
    Color c;
    if (!lines.empty() && Is(lines[0], "GIMP Palette")) {
        for (size_t i = 1; i < lines.size(); i++) {
            if (HasPrefix(lines[i], "Name:")) {
                Text name = Trimmed(lines[i].data() + 5, lines[i].data() + lines[i].size());
                p.name = UTF8(name.data(), name.data() + name.size());
            } else if (Triple(lines[i], c)) {
                p.colors.push_back(c);
            }
        }
    } else if (!lines.empty() && Is(lines[0], "JASC-PAL")) {
        for (size_t i = 3; i < lines.size(); i++)
            if (Triple(lines[i], c)) p.colors.push_back(c);
    } else {
        for (const Text &line : lines) {
            if (line.empty() || HasPrefix(line, ";")) continue;
            if (!HexColor(line.data(), line.data() + line.size(), c)) return kPaletteUnrecognised;
            p.colors.push_back(c);
        }
    }
    if (p.colors.empty()) return kPaletteUnrecognised;
    if (p.colors.size() > 256) {
        if (count) *count = (int)p.colors.size();
        return kPaletteTooMany;
    }
    out = p;
    return kPaletteOK;
}

static void Append(Bytes &out, const char *s) { out.insert(out.end(), s, s + strlen(s)); }

Bytes PaletteGPL(const Palette &p, const char *newline) {
    Bytes out;
    Append(out, "GIMP Palette");
    Append(out, newline);
    Append(out, "Name: ");
    out.insert(out.end(), p.name.begin(), p.name.end());
    Append(out, newline);
    Append(out, "Columns: 8");
    Append(out, newline);
    Append(out, "#");
    Append(out, newline);
    for (const Color &c : p.colors) {
        char line[32];
        snprintf(line, sizeof line, "%d %d %d\t#%02X%02X%02X", c.r, c.g, c.b, c.r, c.g, c.b);
        Append(out, line);
        Append(out, newline);
    }
    return out;
}

Bytes PaletteHexList(const Palette &p, const char *newline) {
    Bytes out;
    for (const Color &c : p.colors) {
        char line[8];
        snprintf(line, sizeof line, "%02x%02x%02x", c.r, c.g, c.b);
        Append(out, line);
        Append(out, newline);
    }
    return out;
}

Bytes PaletteJSON(const Palette &p) {
    // JSONEncoder, pretty-printed with sorted keys: it escapes slashes and control characters,
    // and leaves the rest of Unicode as it is.
    Bytes out;
    Append(out, "{\n  \"colors\" : [\n");
    for (size_t i = 0; i < p.colors.size(); i++) {
        char line[24];
        snprintf(line, sizeof line, "    \"#%02X%02X%02X\"%s\n", p.colors[i].r, p.colors[i].g, p.colors[i].b, i + 1 < p.colors.size() ? "," : "");
        Append(out, line);
    }
    Append(out, "  ],\n  \"name\" : \"");
    for (uint8_t c : p.name) {
        const char *escape = c == '"' ? "\\\"" : c == '\\' ? "\\\\" : c == '/' ? "\\/" : c == '\b' ? "\\b" : c == '\f' ? "\\f" : c == '\n' ? "\\n"
                           : c == '\r' ? "\\r" : c == '\t' ? "\\t" : nullptr;
        char code[8];
        if (!escape && c < 0x20) snprintf(code, sizeof code, "\\u%04x", c), escape = code;
        if (escape) Append(out, escape);
        else out.push_back(c);
    }
    Append(out, "\"\n}");
    return out;
}

Palette PaletteOf(const Document &doc) {
    Palette p;
    p.name = doc.paletteUnicodeName;
    p.colors = doc.colors;
    return p;
}

Palette BuiltInPalette(int which) { return PaletteOf(NewDocument(1, 1, which)); }

Document NewDocument(int width, int height, const Palette &p) {
    Document d = NewDocument(width, height, 0);
    d.colors = p.colors;
    d.paletteUnicodeName = p.name;
    d.paletteName = MacRomanFromUTF8(p.name);
    return d;
}

}  // namespace immij
