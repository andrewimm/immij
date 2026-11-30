// Palette files must read exactly as the Swift core reads them, and exports and Mac OS Roman
// names must match its bytes: fixtures/palettetext.txt holds Swift's results.
#include <stdlib.h>
#include <string.h>
#include <sstream>
#include "../Core/Editor.h"
#include "../Core/IMJ.h"
#include "../Core/MacRoman.h"
#include "../Core/Palette.h"
#include "Check.h"

using namespace immij;

namespace {

Bytes Hex(const std::string &h) {
    Bytes b;
    if (h == "-") return b;
    for (size_t i = 0; i + 1 < h.size(); i += 2) b.push_back((uint8_t)strtoul(h.substr(i, 2).c_str(), nullptr, 16));
    return b;
}

std::string HexOf(const Bytes &b) {
    if (b.empty()) return "-";
    std::string s;
    char two[3];
    for (uint8_t v : b) snprintf(two, sizeof two, "%02x", v), s += two;
    return s;
}

Bytes RGB(const std::vector<Color> &colors) {
    Bytes b;
    for (const Color &c : colors) b.push_back(c.r), b.push_back(c.g), b.push_back(c.b);
    return b;
}

std::vector<Color> Colors(const Bytes &rgb) {
    std::vector<Color> c;
    for (size_t i = 0; i + 2 < rgb.size(); i += 3) c.push_back(Color{rgb[i], rgb[i + 1], rgb[i + 2]});
    return c;
}

void AppendUTF8(uint32_t v, Bytes &out) {
    if (v < 0x80) out.push_back((uint8_t)v);
    else if (v < 0x800) out.push_back((uint8_t)(0xC0 | v >> 6)), out.push_back((uint8_t)(0x80 | (v & 0x3F)));
    else if (v < 0x10000)
        out.push_back((uint8_t)(0xE0 | v >> 12)), out.push_back((uint8_t)(0x80 | ((v >> 6) & 0x3F))), out.push_back((uint8_t)(0x80 | (v & 0x3F)));
    else
        out.push_back((uint8_t)(0xF0 | v >> 18)), out.push_back((uint8_t)(0x80 | ((v >> 12) & 0x3F))),
            out.push_back((uint8_t)(0x80 | ((v >> 6) & 0x3F))), out.push_back((uint8_t)(0x80 | (v & 0x3F)));
}

}  // namespace

static void TestAgainstSwift() {
    Bytes file = Load("palettetext.txt");
    std::istringstream lines(std::string((const char *)file.data(), file.size()));
    std::string line;
    int counts[4] = {0}, roman = 0;
    std::vector<Bytes> romanWant(0x30000, Bytes(1, '?'));
    while (std::getline(lines, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream in(line);
        std::string op, a, b, eq, want, w1, w2;
        in >> op >> a >> b;
        if (op == "parse") {
            in >> eq >> want;
            Bytes data = Hex(a);
            Palette p;
            int count = 0;
            PaletteResult r = ReadPalette(data.data(), data.size(), Hex(b), p, &count);
            std::string got = r == kPaletteOK ? "ok " + HexOf(p.name) + " " + HexOf(RGB(p.colors))
                              : r == kPaletteTooMany ? "toomany " + std::to_string(count) : "unrecognised";
            in >> w1 >> w2;
            if (want == "ok") want += " " + w1 + " " + w2;
            else if (want == "toomany") want += " " + w1;
            CHECK(got == want, "%s: got %s, Swift %s", line.substr(0, 100).c_str(), got.substr(0, 60).c_str(), want.substr(0, 60).c_str());
            counts[r]++;
        } else if (op == "gpl" || op == "hexlist") {
            in >> eq >> want;
            Palette p;
            p.name = Hex(a), p.colors = Colors(Hex(b));
            CHECK(HexOf(op == "gpl" ? PaletteGPL(p) : PaletteHexList(p)) == want, "%s export of %s", op.c_str(), a.c_str());
            counts[3]++;
        } else if (op == "json") {
            in >> eq >> want;
            Palette p, back;
            p.name = Hex(a), p.colors = Colors(Hex(b));
            Bytes json = PaletteJSON(p);
            CHECK(HexOf(json) == want, "library JSON for %s", a.c_str());
            CHECK(ReadPaletteJSON(json.data(), json.size(), back) && back.name == p.name && RGB(back.colors) == RGB(p.colors), "and back");
            counts[3]++;
        } else if (op == "roman") {
            // roman <code point> = <bytes>
            romanWant[strtoul(a.c_str(), nullptr, 16)] = Hex(want = (in >> want, want));
            romanWant[strtoul(a.c_str(), nullptr, 16)] = Hex(line.substr(line.rfind(' ') + 1));
            roman++;
        }
    }
    CHECK(counts[kPaletteOK] > 1000 && counts[kPaletteUnrecognised] > 500 && counts[kPaletteTooMany] >= 10 && counts[3] > 100,
          "too few cases: %d %d %d %d", counts[0], counts[1], counts[2], counts[3]);
    // Every code point Swift tried, one at a time; those it didn't list become "?".
    CHECK(roman == 257, "%d Mac OS Roman entries", roman);
    for (uint32_t v = 0; v < 0x30000; v++) {
        if (v >= 0xD800 && v <= 0xDFFF) continue;
        Bytes utf8;
        AppendUTF8(v, utf8);
        Bytes got = MacRomanFromUTF8(utf8);
        CHECK(got == romanWant[v], "U+%04X becomes %s, Swift %s", v, HexOf(got).c_str(), HexOf(romanWant[v]).c_str());
    }
    // Names stop at 255 bytes, and bad UTF-8 is a "?".
    CHECK(MacRomanFromUTF8(Bytes(300, 'a')).size() == 255, "255 bytes at most");
    Bytes bad = {'a', 0xFF, 'b', 0xC3};
    CHECK(MacRomanFromUTF8(bad) == Bytes({'a', '?', 'b', '?'}), "bad UTF-8");
}

/// Replacing, undoing and redoing, with the name and the drawing colors.
static void TestReplace() {
    Document d = NewDocument(4, 1, 0);
    d.layers[0].cels[0].pixels = {0, 1, 5, 23};
    Editor e(d);
    e.foreground = 23, e.background = 5;
    Palette gb = BuiltInPalette(1);
    CHECK(gb.colors.size() == 4 && std::string(gb.name.begin(), gb.name.end()) == "Game Boy", "the built-in Game Boy palette");
    e.ReplacePalette(gb, false);
    CHECK(e.doc.layers[0].cels[0].pixels == Bytes({0, 1, 3, 3}), "keeping numbers clamps to the last color");
    CHECK(e.foreground == 3 && e.background == 0, "the drawing colors stay in range");
    CHECK(std::string(e.doc.paletteName.begin(), e.doc.paletteName.end()) == "Game Boy" && e.doc.paletteUnicodeName == gb.name, "renamed");
    e.Undo();
    CHECK(e.doc.colors.size() == 24 && e.doc.layers[0].cels[0].pixels == Bytes({0, 1, 5, 23}), "undo brings it all back");
    CHECK(std::string(e.doc.paletteName.begin(), e.doc.paletteName.end()) == "Immij 24", "and the name");
    e.Redo();
    CHECK(e.doc.colors.size() == 4 && e.foreground < 4, "redo, with the colors in range");
    Palette one;
    one.name = {0xE6, 0x97, 0xA5};  // 日
    one.colors = {Color{9, 9, 9}};
    e.ReplacePalette(one, true);
    bool blank = true;
    for (int x = 0; x < 4; x++) blank = blank && e.doc.PixelAt(0, 0, x, 0) == 0;
    CHECK(blank && e.foreground == 0, "one color: everything is index 0");
    CHECK(e.doc.paletteName == Bytes(1, '?') && e.doc.paletteUnicodeName == one.name, "a name Mac OS Roman can't hold");
    e.RenamePalette(Bytes({'C', 'a', 'f', 0xC3, 0xA9}));
    CHECK(e.doc.paletteName == Bytes({'C', 'a', 'f', 0x8E}) && e.doc.paletteUnicodeName.size() == 5, "renamed in both encodings");
    unsigned long count = e.changeCount;
    e.RenamePalette(e.doc.paletteUnicodeName);
    CHECK(e.changeCount == count, "the same name changes nothing");
    e.Undo();
    CHECK(e.doc.paletteUnicodeName == one.name, "undo renames it back");
    Palette none;
    e.ReplacePalette(none, true);
    CHECK(e.doc.colors.size() == 1, "an empty palette is refused");
}

/// A new sprite from a palette is the sprite File > New makes from the same built-in palette.
static void TestNewFromPalette() {
    for (int i = 0; i < BuiltInPaletteCount(); i++)
        CHECK(WriteIMJ(NewDocument(20, 9, BuiltInPalette(i))) == WriteIMJ(NewDocument(20, 9, i)), "palette %d", i);
    Palette p;
    p.name = {0xF0, 0x9F, 0x8E, 0xA8, ' ', 'A', 'r', 't'};
    p.colors = {Color{1, 2, 3}, Color{4, 5, 6}};
    Document d = NewDocument(3, 3, p), back;
    Bytes file = WriteIMJ(d);
    CHECK(ReadIMJ(file.data(), file.size(), back, 1 << 20) == kIMJOK && back.paletteUnicodeName == p.name && back.colors.size() == 2,
          "a library palette, its Unicode name kept");
}

void RunPaletteTests() {
    TestNewFromPalette();
    TestAgainstSwift();
    TestReplace();
}
