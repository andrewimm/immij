#include "Document.h"
#include "Hot.h"
#include <math.h>
#include <string.h>
#include "MacRoman.h"

namespace immij {

uint16_t TicksFor(int ms) {
    int t = (ms * 60 + 500) / 1000;
    return t < 1 ? 1 : t > 600 ? 600 : (uint16_t)t;
}

uint16_t MillisecondsFor(int ticks) { return (uint16_t)((ticks * 1000 + 30) / 60); }

IMMIJ_HOT void Document::Flatten(int frame, uint8_t *out, int left, int top, int right, int bottom) const {
    if (left < 0) left = 0;
    if (top < 0) top = 0;
    if (right > width) right = width;
    if (bottom > height) bottom = height;
    if (left >= right || top >= bottom) return;
    for (int y = top; y < bottom; y++) memset(out + (size_t)y * width + left, 0, right - left);
    for (int l = 0; l < (int)layers.size(); l++)
        if (layers[l].isVisible()) DrawLayer(l, frame, out, left, top, right, bottom);
}

uint8_t Document::PixelAt(int l, int frame, int x, int y) const {
    for (int i = l < 0 ? (int)layers.size() - 1 : l; i >= (l < 0 ? 0 : l); i--) {
        if (l < 0 && !layers[i].isVisible()) continue;
        const Cel &cel = layers[i].cels[frame];
        uint8_t v = 0;
        if (!cel.pixels.empty()) v = cel.pixels[(size_t)y * width + x];
        if (!cel.cells.empty()) {
            int tw = tileset.width, th = tileset.height;
            uint16_t c = cel.cells[(y / th) * columns() + x / tw];
            if (c) {
                int tx = x % tw, ty = y % th;
                if (c & kCellFlipX) tx = tw - 1 - tx;
                if (c & kCellFlipY) ty = th - 1 - ty;
                v = tileset.tiles[c & kCellTile][ty * tw + tx];
            }
        }
        if (v) return v;
    }
    return 0;
}

IMMIJ_HOT void Document::DrawLayer(int l, int frame, uint8_t *out, int left, int top, int right, int bottom) const {
    const Cel &cel = layers[l].cels[frame];
    if (!cel.pixels.empty()) {
        for (int y = top; y < bottom; y++) {
            const uint8_t *p = cel.pixels.data() + (size_t)y * width;
            uint8_t *o = out + (size_t)y * width;
            for (int x = left; x < right; x++)
                if (p[x]) o[x] = p[x];
        }
    }
    if (!cel.cells.empty()) {
        int tw = tileset.width, th = tileset.height, cols = columns();
        for (int y = top; y < bottom; y++) {
            uint8_t *o = out + (size_t)y * width;
            for (int x = left; x < right; x++) {
                uint16_t c = cel.cells[(y / th) * cols + x / tw];
                if (!c) continue;
                int tx = x % tw, ty = y % th;
                if (c & kCellFlipX) tx = tw - 1 - tx;
                if (c & kCellFlipY) ty = th - 1 - ty;
                uint8_t v = tileset.tiles[c & kCellTile][ty * tw + tx];
                if (v) o[x] = v;
            }
        }
    }
}

// New sprites.

namespace {
struct BuiltIn {
    const char *name;
    const char *colors;  // hex, six digits each
};
const BuiltIn kBuiltIns[] = {
    {"Immij 24", "00000014121D3A35476B6579A39DABD8D3D6FBF7EF5A1A33A32B3BDE5246F4935AFBD07A173A3424694A4FA05AA5CF6B1B25582B55A53F97D68BDDE8452063"
                 "8A3F97D273AEF5BFC1"},
    {"Game Boy", "E0F0C088B068386850102028"},
    {"Grayscale 16", nullptr},  // black, then 0 to 255 in steps of 17
};

int Hex(char c) { return c <= '9' ? c - '0' : (c | 0x20) - 'a' + 10; }
}  // namespace

int BuiltInPaletteCount() { return (int)(sizeof kBuiltIns / sizeof kBuiltIns[0]); }
const char *BuiltInPaletteName(int p) { return kBuiltIns[p].name; }

Document NewDocument(int width, int height, int palette) {
    Document d;
    d.width = (uint16_t)width, d.height = (uint16_t)height;
    const BuiltIn &b = kBuiltIns[palette];
    d.paletteName.assign(b.name, b.name + strlen(b.name));
    d.paletteUnicodeName = UTF8FromMacRoman(d.paletteName);
    if (b.colors) {
        for (const char *c = b.colors; c[0]; c += 6)
            d.colors.push_back({(uint8_t)(Hex(c[0]) << 4 | Hex(c[1])), (uint8_t)(Hex(c[2]) << 4 | Hex(c[3])), (uint8_t)(Hex(c[4]) << 4 | Hex(c[5]))});
    } else {
        d.colors.push_back({0, 0, 0});
        for (int step = 0; step < 16; step++) d.colors.push_back({(uint8_t)(step * 17), (uint8_t)(step * 17), (uint8_t)(step * 17)});
    }
    Layer l;
    const char *name = "Layer 1";
    l.name.assign(name, name + 7);
    l.unicodeName = l.name;
    l.cels.resize(1);
    d.layers.push_back(l);
    d.frames.push_back({TicksFor(100), 100});
    return d;
}

// Resizing.

static double ReadDouble(const uint8_t *p) {
    uint64_t v = 0;
    for (int i = 0; i < 8; i++) v = v << 8 | p[i];
    double d;
    memcpy(&d, &v, 8);
    return d;
}

static void WriteDouble(uint8_t *p, double d) {
    uint64_t v;
    memcpy(&v, &d, 8);
    for (int i = 7; i >= 0; i--, v >>= 8) p[i] = (uint8_t)v;
}

/// Rounds down, as the modern app's anchors do, also for negative numbers.
static int Floor(double v) { return (int)floor(v); }

Document Resized(const Document &d, int width, int height, double anchorX, double anchorY) {
    int ox = Floor((double)(width - d.width) * anchorX), oy = Floor((double)(height - d.height) * anchorY);
    if (d.hasTiles()) {
        ox = Floor((double)ox / d.tileset.width) * d.tileset.width;
        oy = Floor((double)oy / d.tileset.height) * d.tileset.height;
    }
    // Everything but the cels is copied as it is; the cels are rebuilt one at a time, so a classic
    // Mac never holds two copies of the whole sprite.
    Document out;
    out.width = (uint16_t)width, out.height = (uint16_t)height;
    out.isIndexZeroTransparent = d.isIndexZeroTransparent;
    out.paletteName = d.paletteName, out.paletteUnicodeName = d.paletteUnicodeName, out.colors = d.colors;
    out.frames = d.frames, out.tileset = d.tileset, out.extra = d.extra;
    int cols = out.columns(), rows = out.rows(), oldCols = d.columns(), oldRows = d.rows();
    int cx = d.hasTiles() ? ox / d.tileset.width : 0, cy = d.hasTiles() ? oy / d.tileset.height : 0;
    for (const Layer &l : d.layers) {
        Layer n;
        n.flags = l.flags, n.name = l.name, n.unicodeName = l.unicodeName;
        for (const Cel &c : l.cels) {
            Cel moved;
            if (!c.pixels.empty()) {
                moved.pixels.assign((size_t)width * height, 0);
                bool any = false;
                for (int y = 0; y < d.height; y++) {
                    int ny = y + oy;
                    if (ny < 0 || ny >= height) continue;
                    for (int x = 0; x < d.width; x++) {
                        int nx = x + ox;
                        uint8_t v = c.pixels[(size_t)y * d.width + x];
                        if (nx >= 0 && nx < width && v) moved.pixels[(size_t)ny * width + nx] = v, any = true;
                    }
                }
                if (!any) moved.pixels = Bytes();
            }
            if (!c.cells.empty()) {
                moved.cells.assign((size_t)cols * rows, 0);
                bool any = false;
                for (int y = 0; y < oldRows; y++) {
                    for (int x = 0; x < oldCols; x++) {
                        int nx = x + cx, ny = y + cy;
                        uint16_t v = c.cells[(size_t)y * oldCols + x];
                        if (nx >= 0 && nx < cols && ny >= 0 && ny < rows && v) moved.cells[(size_t)ny * cols + nx] = v, any = true;
                    }
                }
                if (!any) moved.cells.clear();
            }
            n.cels.push_back(static_cast<Cel &&>(moved));
        }
        out.layers.push_back(static_cast<Layer &&>(n));
    }
    // The tracing stays lined up with the art: its position is the first two fields of TRAC.
    for (Chunk &c : out.extra) {
        if (memcmp(c.id, "TRAC", 4) || c.body.size() < 16) continue;
        WriteDouble(&c.body[0], ReadDouble(&c.body[0]) + ox);
        WriteDouble(&c.body[8], ReadDouble(&c.body[8]) + oy);
    }
    return out;
}

}  // namespace immij
