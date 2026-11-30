#include "Editor.h"
#include <string.h>

namespace immij {

Editor::Editor(Document d) : doc(static_cast<Document &&>(d)) {
    // Like the modern app: the top layer, and the first color that isn't index 0.
    layer = (int)doc.layers.size() - 1;
    foreground = doc.colors.size() > 1 ? 1 : 0;
}

Bitmap Editor::Cel(int l, int f) {
    Bytes &pixels = doc.layers[l].cels[f].pixels;
    if (pixels.empty()) pixels.assign((size_t)doc.width * doc.height, 0);
    return {doc.width, doc.height, pixels.data()};
}

/// Blank cels aren't kept, in memory or in files.
void Editor::Normalize(int l, int f) {
    Bytes &pixels = doc.layers[l].cels[f].pixels;
    for (uint8_t v : pixels)
        if (v) return;
    pixels = Bytes();
}

void Editor::SwapColors() {
    // Index 0 erases, so it never becomes the drawing color.
    if (background == 0) return;
    int t = foreground;
    foreground = background;
    background = t;
}

bool Editor::CanDraw() {
    const Layer &l = doc.layers[layer];
    refusal = l.isTiles() ? "Tile layers can't be drawn on here yet."
              : l.flags & kLayerLocked ? "The layer is locked."
              : !l.isVisible() ? "The layer is hidden."
              : nullptr;
    return !refusal;
}

PixelRect Editor::Pick(PixelPoint p, bool secondaryPick) {
    if (!PixelRect(0, 0, doc.width, doc.height).contains(p)) return PixelRect();
    Bytes flat((size_t)doc.width * doc.height);
    doc.Flatten(frame, flat.data());
    int v = flat[(size_t)p.y * doc.width + p.x];
    if (secondaryPick) background = v;
    else if (v != 0) foreground = v;
    return PixelRect();
}

PixelRect Editor::Down(PixelPoint p, bool isSecondary, bool shift, bool option) {
    if (stroking) Up();
    refusal = nullptr;
    strokeTool = tool;
    // Option picks a color with any tool that draws one.
    if (option && tool != kEyedropper) strokeTool = kEyedropper;
    secondary = isSecondary;
    if (strokeTool == kEyedropper) {
        stroking = true;
        last = p;
        return Pick(p, secondary);
    }
    if (!CanDraw()) return PixelRect();

    Bitmap cel = Cel(layer, frame);
    base = doc.layers[layer].cels[frame].pixels;
    index = strokeTool == kEraser ? 0 : (uint8_t)(secondary ? background : foreground);
    dirty = PixelRect();
    if (strokeTool == kFill) {
        FloodFill(cel, p, index, contiguous, nullptr);
        dirty = cel.bounds();
        stroking = true;
        return Up();
    }
    stroking = true;
    perfect.clear();
    Path path;
    // Shift continues from where the last pencil or eraser stroke ended, in a straight line.
    if (shift && hasLastPencil && lastLayer == layer && lastFrame == frame) AppendLine(lastPencil, p, path);
    else path.push_back(p);
    last = p;
    return Paint(path.data(), path.size());
}

PixelRect Editor::Drag(PixelPoint p) {
    if (!stroking || p == last) return PixelRect();
    if (strokeTool == kEyedropper) {
        last = p;
        return Pick(p, secondary);
    }
    Path segment;
    AppendLine(last, p, segment);
    last = p;
    return Paint(segment.data() + 1, segment.size() - 1);
}

PixelRect Editor::Paint(const PixelPoint *points, size_t count) {
    Bitmap cel = Cel(layer, frame);
    PixelRect changed;
    if (brush == 1 && pixelPerfect && strokeTool == kPencil) {
        // The modern app redraws the whole pixel-perfect path on every move; following it a
        // point at a time gives the same pixels for a fraction of the work.
        for (size_t i = 0; i < count; i++) {
            PixelPoint p = points[i];
            if (!perfect.empty() && p == perfect.back()) continue;
            if (perfect.size() >= 2) {
                PixelPoint a = perfect[perfect.size() - 2], corner = perfect.back();
                bool isL = (a.x == corner.x || a.y == corner.y) && (p.x == corner.x || p.y == corner.y) && a.x != p.x &&
                           a.y != p.y && (a.x - p.x == 1 || p.x - a.x == 1) && (a.y - p.y == 1 || p.y - a.y == 1);
                if (isL) {
                    perfect.pop_back();
                    // Put the corner back as it was, unless the path still crosses it.
                    bool kept = false;
                    for (const PixelPoint &q : perfect) kept = kept || q == corner;
                    if (!kept && cel.bounds().contains(corner)) {
                        cel.at(corner.x, corner.y) = base[(size_t)corner.y * doc.width + corner.x];
                        changed = changed.united(PixelRect(corner.x, corner.y, 1, 1));
                    }
                }
            }
            perfect.push_back(p);
            Stamp(cel, &p, 1, 1, index, nullptr);
            changed = changed.united(PixelRect(p.x, p.y, 1, 1));
        }
    } else {
        Stamp(cel, points, count, brush, index, nullptr);
        for (size_t i = 0; i < count; i++) changed = changed.united(BrushRect(points[i], brush));
    }
    changed = changed.intersection(cel.bounds());
    dirty = dirty.united(changed);
    return changed;
}

PixelRect Editor::Up() {
    if (!stroking) return PixelRect();
    stroking = false;
    if (strokeTool == kEyedropper) return PixelRect();
    if (strokeTool != kFill) {
        hasLastPencil = true;
        lastLayer = layer, lastFrame = frame;
        lastPencil = last;
    }
    Commit(strokeTool == kPencil ? "Pencil" : strokeTool == kEraser ? "Eraser" : "Fill");
    return dirty;
}

void Editor::Commit(const char *name) {
    Bytes &pixels = doc.layers[layer].cels[frame].pixels;
    // Shrink to what really changed; a stroke can cover pixels without changing them.
    int w = doc.width;
    PixelRect changed;
    for (int y = dirty.y; y < dirty.maxY(); y++) {
        int left = -1, right = -1;
        for (int x = dirty.x; x < dirty.maxX(); x++) {
            size_t i = (size_t)y * w + x;
            uint8_t before = base.empty() ? 0 : base[i];
            if (pixels[i] != before) {
                if (left < 0) left = x;
                right = x;
            }
        }
        if (left >= 0) changed = changed.united(PixelRect(left, y, right - left + 1, 1));
    }
    dirty = changed;
    if (changed.isEmpty()) {
        Normalize(layer, frame);
        base = Bytes();
        return;
    }
    Change c = {name, layer, frame, changed, Bytes(), Bytes()};
    for (int y = changed.y; y < changed.maxY(); y++) {
        for (int x = changed.x; x < changed.maxX(); x++) {
            size_t i = (size_t)y * w + x;
            c.before.push_back(base.empty() ? 0 : base[i]);
            c.after.push_back(pixels[i]);
        }
    }
    base = Bytes();
    Normalize(layer, frame);

    // A new step forgets whatever had been undone.
    history.resize(history.size() - undone);
    undone = 0;
    history.push_back(static_cast<Change &&>(c));
    size_t bytes = 0;
    for (const Change &h : history) bytes += h.before.size() * 2;
    size_t drop = 0;
    while (history.size() - drop > 1 && (bytes > historyLimit || history.size() - drop > 500)) bytes -= history[drop++].before.size() * 2;
    history.erase(history.begin(), history.begin() + drop);
    changeCount++;
}

PixelRect Editor::Apply(const Change &c, bool forward) {
    if (stroking) Up();
    layer = c.layer, frame = c.frame;
    Bitmap cel = Cel(c.layer, c.frame);
    const Bytes &pixels = forward ? c.after : c.before;
    for (int y = 0; y < c.rect.height; y++) memcpy(&cel.at(c.rect.x, c.rect.y + y), &pixels[(size_t)y * c.rect.width], c.rect.width);
    Normalize(c.layer, c.frame);
    changeCount++;
    return c.rect;
}

size_t Editor::HistoryBytes() const {
    size_t bytes = 0;
    for (const Change &h : history) bytes += h.before.size() + h.after.size();
    return bytes;
}

PixelRect Editor::Undo() {
    if (!CanUndo()) return PixelRect();
    undone++;
    return Apply(history[history.size() - undone], false);
}

PixelRect Editor::Redo() {
    if (!CanRedo()) return PixelRect();
    undone--;
    return Apply(history[history.size() - 1 - undone], true);
}

}  // namespace immij
