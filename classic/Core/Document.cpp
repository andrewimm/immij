#include "Document.h"
#include <string.h>

namespace immij {

uint16_t TicksFor(int ms) {
    int t = (ms * 60 + 500) / 1000;
    return t < 1 ? 1 : t > 600 ? 600 : (uint16_t)t;
}

uint16_t MillisecondsFor(int ticks) { return (uint16_t)((ticks * 1000 + 30) / 60); }

void Document::Flatten(int frame, uint8_t *out) const {
    memset(out, 0, (size_t)width * height);
    for (const Layer &layer : layers) {
        if (!layer.isVisible()) continue;
        const Cel &cel = layer.cels[frame];
        if (!cel.pixels.empty()) {
            const uint8_t *p = cel.pixels.data();
            for (size_t i = 0, n = (size_t)width * height; i < n; i++)
                if (p[i]) out[i] = p[i];
        }
        if (!cel.cells.empty()) {
            int tw = tileset.width, th = tileset.height, cols = columns();
            for (int cy = 0; cy < rows(); cy++) {
                for (int cx = 0; cx < cols; cx++) {
                    uint16_t c = cel.cells[cy * cols + cx];
                    if (!c) continue;
                    const uint8_t *tile = tileset.tiles[c & kCellTile].data();
                    for (int y = 0; y < th && cy * th + y < height; y++) {
                        int ty = c & kCellFlipY ? th - 1 - y : y;
                        uint8_t *row = out + (size_t)(cy * th + y) * width + cx * tw;
                        for (int x = 0; x < tw && cx * tw + x < width; x++) {
                            uint8_t v = tile[ty * tw + (c & kCellFlipX ? tw - 1 - x : x)];
                            if (v) row[x] = v;
                        }
                    }
                }
            }
        }
    }
}

}  // namespace immij
