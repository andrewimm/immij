// Immij's document model for classic Mac OS: the C++ counterpart of the Swift core's Sprite,
// shaped by the .imj format (docs/IMJ.md). Portable C++17 with no Toolbox calls, so it builds
// for 68k, PowerPC and Carbon, and for the host, where it's tested against the Swift core.
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <vector>

namespace immij {

typedef std::vector<uint8_t> Bytes;

struct Color {
    uint8_t r, g, b;
};

enum : uint16_t { kLayerVisible = 1, kLayerLocked = 2, kLayerTiles = 4 };

// Map cells are kept as .imj stores them: the tile number in bits 0 to 11, flips in 14 and 15.
enum : uint16_t { kCellTile = 0x0FFF, kCellFlipY = 0x4000, kCellFlipX = 0x8000 };

/// One layer in one frame. Empty when blank, which is how most cels of most sprites are.
struct Cel {
    Bytes pixels;                 // a pixel layer's width × height palette indices
    std::vector<uint16_t> cells;  // a tile layer's columns × rows map cells
};

struct Layer {
    uint16_t flags = kLayerVisible;
    Bytes name;         // Mac OS Roman, at most 255 bytes
    Bytes unicodeName;  // the name in UTF-8, as a newer Immij shows it
    std::vector<Cel> cels;  // one per frame

    bool isVisible() const { return flags & kLayerVisible; }
    bool isTiles() const { return flags & kLayerTiles; }
};

struct Frame {
    uint16_t ticks;  // 1/60 s, 1 to 600: what this app uses
    uint16_t ms;     // what a newer Immij uses; always rounds to `ticks`
};

/// Ticks and milliseconds, rounded the same way by every version of Immij.
uint16_t TicksFor(int ms);
uint16_t MillisecondsFor(int ticks);

struct Tileset {
    uint16_t width = 0, height = 0;  // 0 when the document has no tiles
    std::vector<Bytes> tiles;        // including tile 0, which is always empty
};

/// A chunk this app doesn't edit, written back unchanged: the tracing, and anything newer.
struct Chunk {
    char id[4];
    Bytes body;
};

struct Document {
    uint16_t width = 0, height = 0;
    bool isIndexZeroTransparent = true;
    Bytes paletteName, paletteUnicodeName;  // Mac OS Roman, and UTF-8 as for layers
    std::vector<Color> colors;
    std::vector<Layer> layers;
    std::vector<Frame> frames;
    Tileset tileset;
    std::vector<Chunk> extra;

    bool hasTiles() const { return tileset.width != 0; }
    uint16_t columns() const { return hasTiles() ? (width + tileset.width - 1) / tileset.width : 0; }
    uint16_t rows() const { return hasTiles() ? (height + tileset.height - 1) / tileset.height : 0; }

    /// The visible layers of a frame merged into `out`, width × height indices. Index 0 is
    /// see-through, so higher layers show only where they have color.
    void Flatten(int frame, uint8_t *out) const { Flatten(frame, out, 0, 0, width, height); }
    /// One pixel of a layer, or of all visible layers (`layer` -1), for thumbnails.
    uint8_t PixelAt(int layer, int frame, int x, int y) const;
    /// Draws one layer's frame over `out`, where it has color, within the same bounds.
    void DrawLayer(int layer, int frame, uint8_t *out, int left, int top, int right, int bottom) const;
    /// The same, for only the pixels from (left, top) up to (right, bottom); the rest of `out`
    /// is left alone.
    void Flatten(int frame, uint8_t *out, int left, int top, int right, int bottom) const;
};

/// The palettes a new sprite can start with, as in the modern app: Immij 24, Game Boy and
/// Grayscale 16.
int BuiltInPaletteCount();
const char *BuiltInPaletteName(int palette);

/// A new sprite, as File > New makes one: one layer and one frame of 100 ms, index 0 see-through.
Document NewDocument(int width, int height, int palette);

/// The same sprite on a canvas of a new size. `anchorX` and `anchorY` are 0, 0.5 or 1: where
/// the art stays. With tiles, everything moves by whole tiles so layers stay on the grid.
Document Resized(const Document &doc, int width, int height, double anchorX, double anchorY);

}  // namespace immij
