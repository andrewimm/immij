// File > Export: the modern app's formats, written as it writes them. No Toolbox calls, so
// it's tested on the host against what the Swift code writes (Tests/fixtures/export.txt).
#pragma once
#include "Document.h"
#include <vector>

namespace immij {

/// Palette indices, `width` × `height`, row by row.
struct Image {
    int width = 0, height = 0;
    Bytes pixels;
    bool valid() const { return width >= 1 && width <= 4096 && height >= 1 && height <= 4096; }
};

/// A frame with its visible layers merged.
Image Flattened(const Document &doc, int frame);
/// Each pixel a `factor` × `factor` square.
Image Scaled(const Image &p, int factor);

// The pieces, each as the Swift core's.
uint32_t CRC32(const uint8_t *data, size_t length);
uint32_t Adler32(const uint8_t *data, size_t length);
/// A zlib stream: DEFLATE with fixed Huffman codes, matching strings up to 32K back.
Bytes Deflate(const uint8_t *data, size_t length);
/// An indexed PNG at the smallest bit depth the palette allows.
Bytes IndexedPNG(const Image &p, const std::vector<Color> &colors, bool transparent);
/// An animated PNG: every frame whole, each shown for its milliseconds.
Bytes AnimatedPNG(const std::vector<Image> &frames, const std::vector<int> &ms, const std::vector<Color> &colors, bool transparent);
/// A looping GIF89a; frame times round to 10 ms.
Bytes AnimatedGIF(const std::vector<Image> &frames, const std::vector<int> &ms, const std::vector<Color> &colors, bool transparent);
/// Full color: RGBA, with index 0 clear when it's see-through, and indices past the palette
/// magenta, as the modern app draws them.
Bytes RGBA(const Image &p, const std::vector<Color> &colors, bool transparent);
Bytes TrueColorPNG(const Image &p, const std::vector<Color> &colors, bool transparent);
/// TIFF, LZW compressed.
Bytes TrueColorTIFF(const Image &p, const std::vector<Color> &colors, bool transparent);

enum SheetLayout { kSheetHorizontal, kSheetVertical, kSheetGrid };
struct SheetOptions {
    SheetLayout layout = kSheetHorizontal;
    int columns = 4, spacing = 0, margin = 0;  // spacing and margin before scaling
};
/// Every frame in one picture, unscaled; invalid when too big.
Image SpriteSheet(const Document &doc, const SheetOptions &o);
/// Aseprite-style JSON for a sheet. `name` and `imageName` are UTF-8.
Bytes SheetJSON(const Document &doc, const SheetOptions &o, const Bytes &name, const Bytes &imageName, int scale);

/// Every tile, the empty one first, `columns` across (or as many as fit), scaled; invalid when
/// too big.
Image TileSheet(const Document &doc, int columns, int scale);
/// Tiled's JSON map of a frame's tile layers.
Bytes TiledMap(const Document &doc, int frame, const Bytes &name, const Bytes &imageName, int columns, int scale);
/// One tile layer's map in a frame, as text: tile numbers, h and v for flips.
Bytes MapCSV(const Document &doc, int frame, int layer);

enum ExportFormat { kExportPNG, kExportRGBAPNG, kExportTIFF, kExportGIF, kExportAPNG, kExportSequence, kExportSheet, kExportTiles, kExportFormatCount };
enum MapFormat { kMapTiled, kMapCSV };

struct ExportOptions {
    ExportFormat format = kExportPNG;
    int frame = 0, scale = 1;
    SheetOptions sheet;
    int tileColumns = 16;
    MapFormat maps = kMapTiled;
    bool allFrames = false;
};

/// The formats this document can export: Tileset + Map only with tiles.
bool CanExport(const Document &doc, ExportFormat f);
/// Formats that write several files.
inline bool WritesSeveral(ExportFormat f) { return f == kExportSequence || f == kExportSheet || f == kExportTiles; }
/// The picture's size, as the dialog shows it; 0 × 0 when it can't be worked out.
void ExportSize(const Document &doc, const ExportOptions &o, int &width, int &height);

enum FileKind { kFilePNG, kFileGIF, kFileTIFF, kFileJSON, kFileCSV };
struct ExportFile {
    Bytes name;  // UTF-8
    Bytes data;
    FileKind kind;
};
/// What exporting writes, named from `name` (UTF-8) as the modern app names them. Empty when
/// the picture would be too big.
std::vector<ExportFile> Export(const Document &doc, const ExportOptions &o, const Bytes &name);

}  // namespace immij
