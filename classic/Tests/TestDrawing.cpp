// The drawing rules must give exactly Swift's pixels: fixtures/drawing.txt holds Swift's results.
#include <stdlib.h>
#include <string.h>
#include <sstream>
#include "../Core/Drawing.h"
#include "Check.h"

using namespace immij;

namespace {

/// The generator DrawingFixtures uses in Swift.
struct RNG {
    uint64_t state;
    int Next(int n) {
        state = state * 6364136223846793005ull + 1442695040888963407ull;
        return (int)((state >> 33) % (uint64_t)n);
    }
};

Bytes Pixels(int w, int h, uint64_t seed) {
    RNG r = {seed};
    Bytes b(w * h);
    for (uint8_t &v : b) v = (uint8_t)r.Next(3);
    return b;
}

std::string Hash(const Path &points) {
    Bytes b;
    for (const PixelPoint &p : points) {
        uint16_t x = (uint16_t)p.x, y = (uint16_t)p.y;
        b.push_back(x >> 8), b.push_back((uint8_t)x), b.push_back(y >> 8), b.push_back((uint8_t)y);
    }
    return Fnv(b);
}

PixelPoint Point(const std::string &s) {
    PixelPoint p;
    sscanf(s.c_str(), "%d,%d", &p.x, &p.y);
    return p;
}

/// "-" for none, or x,y,w,h.
bool Clip(const std::string &s, PixelRect &r) {
    if (s == "-") return false;
    sscanf(s.c_str(), "%d,%d,%d,%d", &r.x, &r.y, &r.width, &r.height);
    return true;
}

}  // namespace

static void TestAgainstSwift() {
    std::string text((const char *)Load("drawing.txt").data(), Load("drawing.txt").size());
    std::istringstream lines(text);
    std::string line;
    int counts[6] = {0};
    while (std::getline(lines, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::string want = line.substr(line.rfind("= ") + 2), body = line.substr(0, line.rfind(" ="));
        std::istringstream in(body);
        std::string op;
        in >> op;
        std::string got;
        if (op == "line") {
            PixelPoint a, b;
            in >> a.x >> a.y >> b.x >> b.y;
            got = Hash(Line(a, b));
            counts[0]++;
        } else if (op == "perfect") {
            Path path;
            std::string p;
            while (in >> p) path.push_back(Point(p));
            got = Hash(PixelPerfect(path));
            counts[1]++;
        } else {
            int w, h, a, b;
            uint64_t seed;
            in >> w >> h >> seed;
            Bytes pixels = Pixels(w, h, seed);
            Bitmap bitmap = {w, h, pixels.data()};
            std::string clipText, s;
            PixelRect clip;
            if (op == "stamp") {
                in >> a >> b >> clipText;
                Path points;
                while (in >> s) points.push_back(Point(s));
                Stamp(bitmap, points.data(), points.size(), a, (uint8_t)b, Clip(clipText, clip) ? &clip : nullptr);
                counts[2]++;
            } else if (op == "rect" || op == "ellipse") {
                PixelRect r;
                in >> s >> a >> b >> clipText;
                sscanf(s.c_str(), "%d,%d,%d,%d", &r.x, &r.y, &r.width, &r.height);
                const PixelRect *c = Clip(clipText, clip) ? &clip : nullptr;
                if (op == "rect") DrawRectangle(bitmap, r, a, (uint8_t)b, c), counts[3]++;
                else DrawEllipse(bitmap, r, a, (uint8_t)b, c), counts[4]++;
            } else if (op == "fill") {
                in >> s >> a >> b >> clipText;
                FloodFill(bitmap, Point(s), (uint8_t)a, b, Clip(clipText, clip) ? &clip : nullptr);
                counts[5]++;
            }
            got = Fnv(pixels);
        }
        CHECK(got == want, "%s", line.substr(0, 120).c_str());
    }
    for (int n : counts) CHECK(n >= 150, "only %d cases of one kind", n);
}

static void TestRects() {
    PixelRect a(0, 0, 4, 4), b(2, 2, 4, 4), none;
    CHECK(a.united(b) == PixelRect(0, 0, 6, 6), "union");
    CHECK(a.united(none) == a && none.united(b) == b, "union with nothing");
    CHECK(a.intersection(b) == PixelRect(2, 2, 2, 2), "intersection");
    CHECK(PixelRect::Spanning({5, 1}, {2, 3}) == PixelRect(2, 1, 4, 3), "spanning");
}

void RunDrawingTests() {
    TestAgainstSwift();
    TestRects();
}
