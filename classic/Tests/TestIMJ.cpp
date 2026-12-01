// Tests for the classic core, run on the host by classic/Tests/run.sh. The fixtures were written
// by the Swift core (IMJFixtures in Core/Tests), so passing means both read .imj identically.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <string>
#include <vector>

#include "../Core/IMJ.h"
#include "Check.h"
#include "../Core/MacRoman.h"

using namespace immij;

static const uint32_t kSwiftLimit = 2u << 30;  // SpriteFile.maxPixels

Bytes Load(const std::string &name) {
    Bytes b;
    FILE *f = fopen((folder + "/" + name).c_str(), "rb");
    if (!f) {
        printf("missing fixture %s\n", name.c_str());
        exit(2);
    }
    int c;
    while ((c = fgetc(f)) != EOF) b.push_back((uint8_t)c);
    fclose(f);
    return b;
}

std::string Fnv(const uint8_t *p, size_t n) {
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < n; i++) h = (h ^ p[i]) * 16777619u;
    char s[9];
    snprintf(s, sizeof s, "%08x", h);
    return s;
}

static std::string Hex(const Bytes &b) {
    if (b.empty()) return "-";
    std::string s;
    char h[3];
    for (uint8_t v : b) {
        snprintf(h, sizeof h, "%02x", v);
        s += h;
    }
    return s;
}

/// The same description IMJFixtures.describe prints in Swift.
static std::string Describe(const Document &d) {
    std::string s;
    char line[128];
    auto add = [&](const std::string &t) { s += t + "\n"; };
    snprintf(line, sizeof line, "size %d %d", d.width, d.height), add(line);
    snprintf(line, sizeof line, "transparent %d", d.isIndexZeroTransparent ? 1 : 0), add(line);
    add("palette " + Hex(d.paletteName) + " " + std::to_string(d.colors.size()));
    for (const Color &c : d.colors) snprintf(line, sizeof line, "color %d %d %d", c.r, c.g, c.b), add(line);
    if (d.hasTiles()) {
        Bytes all;
        for (const Bytes &t : d.tileset.tiles) all.insert(all.end(), t.begin(), t.end());
        snprintf(line, sizeof line, "tiles %d %d %d ", d.tileset.width, d.tileset.height, (int)d.tileset.tiles.size());
        add(line + Fnv(all));
    }
    for (const Layer &l : d.layers) add("layer " + std::to_string(l.flags) + " " + Hex(l.name));
    for (const Frame &f : d.frames) add("frame " + std::to_string(f.ms));
    for (size_t l = 0; l < d.layers.size(); l++) {
        for (size_t f = 0; f < d.frames.size(); f++) {
            const Cel &c = d.layers[l].cels[f];
            std::string at = std::to_string(l) + " " + std::to_string(f) + " ";
            if (!c.pixels.empty()) add("cel " + at + Fnv(c.pixels));
            if (!c.cells.empty()) {
                Bytes b;
                for (uint16_t v : c.cells) b.push_back(v >> 8), b.push_back((uint8_t)v);
                add("map " + at + Fnv(b));
            }
        }
    }
    Bytes flat((size_t)d.width * d.height);
    for (size_t f = 0; f < d.frames.size(); f++) {
        d.Flatten((int)f, flat.data());
        add("flat " + std::to_string(f) + " " + Fnv(flat));
    }
    bool tracing = false;
    for (const Chunk &c : d.extra) tracing = tracing || memcmp(c.id, "TRAC", 4) == 0;
    add(std::string("tracing ") + (tracing ? "1" : "0"));
    return s;
}

static std::string Text(const Bytes &b) { return std::string(b.begin(), b.end()); }

/// What Swift reports for a file in damage.txt: "error", or "ok" and the description's hash.
static std::string Outcome(const Bytes &b, Document *doc = nullptr) {
    Document d;
    if (ReadIMJ(b.data(), b.size(), d, kSwiftLimit) != kIMJOK) return "error";
    std::string desc = Describe(d);
    if (doc) *doc = d;
    return "ok " + Fnv((const uint8_t *)desc.data(), desc.size());
}

static void TestFixtures() {
    std::string manifest = Text(Load("manifest.txt"));
    int files = 0;
    for (size_t at = 0; at < manifest.size();) {
        size_t end = manifest.find('\n', at);
        std::string line = manifest.substr(at, end - at);
        at = end + 1;
        std::string name = line.substr(0, line.find(' '));
        bool exact = line.find("exact") != std::string::npos;
        Bytes file = Load(name + ".imj");
        Document d;
        const char *why = nullptr;
        IMJResult r = ReadIMJ(file.data(), file.size(), d, kSwiftLimit, &why);
        CHECK(r == kIMJOK, "%s: %s", name.c_str(), why ? why : "");
        std::string expected = Text(Load(name + ".txt")), got = Describe(d);
        CHECK(got == expected, "%s reads differently from Swift:\n--- C++\n%s--- Swift\n%s", name.c_str(), got.c_str(), expected.c_str());
        Bytes saved = WriteIMJ(d);
        if (exact) CHECK(saved == file, "%s: saving changed the bytes (%zu, was %zu)", name.c_str(), saved.size(), file.size());
        Document back;
        CHECK(ReadIMJ(saved.data(), saved.size(), back, kSwiftLimit) == kIMJOK && Describe(back) == expected, "%s: doesn't survive a save", name.c_str());
        files++;
    }
    CHECK(files == 11, "expected 11 fixtures, found %d", files);
}

/// One file per rule in the spec: C++ must reach the same verdict as Swift, down to the kind of error.
static void TestCasesMatchSwift() {
    std::string list = Text(Load("cases.txt"));
    int n = 0;
    for (size_t at = 0; at < list.size();) {
        size_t end = list.find('\n', at);
        std::string line = list.substr(at, end - at), name = line.substr(0, line.find(' ')), want = line.substr(line.find(' ') + 1);
        at = end + 1;
        Bytes file = Load("case-" + name + ".imj");
        Document d;
        const char *why = nullptr;
        IMJResult r = ReadIMJ(file.data(), file.size(), d, kSwiftLimit, &why);
        static const char *const kinds[] = {"ok", "not-imj", "newer", "damaged", "too-large"};
        std::string got = r == kIMJOK ? Outcome(file) : kinds[r];
        CHECK(got == want, "case %s: C++ says %s (%s), Swift says %s", name.c_str(), got.c_str(), why ? why : "", want.c_str());
        // Names that don't fit the layers are ignored, so they aren't written back either.
        if (name.rfind("names-", 0) == 0) CHECK(r == kIMJOK && d.layers[1].unicodeName == UTF8FromMacRoman(d.layers[1].name), "case %s keeps its names", name.c_str());
        n++;
    }
    CHECK(n >= 50, "only %d cases", n);
}

/// Every damaged file Swift accepted, C++ accepts and reads the same; every one it refused, C++ refuses.
static void TestDamageMatchesSwift() {
    Bytes base = Load("tiles.imj");
    std::string list = Text(Load("damage.txt"));
    int lines = 0, accepted = 0;
    for (size_t at = 0; at < list.size();) {
        size_t end = list.find('\n', at);
        std::string line = list.substr(at, end - at);
        at = end + 1;
        if (line.empty() || line[0] == '#') continue;
        size_t sp1 = line.find(' '), sp2 = line.find(' ', sp1 + 1);
        std::string kind = line.substr(0, sp1), edits = line.substr(sp1 + 1, sp2 - sp1 - 1), want = line.substr(sp2 + 1);
        Bytes b = base;
        if (kind == "cut") {
            b.resize(strtoul(edits.c_str(), nullptr, 10));
        } else {
            for (const char *p = edits.c_str(); *p;) {
                char *colon;
                unsigned long offset = strtoul(p, &colon, 10), value = strtoul(colon + 1, (char **)&p, 10);
                b[offset] = (uint8_t)value;
                if (*p == ',') p++;
            }
        }
        Document d;
        std::string got = Outcome(b, &d);
        CHECK(got == want, "%s: C++ says %s, Swift says %s", line.c_str(), got.c_str(), want.c_str());
        if (got != "error") {
            accepted++;
            Bytes saved = WriteIMJ(d);
            CHECK(Outcome(saved) == got, "%s: doesn't survive a save", line.c_str());
        }
        lines++;
    }
    CHECK(lines > 600 && accepted > 100, "only %d damaged files, %d accepted", lines, accepted);
}

static void TestPackBits() {
    // Apple Technical Note TN1023's example.
    const uint8_t row[] = {0xAA, 0xAA, 0xAA, 0x80, 0x00, 0x2A, 0xAA, 0xAA, 0xAA, 0xAA, 0x80, 0x00,
                           0x2A, 0x22, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA};
    const uint8_t packed[] = {0xFE, 0xAA, 0x02, 0x80, 0x00, 0x2A, 0xFD, 0xAA, 0x03, 0x80, 0x00, 0x2A, 0x22, 0xF7, 0xAA};
    Bytes out;
    PackBits(row, sizeof row, out);
    CHECK(out == Bytes(packed, packed + sizeof packed), "packed %zu bytes", out.size());

    // Every length around the 128-byte limits, in each style, unpacks back through the reader.
    uint64_t rng = 5;
    for (int n : {1, 2, 3, 127, 128, 129, 130, 255, 256, 257, 1000, 4096}) {
        for (int style = 0; style < 4; style++) {
            Document d;
            d.width = (uint16_t)n, d.height = 1;
            d.colors.assign(256, Color{0, 0, 0});
            d.frames.push_back({6, 100});
            d.layers.resize(1);
            d.layers[0].cels.resize(1);
            Bytes &p = d.layers[0].cels[0].pixels;
            for (int i = 0; i < n; i++) {
                rng = rng * 6364136223846793005ull + 1442695040888963407ull;
                p.push_back(style == 0 ? rng >> 56 : style == 1 ? 7 : style == 2 ? i / 3 % 2 + 1 : rng >> 62 | 1);
            }
            Bytes file = WriteIMJ(d);
            Document back;
            CHECK(ReadIMJ(file.data(), file.size(), back, kSwiftLimit) == kIMJOK && back.layers[0].cels[0].pixels == p, "length %d style %d", n, style);
            Bytes packedRow;
            PackBits(p.data(), p.size(), packedRow);
            CHECK(packedRow.size() <= (size_t)n + (n + 127) / 128, "length %d style %d packs to %zu", n, style, packedRow.size());
        }
    }
}

/// A classic Mac has a few megabytes: a file asking for more is refused before anything is unpacked.
static void TestMemoryLimit() {
    Bytes file = Load("wide.imj");
    Document d;
    CHECK(ReadIMJ(file.data(), file.size(), d, 4096 * 3 - 1) == kIMJTooLarge, "a cel bigger than the limit");
    CHECK(ReadIMJ(file.data(), file.size(), d, 4096 * 3) == kIMJOK, "a cel exactly at the limit");
}

/// Edits here keep what a newer Immij needs: renaming replaces only that layer's Unicode name.
static void TestEditsKeepNewerData() {
    Bytes file = Load("unicode.imj");
    Document d;
    ReadIMJ(file.data(), file.size(), d, kSwiftLimit);
    CHECK(d.paletteUnicodeName != UTF8FromMacRoman(d.paletteName), "a name Mac OS Roman can't hold");
    Bytes renamed = {'R', 0x8E, 'n', 'a', 'm', 'e', 'd'};  // with é in Mac OS Roman
    d.layers[1].name = renamed;
    d.layers[1].unicodeName = UTF8FromMacRoman(renamed);
    d.frames[0].ticks = 30, d.frames[0].ms = MillisecondsFor(30);
    Bytes saved = WriteIMJ(d);
    Document back;
    CHECK(ReadIMJ(saved.data(), saved.size(), back, kSwiftLimit) == kIMJOK, "reads back");
    CHECK(back.layers[1].name == renamed && back.layers[1].unicodeName == Bytes({'R', 0xC3, 0xA9, 'n', 'a', 'm', 'e', 'd'}), "renamed");
    CHECK(back.paletteUnicodeName == d.paletteUnicodeName && back.paletteUnicodeName != UTF8FromMacRoman(back.paletteName), "the palette keeps its Unicode name");
    CHECK(back.frames[0].ms == 500 && back.frames[1].ms == d.frames[1].ms, "timing");
    CHECK(back.extra.size() == 1 && memcmp(back.extra[0].id, "TRAC", 4) == 0, "tracing kept");
}

/// Mac OS Roman reads as Unicode exactly as the Swift core reads it.
static void TestMacRoman() {
    std::string text = Text(Load("macroman.txt"));
    for (int b = 0; b < 256; b++) {
        std::string want = text.substr(0, text.find('\n'));
        text = text.substr(text.find('\n') + 1);
        std::string got;
        char hex[3];
        for (uint8_t v : UTF8FromMacRoman(Bytes(1, (uint8_t)b))) snprintf(hex, sizeof hex, "%02x", v), got += hex;
        CHECK(got == want, "byte %02x reads as %s, Swift says %s", b, got.c_str(), want.c_str());
    }
}

/// Random damage to every fixture: refused or read, never a crash (the sanitizers watch).
static void TestHostileFiles() {
    uint64_t rng = 9;
    auto r = [&](size_t n) {
        rng = rng * 6364136223846793005ull + 1442695040888963407ull;
        return (size_t)((rng >> 33) % (n ? n : 1));
    };
    int read = 0, total = 0;
    for (const char *name : {"one-pixel", "sample", "timing", "unicode", "tiles", "wide", "picture", "stale", "unknown-chunk", "colors", "many"}) {
        Bytes good = Load(std::string(name) + ".imj");
        for (size_t n = 0; n < good.size(); n += 1 + good.size() / 200) {
            Document d;
            ReadIMJ(good.data(), n, d, kSwiftLimit);
        }
        for (int i = 0; i < 2000; i++) {
            Bytes b = good;
            for (size_t k = 1 + r(4); k; k--) {
                const uint8_t values[] = {0, 0xFF, 0x80, 0x7F, 1, (uint8_t)r(256)};
                b[r(b.size())] = values[r(6)];
            }
            Document d;
            total++;
            if (ReadIMJ(b.data(), b.size(), d, kSwiftLimit) != kIMJOK) continue;
            read++;
            for (const Layer &l : d.layers)
                for (const Cel &c : l.cels)
                    for (uint8_t v : c.pixels) CHECK(v < d.colors.size(), "%s: pixel %d of %zu colors", name, v, d.colors.size());
            std::string before = Describe(d);
            Bytes saved = WriteIMJ(d);
            Document back;
            CHECK(ReadIMJ(saved.data(), saved.size(), back, kSwiftLimit) == kIMJOK && Describe(back) == before, "%s: a damaged file that reads doesn't survive a save", name);
        }
    }
    printf("  %d of %d damaged files were still readable\n", read, total);
}

void RunDrawingTests();
void RunEditorTests();
void RunPaletteTests();
void RunExportTests();

int main(int argc, char **argv) {
    folder = argc > 1 ? argv[1] : "fixtures";
    RunDrawingTests();
    RunEditorTests();
    RunPaletteTests();
    RunExportTests();
    TestFixtures();
    TestCasesMatchSwift();
    TestDamageMatchesSwift();
    TestPackBits();
    TestMemoryLimit();
    TestEditsKeepNewerData();
    TestMacRoman();
    TestHostileFiles();
    printf("%d checks, %d failed\n", checks, failures);
    return failures ? 1 : 0;
}
