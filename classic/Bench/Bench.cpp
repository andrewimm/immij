// Bench: times what a classic Mac spends its time on in Immij, to compare compiler settings.
// Built by bench.sh at -O3, -O2 and -Os for 68k and PowerPC; each copy adds its results to
// "Bench <name>" on the Desktop and quits. The canvas loops are copies of DocWindow::Compose and
// ComposeRGB, which live in the app, not the core.
#include <Multiverse.h>
#include <stdio.h>
#include <string.h>
#include <string>
#include "../Core/Hot.h"
#include "../Core/Editor.h"
#include "../Core/Export.h"
#include "../Core/IMJ.h"
#include "../Core/View.h"

using namespace immij;

static uint32_t gSeed = 12345;
static int Random(int n) {
    gSeed = gSeed * 1103515245 + 12345;
    return (int)((gSeed >> 16) % (uint32_t)n);
}

/// 160 x 120, eight layers, six frames: bands of noise with see-through gaps, like real art.
static Document Sample() {
    Document d = NewDocument(160, 120, 0);
    d.layers.resize(8, d.layers[0]);
    d.frames.resize(6, d.frames[0]);
    for (size_t l = 0; l < d.layers.size(); l++) {
        d.layers[l].cels.assign(6, Cel());
        for (int f = 0; f < 6; f++) {
            Bytes &p = d.layers[l].cels[f].pixels;
            p.assign(160 * 120, 0);
            for (int y = 0; y < 120; y++)
                for (int x = 0; x < 160; x++)
                    if ((y / 8 + (int)l + f) % 3 == 0) p[y * 160 + x] = (uint8_t)(1 + (x / 3 + y / 5 + (int)l) % 20);
        }
    }
    return d;
}

static const int kChecker = 8;

/// DocWindow::Compose: each sprite pixel a zoom x zoom square of its index.
IMMIJ_HOT static void Compose8(const Bytes &flat, int width, int zoom, uint8_t *base, long rowBytes, int w, int h, bool see) {
    const uint8_t checker[2] = {250, 251};
    for (int sy = 0; sy < h; sy++) {
        const uint8_t *src = flat.data() + (size_t)(sy / zoom) * width;
        uint8_t *out = base + sy * rowBytes;
        int x = 0, sub = 0, band = sy / kChecker;
        for (int sx = 0; sx < w; sx++) {
            uint8_t v = src[x];
            out[sx] = v || !see ? v : checker[(sx / kChecker + band) & 1];
            if (++sub == zoom) sub = 0, x++;
        }
    }
}

/// DocWindow::ComposeRGB with the pixel grid, 8-pixel guides and two onion skins.
IMMIJ_HOT static void ComposeRGB(const Document &doc, const Bytes &flat, const std::vector<OnionSkin> &skins, const std::vector<Bytes> &skinPixels,
                       int zoom, uint8_t *base, long rowBytes, int w, int h) {
    int n = (int)doc.colors.size(), gw = 8, gh = 8;
    const Color squares[2] = {{255, 255, 255}, {204, 204, 204}};
    for (int sy = 0; sy < h; sy++) {
        int py = sy, y = py / zoom;
        size_t row = (size_t)y * doc.width;
        const uint8_t *src = flat.data() + row;
        uint8_t *out = base + sy * rowBytes;
        bool top = py % zoom == 0, tileTop = top && y % gh == 0 && y != 0;
        int x = 0, sub = 0, band = py / kChecker;
        for (int sx = 0; sx < w; sx++, out += 4) {
            uint8_t v = src[x];
            Color c;
            if (v) {
                c = doc.colors[v < n ? v : n - 1];
            } else {
                c = squares[(sx / kChecker + band) & 1];
                for (size_t g = 0; g < skins.size(); g++)
                    if (uint8_t o = skinPixels[g][row + x]) c = Ghost(c, doc.colors[o < n ? o : n - 1], skins[g]);
            }
            bool left = sub == 0;
            if (tileTop || (left && x % gw == 0 && x != 0)) c = TileLine(c);
            if (left || top) c = PixelLine(c);
            out[0] = 0, out[1] = c.r, out[2] = c.g, out[3] = c.b;
            if (++sub == zoom) sub = 0, x++;
        }
    }
}

static std::string gOut;
static void Report(const char *name, unsigned long ticks, int reps) {
    char line[96];
    // Milliseconds each, from sixtieths of a second.
    snprintf(line, sizeof line, "%-12s %8lu ms\r", name, ticks * 1000 / 60 / (unsigned long)reps);
    printf("%s\n", line);
    gOut += line;
}

/// The fastest of five tries: the emulator's speed wanders with the host, and anything that
/// interferes only ever makes a try slower.
#define TIME(name, reps, body)                                        \
    do {                                                              \
        unsigned long best = ~0UL;                                    \
        for (int round = 0; round < 5; round++) {                     \
            unsigned long start = TickCount();                        \
            for (int rep = 0; rep < (reps); rep++) { body; }          \
            unsigned long took = TickCount() - start;                 \
            if (took < best) best = took;                             \
        }                                                             \
        Report(name, best, (reps));                                   \
    } while (0)

static void Save(const char *name) {
    short vRefNum;
    long dirID;
    if (FindFolder(-32768 /* kOnSystemDisk */, 'desk', true, &vRefNum, &dirID)) return;
    Str255 pname;
    std::string n = std::string("Bench ") + name;
    pname[0] = (unsigned char)n.size();
    memcpy(pname + 1, n.data(), n.size());
    FSSpec spec;
    FSMakeFSSpec(vRefNum, dirID, pname, &spec);
    // Added to, so each run of this build lands in one file.
    FSpCreate(&spec, 'ttxt', 'TEXT', 0);
    short ref;
    if (FSpOpenDF(&spec, fsRdWrPerm, &ref)) return;
    SetFPos(ref, fsFromLEOF, 0);
    long length = (long)gOut.size();
    FSWrite(ref, &length, gOut.data());
    FSClose(ref);
}

int main() {
    gOut = std::string(BENCH_NAME) + "\r";
    Document doc = Sample();
    Bytes flat((size_t)doc.width * doc.height);
    doc.Flatten(0, flat.data());
    const int w = 400, h = 300, zoom = 8;
    std::vector<uint8_t> screen((size_t)w * h * 4);

    TIME("flatten", 10, doc.Flatten(rep % 6, flat.data()));
    doc.Flatten(0, flat.data());
    TIME("compose8", 10, Compose8(flat, doc.width, zoom, screen.data(), w, w, h, true));
    std::vector<OnionSkin> skins = OnionSkins(1, 6, 1, 1);
    std::vector<Bytes> skinPixels(skins.size(), Bytes(flat.size()));
    for (size_t i = 0; i < skins.size(); i++) doc.Flatten(skins[i].frame, skinPixels[i].data());
    TIME("composeRGB", 3, ComposeRGB(doc, flat, skins, skinPixels, zoom, screen.data(), w * 4, w, h));

    Editor e(NewDocument(256, 256, 0));
    e.brush = 3;
    TIME("strokes", 10, {
        e.Down({Random(256), Random(256)}, false, false, false);
        for (int k = 0; k < 50; k++) e.Drag({Random(256), Random(256)});
        e.Up();
    });
    Editor f(NewDocument(256, 256, 0));
    Bytes &noise = f.doc.layers[0].cels[0].pixels;
    noise.assign(256 * 256, 0);
    for (uint8_t &v : noise) v = Random(5) ? 0 : 1 + Random(3);
    f.tool = kFill;
    TIME("fill", 6, {
        f.foreground = 4 + rep % 2;
        f.Down({128, 128}, false, false, false);
        f.Up();
    });

    ExportOptions o;
    o.scale = 2;
    o.format = kExportGIF;
    TIME("gif", 1, Export(doc, o, Bytes(1, 'b')));
    o.format = kExportPNG;
    TIME("png", 2, Export(doc, o, Bytes(1, 'b')));
    Bytes file;
    TIME("write imj", 2, file = WriteIMJ(doc));
    TIME("read imj", 2, {
        Document back;
        ReadIMJ(file.data(), file.size(), back, 1u << 30);
    });
    Save(BENCH_NAME);
    ExitToShell();
    return 0;
}
