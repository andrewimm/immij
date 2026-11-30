#include "Document.h"
#include <string.h>

namespace immij {

uint16_t TicksFor(int ms) {
    int t = (ms * 60 + 500) / 1000;
    return t < 1 ? 1 : t > 600 ? 600 : (uint16_t)t;
}

uint16_t MillisecondsFor(int ticks) { return (uint16_t)((ticks * 1000 + 30) / 60); }

void Document::Flatten(int frame, uint8_t *out, int left, int top, int right, int bottom) const {
    if (left < 0) left = 0;
    if (top < 0) top = 0;
    if (right > width) right = width;
    if (bottom > height) bottom = height;
    if (left >= right || top >= bottom) return;
    for (int y = top; y < bottom; y++) memset(out + (size_t)y * width + left, 0, right - left);
    for (const Layer &layer : layers) {
        if (!layer.isVisible()) continue;
        const Cel &cel = layer.cels[frame];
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
}

}  // namespace immij
