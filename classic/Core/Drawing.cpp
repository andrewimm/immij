#include "Drawing.h"
#include "Hot.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

namespace immij {

static int Min(int a, int b) { return a < b ? a : b; }
static int Max(int a, int b) { return a > b ? a : b; }

PixelRect PixelRect::Spanning(PixelPoint a, PixelPoint b) {
    return PixelRect(Min(a.x, b.x), Min(a.y, b.y), abs(a.x - b.x) + 1, abs(a.y - b.y) + 1);
}

PixelRect PixelRect::intersection(const PixelRect &o) const {
    int left = Max(x, o.x), top = Max(y, o.y);
    return PixelRect(left, top, Max(0, Min(maxX(), o.maxX()) - left), Max(0, Min(maxY(), o.maxY()) - top));
}

PixelRect PixelRect::united(const PixelRect &o) const {
    if (isEmpty()) return o;
    if (o.isEmpty()) return *this;
    int left = Min(x, o.x), top = Min(y, o.y);
    return PixelRect(left, top, Max(maxX(), o.maxX()) - left, Max(maxY(), o.maxY()) - top);
}

IMMIJ_HOT void AppendLine(PixelPoint a, PixelPoint b, Path &out) {
    int dx = abs(b.x - a.x), dy = -abs(b.y - a.y);
    int sx = a.x < b.x ? 1 : -1, sy = a.y < b.y ? 1 : -1;
    int err = dx + dy;
    PixelPoint p = a;
    for (;;) {
        out.push_back(p);
        if (p == b) break;
        int e2 = 2 * err;
        if (e2 >= dy) err += dy, p.x += sx;
        if (e2 <= dx) err += dx, p.y += sy;
    }
}

IMMIJ_HOT Path Line(PixelPoint a, PixelPoint b) {
    Path out;
    AppendLine(a, b, out);
    return out;
}

IMMIJ_HOT Path PixelPerfect(const Path &path) {
    Path out;
    for (const PixelPoint &p : path) {
        if (!out.empty() && p == out.back()) continue;
        if (out.size() >= 2) {
            PixelPoint a = out[out.size() - 2], corner = out.back();
            bool isL = (a.x == corner.x || a.y == corner.y) && (p.x == corner.x || p.y == corner.y) && a.x != p.x && a.y != p.y &&
                       abs(a.x - p.x) == 1 && abs(a.y - p.y) == 1;
            if (isL) out.pop_back();
        }
        out.push_back(p);
    }
    return out;
}

PixelRect BrushRect(PixelPoint p, int size) { return PixelRect(p.x - (size - 1) / 2, p.y - (size - 1) / 2, size, size); }

static PixelRect Area(const Bitmap &b, const PixelRect *clip) { return clip ? clip->intersection(b.bounds()) : b.bounds(); }

IMMIJ_HOT void FillRect(Bitmap &b, const PixelRect &r, uint8_t index) {
    PixelRect v = r.intersection(b.bounds());
    for (int y = v.y; y < v.maxY(); y++) memset(&b.at(v.x, y), index, v.width);
}

IMMIJ_HOT void Stamp(Bitmap &b, const PixelPoint *points, size_t count, int brush, uint8_t index, const PixelRect *clip) {
    PixelRect area = Area(b, clip);
    if (area.isEmpty()) return;
    for (size_t i = 0; i < count; i++) {
        if (brush == 1) {
            if (area.contains(points[i])) b.at(points[i].x, points[i].y) = index;
        } else {
            FillRect(b, BrushRect(points[i], brush).intersection(area), index);
        }
    }
}

IMMIJ_HOT static void FillSpan(Bitmap &b, int left, int right, int y, uint8_t index, const PixelRect &area) {
    int l = Max(left, area.x), r = Min(right, area.maxX() - 1);
    if (l <= r) memset(&b.at(l, y), index, r - l + 1);
}

IMMIJ_HOT void DrawRectangle(Bitmap &b, const PixelRect &r, bool filled, uint8_t index, const PixelRect *clip) {
    PixelRect area = Area(b, clip), visible = r.intersection(area);
    if (visible.isEmpty()) return;
    for (int y = visible.y; y < visible.maxY(); y++) {
        if (filled || y == r.y || y == r.maxY() - 1) {
            FillSpan(b, r.x, r.maxX() - 1, y, index, area);
        } else {
            FillSpan(b, r.x, r.x, y, index, area);
            FillSpan(b, r.maxX() - 1, r.maxX() - 1, y, index, area);
        }
    }
}

namespace {
/// Columns an ellipse covers on one row, relative to its rectangle.
struct EllipseRows {
    int width, height;

    bool Inside(int i, double dy) const {
        double dx = (double)(2 * i + 1 - width) / (double)width;
        return dx * dx + dy * dy <= 1;
    }
    bool Span(int j, int &left, int &right) const {
        if (j < 0 || j >= height) return false;
        double dy = (double)(2 * j + 1 - height) / (double)height;
        double half = sqrt(1 - dy * dy > 0 ? 1 - dy * dy : 0);
        left = Min(Max((int)(((double)width * (1 - half) - 1) / 2), 0), width - 1);
        // The square root may land a pixel off; settle on the exact test.
        while (left > 0 && Inside(left - 1, dy)) left--;
        while (left < (width + 1) / 2 && !Inside(left, dy)) left++;
        if (left > width - 1 - left || !Inside(left, dy)) return false;
        right = width - 1 - left;
        return true;
    }
};
}  // namespace

IMMIJ_HOT void DrawEllipse(Bitmap &b, const PixelRect &r, bool filled, uint8_t index, const PixelRect *clip) {
    PixelRect area = Area(b, clip), visible = r.intersection(area);
    if (visible.isEmpty()) return;
    EllipseRows rows = {r.width, r.height};
    for (int y = visible.y; y < visible.maxY(); y++) {
        int j = y - r.y, left, right, aboveLeft, aboveRight, belowLeft, belowRight;
        if (!rows.Span(j, left, right)) continue;
        if (filled || !rows.Span(j - 1, aboveLeft, aboveRight) || !rows.Span(j + 1, belowLeft, belowRight)) {
            FillSpan(b, r.x + left, r.x + right, y, index, area);
            continue;
        }
        int innerLeft = Max(Max(left + 1, aboveLeft), belowLeft), innerRight = Min(Min(right - 1, aboveRight), belowRight);
        if (innerLeft > innerRight) {
            FillSpan(b, r.x + left, r.x + right, y, index, area);
        } else {
            FillSpan(b, r.x + left, r.x + innerLeft - 1, y, index, area);
            FillSpan(b, r.x + innerRight + 1, r.x + right, y, index, area);
        }
    }
}

IMMIJ_HOT void FloodFill(Bitmap &b, PixelPoint start, uint8_t index, bool contiguous, const PixelRect *clip) {
    PixelRect area = Area(b, clip);
    if (!area.contains(start)) return;
    uint8_t target = b.at(start.x, start.y);
    if (target == index) return;

    if (!contiguous) {
        for (int y = area.y; y < area.maxY(); y++)
            for (int x = area.x; x < area.maxX(); x++)
                if (b.at(x, y) == target) b.at(x, y) = index;
        return;
    }
    Path stack(1, start);
    while (!stack.empty()) {
        PixelPoint p = stack.back();
        stack.pop_back();
        if (b.at(p.x, p.y) != target) continue;
        int left = p.x, right = p.x;
        while (left > area.x && b.at(left - 1, p.y) == target) left--;
        while (right < area.maxX() - 1 && b.at(right + 1, p.y) == target) right++;
        memset(&b.at(left, p.y), index, right - left + 1);
        for (int y : {p.y - 1, p.y + 1}) {
            if (y < area.y || y >= area.maxY()) continue;
            for (int x = left; x <= right;) {
                if (b.at(x, y) == target) {
                    stack.push_back({x, y});
                    while (x <= right && b.at(x, y) == target) x++;
                } else {
                    x++;
                }
            }
        }
    }
}

}  // namespace immij
