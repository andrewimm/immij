// How the canvas looks beyond the sprite itself: onion skins and grids, as the modern app's
// shader draws them, in integer arithmetic. No Toolbox calls, so it's tested on the host.
#pragma once
#include "Document.h"
#include <vector>

namespace immij {

/// Which grids are drawn: the modern app's bits, remembered between launches by both. Classic
/// has no tile pane yet, so it keeps those bits for the modern app's sake without using them.
enum : uint32_t {
    kGridStageTiles = 1,    // tile edges on the stage, while a tile layer is chosen
    kGridStageGuides = 2,   // a grid of a chosen size, while a pixel layer is chosen
    kGridStagePixels = 4,
    kGridPaneTiles = 8,
    kGridPanePixels = 16,
    kGridsStandard = kGridStageTiles | kGridStagePixels | kGridPaneTiles | kGridPanePixels,
};

/// Guide grid sizes, as the modern app offers them.
constexpr int kGuideSizes[] = {8, 16, 24, 32, 48, 64};
constexpr int kGuideSizeCount = 6;
/// Onion skins reach up to this many frames each way.
constexpr int kOnionReach = 4;
/// The pixel grid shows from this zoom up; below it, it would cover the art.
constexpr int kPixelGridZoom = 6;

/// One neighboring frame, ghosted behind the art: earlier frames red, later ones blue, fainter
/// the farther they are.
struct OnionSkin {
    int frame;
    Color tint;
    int alpha;  // out of 256
};

/// The frames to ghost behind `frame`, farthest first so nearer ones draw over them.
std::vector<OnionSkin> OnionSkins(int frame, int frames, int before, int after);

/// `a` moved `t`/256 of the way to `b`.
inline Color Mix(Color a, Color b, int t) {
    return {(uint8_t)(a.r + ((b.r - a.r) * t + (b.r >= a.r ? 128 : -128)) / 256),
            (uint8_t)(a.g + ((b.g - a.g) * t + (b.g >= a.g ? 128 : -128)) / 256),
            (uint8_t)(a.b + ((b.b - a.b) * t + (b.b >= a.b ? 128 : -128)) / 256)};
}

/// A ghost's color over what's under it: its own color, mostly tint, at the skin's alpha.
inline Color Ghost(Color under, Color ink, const OnionSkin &s) { return Mix(under, Mix(ink, s.tint, 154), s.alpha); }

/// Grid lines over a color: a faint gray for pixel edges, a strong blue for tile or guide edges.
inline Color PixelLine(Color c) { return Mix(c, {128, 128, 128}, 72); }
inline Color TileLine(Color c) { return Mix(c, {38, 140, 255}, 192); }

}  // namespace immij
