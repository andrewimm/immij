// Palettes as other tools save them: the C++ counterpart of PaletteText in the Swift core's
// Palette.swift. classic/Tests/fixtures/palettetext.txt holds Swift's reading of thousands of
// files, good and bad, and the tests require this code to read each the same way.
#pragma once
#include "Document.h"

namespace immij {

struct Palette {
    Bytes name;  // UTF-8
    std::vector<Color> colors;  // 1 to 256
};

enum PaletteResult { kPaletteOK, kPaletteUnrecognised, kPaletteTooMany };

/// Reads Immij palette JSON, GIMP .gpl, JASC .pal, or a list of hex colors, one a line. Colors
/// keep their order, so the first becomes index 0. A file without a name of its own is called
/// `fallbackName`. kPaletteTooMany sets `count` to how many colors the file has.
PaletteResult ReadPalette(const uint8_t *data, size_t length, const Bytes &fallbackName, Palette &out,
                          int *count = nullptr);

/// GIMP's format, which most pixel art tools read, and a plain hex list, as the modern app
/// writes them but with `newline` ending each line.
Bytes PaletteGPL(const Palette &p, const char *newline = "\n");
Bytes PaletteHexList(const Palette &p, const char *newline = "\n");

/// The library's files: Immij palette JSON, as the modern app's PaletteLibrary writes it, and
/// reading only that format.
Bytes PaletteJSON(const Palette &p);
bool ReadPaletteJSON(const uint8_t *data, size_t length, Palette &out);

/// The palettes File > New offers, and a document's own.
Palette BuiltInPalette(int which);
Palette PaletteOf(const Document &doc);

/// A new sprite with any palette, as File > New makes it.
Document NewDocument(int width, int height, const Palette &p);

}  // namespace immij
