// Rasterisation and painting: the C++ counterpart of the Swift core's Drawing.swift, pixel for
// pixel. classic/Tests/fixtures/drawing.txt holds Swift's results for the tests to match.
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <vector>

namespace immij {

struct PixelPoint {
    int x, y;
    bool operator==(const PixelPoint &o) const { return x == o.x && y == o.y; }
    bool operator!=(const PixelPoint &o) const { return !(*this == o); }
};

struct PixelRect {
    int x = 0, y = 0, width = 0, height = 0;

    PixelRect() {}
    PixelRect(int x, int y, int w, int h) : x(x), y(y), width(w), height(h) {}
    /// The inclusive rectangle spanned by two pixels, in any order.
    static PixelRect Spanning(PixelPoint a, PixelPoint b);

    int maxX() const { return x + width; }
    int maxY() const { return y + height; }
    bool isEmpty() const { return width <= 0 || height <= 0; }
    bool contains(PixelPoint p) const { return p.x >= x && p.x < maxX() && p.y >= y && p.y < maxY(); }
    PixelRect intersection(const PixelRect &o) const;
    /// The smallest rectangle holding both; an empty one counts for nothing.
    PixelRect united(const PixelRect &o) const;
    bool operator==(const PixelRect &o) const { return x == o.x && y == o.y && width == o.width && height == o.height; }
};

/// A view of palette indices someone else owns: a cel, or a tile.
struct Bitmap {
    int width, height;
    uint8_t *pixels;

    PixelRect bounds() const { return PixelRect(0, 0, width, height); }
    uint8_t &at(int x, int y) { return pixels[y * width + x]; }
    uint8_t at(int x, int y) const { return pixels[y * width + x]; }
};

typedef std::vector<PixelPoint> Path;

/// Bresenham, inclusive of both ends, appended to `out`.
void AppendLine(PixelPoint a, PixelPoint b, Path &out);
Path Line(PixelPoint a, PixelPoint b);

/// Drops the corner of each L-shaped step, giving clean one-pixel diagonals.
Path PixelPerfect(const Path &path);

/// The area covered by a square brush centred (rounding up-left) on `p`.
PixelRect BrushRect(PixelPoint p, int size);

/// The clip, if any, limits every operation, as a selection does.
void Stamp(Bitmap &b, const PixelPoint *points, size_t count, int brush, uint8_t index, const PixelRect *clip);
void FillRect(Bitmap &b, const PixelRect &r, uint8_t index);
void DrawRectangle(Bitmap &b, const PixelRect &r, bool filled, uint8_t index, const PixelRect *clip);
/// The ellipse inscribed in `r`, symmetric for odd and even sizes.
void DrawEllipse(Bitmap &b, const PixelRect &r, bool filled, uint8_t index, const PixelRect *clip);
/// Scanline flood fill. Non-contiguous mode replaces every matching pixel.
void FloodFill(Bitmap &b, PixelPoint start, uint8_t index, bool contiguous, const PixelRect *clip);

}  // namespace immij
