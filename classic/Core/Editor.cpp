#include "Editor.h"
#include "Hot.h"
#include <string.h>
#include <utility>
#include "MacRoman.h"

namespace immij {

/// The modern app's weighted distance, which follows how eyes see more than plain RGB.
static int Distance(const Color &a, const Color &b) {
    int rm = (a.r + b.r) / 2, dr = a.r - b.r, dg = a.g - b.g, db = a.b - b.b;
    return (((512 + rm) * dr * dr) >> 8) + 4 * dg * dg + (((767 - rm) * db * db) >> 8);
}

/// The nearest drawable color, the first of any equally near; 0 if there are none.
static int Nearest(const std::vector<Color> &colors, const Color &c) {
    int best = colors.size() > 1 ? 1 : 0;
    for (int i = 2; i < (int)colors.size(); i++)
        if (Distance(colors[i], c) < Distance(colors[best], c)) best = i;
    return best;
}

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

const PixelRect *Editor::ClipArea(PixelRect &scratch) const {
    if (!HasSelection()) return nullptr;
    scratch = selection.intersection(PixelRect(0, 0, doc.width, doc.height));
    return &scratch;
}

void Editor::DropInvisibleSelection() {
    if (selection.intersection(PixelRect(0, 0, doc.width, doc.height)).isEmpty()) selection = PixelRect();
}

/// The modern app's Shift: a square, and for lines also horizontal or vertical.
static PixelPoint Squared(PixelPoint a, PixelPoint b) {
    int dx = b.x - a.x < 0 ? a.x - b.x : b.x - a.x, dy = b.y - a.y < 0 ? a.y - b.y : b.y - a.y, d = dx > dy ? dx : dy;
    return {a.x + (b.x < a.x ? -d : d), a.y + (b.y < a.y ? -d : d)};
}

static PixelPoint Snapped(PixelPoint a, PixelPoint b) {
    int dx = b.x - a.x < 0 ? a.x - b.x : b.x - a.x, dy = b.y - a.y < 0 ? a.y - b.y : b.y - a.y;
    if (dx > 2 * dy) return {b.x, a.y};
    if (dy > 2 * dx) return {a.x, b.y};
    return Squared(a, b);
}

/// Redraws the shape from the cel as it was, so dragging rubber-bands it.
PixelRect Editor::DrawShape(PixelPoint p, bool constrained) {
    Bitmap cel = Cel(layer, frame);
    PixelRect bounds = cel.bounds(), scratch;
    const PixelRect *clip = ClipArea(scratch);
    if (!shape.isEmpty()) {
        for (int y = shape.y; y < shape.maxY(); y++)
            memcpy(&cel.at(shape.x, y), &base[(size_t)y * doc.width + shape.x], shape.width);
    }
    PixelRect now;
    if (strokeTool == kLine) {
        PixelPoint end = constrained ? Snapped(start, p) : p;
        Path line = Line(start, end);
        Stamp(cel, line.data(), line.size(), brush, index, clip);
        for (const PixelPoint &q : line) now = now.united(BrushRect(q, brush));
    } else {
        PixelRect r = PixelRect::Spanning(start, constrained ? Squared(start, p) : p);
        if (strokeTool == kRectangle) DrawRectangle(cel, r, filled, index, clip);
        else DrawEllipse(cel, r, filled, index, clip);
        now = r;
    }
    now = now.intersection(bounds);
    PixelRect changed = shape.united(now);
    shape = now;
    dirty = dirty.united(now);
    return changed;
}

PixelRect Editor::DragSelection(PixelPoint p, bool constrained) {
    PixelRect was = selection;
    PixelRect r = PixelRect::Spanning(start, constrained ? Squared(start, p) : p).intersection(PixelRect(0, 0, doc.width, doc.height));
    selection = r.isEmpty() ? PixelRect() : r;
    return was.united(selection);
}

/// The selection's pixels, or the whole layer's, as the modern app lifts them: reused from the
/// last move if nothing has changed since, so pixels moved off the edge come back.
bool Editor::Lift(Lifted &out) {
    Bitmap cel = Cel(layer, frame);
    PixelRect bounds = cel.bounds();
    if (lifted.valid && lifted.layer == layer && lifted.frame == frame && (!HasSelection() || lifted.rect == selection)) {
        Bytes composed = lifted.ground;
        Bitmap b = {doc.width, doc.height, composed.data()};
        PixelRect r = lifted.rect.intersection(bounds);
        for (int y = r.y; y < r.maxY(); y++)
            for (int x = r.x; x < r.maxX(); x++) {
                uint8_t v = lifted.content[(size_t)(y - lifted.rect.y) * lifted.rect.width + (x - lifted.rect.x)];
                if (v) b.at(x, y) = v;
            }
        if (composed == doc.layers[layer].cels[frame].pixels) {
            out = lifted;
            return true;
        }
    }
    PixelRect rect = HasSelection() ? selection.intersection(bounds) : bounds;
    if (rect.isEmpty()) return false;
    out = Lifted();
    out.valid = true, out.layer = layer, out.frame = frame, out.rect = rect;
    out.ground = doc.layers[layer].cels[frame].pixels;
    for (int y = rect.y; y < rect.maxY(); y++) {
        out.content.insert(out.content.end(), &cel.at(rect.x, y), &cel.at(rect.x, y) + rect.width);
        memset(&out.ground[(size_t)y * doc.width + rect.x], 0, rect.width);
    }
    return true;
}

/// Puts lifted pixels down on the cel: the ground, with the content over it where it has color.
/// Returns what changed since they were at `was`.
PixelRect Editor::Place(const Lifted &l, const PixelRect &was) {
    Bitmap cel = Cel(layer, frame);
    memcpy(cel.pixels, l.ground.data(), l.ground.size());
    PixelRect r = l.rect.intersection(cel.bounds());
    for (int y = r.y; y < r.maxY(); y++)
        for (int x = r.x; x < r.maxX(); x++) {
            uint8_t v = l.content[(size_t)(y - l.rect.y) * l.rect.width + (x - l.rect.x)];
            if (v) cel.at(x, y) = v;
        }
    PixelRect changed = was.united(l.rect).intersection(cel.bounds());
    dirty = dirty.united(changed);
    return changed;
}

PixelRect Editor::Nudge(int dx, int dy) {
    if (stroking) Up();
    if (!CanDraw()) return PixelRect();
    Lifted l;
    if (!Lift(l)) return PixelRect();
    base = doc.layers[layer].cels[frame].pixels;
    if (base.empty()) base.assign((size_t)doc.width * doc.height, 0);
    dirty = PixelRect();
    PixelRect was = l.rect;
    l.rect.x += dx, l.rect.y += dy;
    if (HasSelection()) selection = l.rect;
    DropInvisibleSelection();
    PixelRect changed = Place(l, was);
    Commit("Move");
    lifted = l;
    return changed;
}

PixelRect Editor::ClearSelection() {
    if (stroking) Up();
    if (!CanDraw()) return PixelRect();
    Bitmap cel = Cel(layer, frame);
    base = doc.layers[layer].cels[frame].pixels;
    PixelRect r = HasSelection() ? selection.intersection(cel.bounds()) : cel.bounds();
    FillRect(cel, r, 0);
    dirty = r;
    Commit("Clear");
    return r;
}

/// The selection within the canvas, or all of it.
static PixelRect Area(const Editor &e) {
    PixelRect bounds(0, 0, e.doc.width, e.doc.height);
    return e.HasSelection() ? e.selection.intersection(bounds) : bounds;
}

bool Editor::Copy(Clip &out) {
    if (stroking) Up();
    refusal = nullptr;
    if (doc.layers[layer].isTiles()) {
        refusal = "Tile layers can't be copied here yet.";
        return false;
    }
    PixelRect r = Area(*this);
    if (r.isEmpty()) return false;
    out = Clip();
    out.x = r.x, out.y = r.y, out.width = r.width, out.height = r.height;
    out.colors = doc.colors;
    const Bytes &pixels = doc.layers[layer].cels[frame].pixels;
    if (pixels.empty()) {
        out.pixels.assign((size_t)r.width * r.height, 0);
    } else {
        for (int y = r.y; y < r.maxY(); y++) {
            const uint8_t *row = &pixels[(size_t)y * doc.width + r.x];
            out.pixels.insert(out.pixels.end(), row, row + r.width);
        }
    }
    return true;
}

PixelRect Editor::Cut(Clip &out) {
    if (!Copy(out)) return PixelRect();
    return ClearSelection();
}

static bool SameColors(const std::vector<Color> &a, const std::vector<Color> &b) {
    if (a.size() != b.size()) return false;
    for (size_t i = 0; i < a.size(); i++)
        if (a[i].r != b[i].r || a[i].g != b[i].g || a[i].b != b[i].b) return false;
    return true;
}

PixelRect Editor::Paste(const Clip &c) {
    if (stroking) Up();
    if (!CanDraw()) return PixelRect();
    if (c.width <= 0 || c.height <= 0 || c.pixels.size() != (size_t)c.width * c.height) return PixelRect();
    Lifted l;
    l.valid = true, l.layer = layer, l.frame = frame;
    l.content = c.pixels;
    if (!SameColors(c.colors, doc.colors)) {
        uint8_t table[256];
        for (int i = 0; i < 256; i++)
            table[i] = (uint8_t)(i == 0 || i >= (int)c.colors.size() ? 0 : Nearest(doc.colors, c.colors[i]));
        for (uint8_t &v : l.content) v = table[v];
    }
    // A clip from a bigger canvas could land entirely out of view.
    PixelRect bounds(0, 0, doc.width, doc.height);
    l.rect = PixelRect(c.x, c.y, c.width, c.height);
    if (l.rect.intersection(bounds).isEmpty()) l.rect.x = l.rect.y = 0;
    Cel(layer, frame);
    base = doc.layers[layer].cels[frame].pixels;
    l.ground = base;
    dirty = PixelRect();
    PixelRect changed = Place(l, PixelRect());
    Commit("Paste");
    lifted = l;
    selection = l.rect;
    DropInvisibleSelection();
    tool = kMove;
    return changed;
}

PixelRect Editor::Flip(bool horizontally) {
    if (stroking) Up();
    if (!CanDraw()) return PixelRect();
    Bitmap cel = Cel(layer, frame);
    base = doc.layers[layer].cels[frame].pixels;
    PixelRect r = Area(*this);
    if (r.isEmpty()) return PixelRect();
    if (horizontally) {
        for (int y = r.y; y < r.maxY(); y++)
            for (int a = r.x, b = r.maxX() - 1; a < b; a++, b--) std::swap(cel.at(a, y), cel.at(b, y));
    } else {
        for (int a = r.y, b = r.maxY() - 1; a < b; a++, b--)
            for (int x = r.x; x < r.maxX(); x++) std::swap(cel.at(x, a), cel.at(x, b));
    }
    dirty = r;
    Commit(horizontally ? "Flip Horizontal" : "Flip Vertical");
    return r;
}

static void Put16(Bytes &out, int v) {
    out.push_back((uint8_t)(v >> 8));
    out.push_back((uint8_t)v);
}

Bytes ClipData(const Clip &c) {
    Bytes out;
    Put16(out, c.x), Put16(out, c.y), Put16(out, c.width), Put16(out, c.height), Put16(out, (int)c.colors.size());
    for (const Color &k : c.colors) out.push_back(k.r), out.push_back(k.g), out.push_back(k.b);
    out.insert(out.end(), c.pixels.begin(), c.pixels.end());
    return out;
}

bool ReadClip(const uint8_t *data, size_t length, Clip &out) {
    if (length < 10) return false;
    auto get = [&](int i) { return data[i] << 8 | data[i + 1]; };
    int width = get(4), height = get(6), count = get(8);
    if (width < 1 || width > 4096 || height < 1 || height > 4096 || count < 1 || count > 256) return false;
    if (length != 10 + (size_t)count * 3 + (size_t)width * height) return false;
    out = Clip();
    out.x = (int16_t)get(0), out.y = (int16_t)get(2), out.width = width, out.height = height;
    for (int i = 0; i < count; i++) out.colors.push_back({data[10 + i * 3], data[11 + i * 3], data[12 + i * 3]});
    out.pixels.assign(data + 10 + count * 3, data + length);
    return true;
}

ImageResult ClipFromRGB(const uint8_t *pixels, int width, int height, long rowBytes, Clip &out) {
    if (width < 1 || width > 4096 || height < 1 || height > 4096) return kImageTooLarge;
    out = Clip();
    out.width = width, out.height = height;
    out.colors.push_back({0, 0, 0});
    out.pixels.reserve((size_t)width * height);
    uint32_t keys[256];
    int last = -1;
    for (int y = 0; y < height; y++) {
        const uint8_t *p = pixels + y * rowBytes;
        for (int x = 0; x < width; x++, p += 4) {
            uint32_t key = (uint32_t)p[1] << 16 | p[2] << 8 | p[3];
            int found = last >= 0 && keys[last] == key ? last : -1;
            for (int i = 1; found < 0 && i < (int)out.colors.size(); i++)
                if (keys[i] == key) found = i;
            if (found < 0) {
                if (out.colors.size() == 256) return kImageTooManyColors;
                found = (int)out.colors.size();
                keys[found] = key;
                out.colors.push_back({p[1], p[2], p[3]});
            }
            last = found;
            out.pixels.push_back((uint8_t)found);
        }
    }
    return kImageOK;
}

PixelRect Editor::Down(PixelPoint p, bool isSecondary, bool shift, bool option) {
    if (stroking) Up();
    refusal = nullptr;
    strokeTool = tool;
    // Option picks a color with any tool that draws one, or erases.
    if (option && strokeTool != kEyedropper && strokeTool != kSelect && strokeTool != kMove) strokeTool = kEyedropper;
    secondary = isSecondary;
    start = last = p;
    if (strokeTool == kEyedropper) {
        stroking = true;
        return Pick(p, secondary);
    }
    if (strokeTool == kSelect) {
        // The selection belongs to the stage: it's made whatever the layer.
        stroking = true;
        hadSelection = HasSelection();
        return PixelRect();
    }
    if (!CanDraw()) return PixelRect();
    if (strokeTool == kMove) {
        if (!Lift(moving)) return PixelRect();
        base = doc.layers[layer].cels[frame].pixels;
        if (base.empty()) base.assign((size_t)doc.width * doc.height, 0);
        hadSelection = HasSelection();
        dirty = PixelRect();
        stroking = true;
        return PixelRect();
    }

    Bitmap cel = Cel(layer, frame);
    base = doc.layers[layer].cels[frame].pixels;
    index = strokeTool == kEraser ? 0 : (uint8_t)(secondary ? background : foreground);
    dirty = PixelRect();
    PixelRect scratch;
    if (strokeTool == kLine || strokeTool == kRectangle || strokeTool == kEllipse) {
        stroking = true;
        shape = PixelRect();
        return DrawShape(p, shift);
    }
    if (strokeTool == kFill) {
        FloodFill(cel, p, index, contiguous, ClipArea(scratch));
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

PixelRect Editor::Drag(PixelPoint p, bool shift) {
    if (!stroking) return PixelRect();
    // Shapes and selections follow Shift even when the pointer holds still.
    if (strokeTool == kLine || strokeTool == kRectangle || strokeTool == kEllipse) {
        last = p;
        return DrawShape(p, shift);
    }
    if (strokeTool == kSelect) {
        last = p;
        return DragSelection(p, shift);
    }
    if (p == last) return PixelRect();
    if (strokeTool == kMove) {
        PixelRect was = moving.rect;
        moving.rect.x += p.x - last.x, moving.rect.y += p.y - last.y;
        last = p;
        if (hadSelection) selection = moving.rect;
        return Place(moving, was);
    }
    if (strokeTool == kEyedropper) {
        last = p;
        return Pick(p, secondary);
    }
    Path segment;
    AppendLine(last, p, segment);
    last = p;
    return Paint(segment.data() + 1, segment.size() - 1);
}

IMMIJ_HOT PixelRect Editor::Paint(const PixelPoint *points, size_t count) {
    Bitmap cel = Cel(layer, frame);
    PixelRect changed, scratch;
    const PixelRect *clip = ClipArea(scratch);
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
            Stamp(cel, &p, 1, 1, index, clip);
            changed = changed.united(PixelRect(p.x, p.y, 1, 1));
        }
    } else {
        Stamp(cel, points, count, brush, index, clip);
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
    if (strokeTool == kSelect) {
        // A click without a drag clears the selection.
        PixelRect was = selection;
        if (last == start) selection = PixelRect();
        return was;
    }
    if (strokeTool == kMove) {
        if (hadSelection) selection = moving.rect;
        DropInvisibleSelection();
        Commit("Move");
        lifted = moving;
        return dirty;
    }
    if (strokeTool == kLine || strokeTool == kRectangle || strokeTool == kEllipse) {
        Commit(strokeTool == kLine ? "Line" : strokeTool == kRectangle ? "Rectangle" : "Ellipse");
        return dirty;
    }
    if (strokeTool != kFill) {
        hasLastPencil = true;
        lastLayer = layer, lastFrame = frame;
        lastPencil = last;
    }
    Commit(strokeTool == kPencil ? "Pencil" : strokeTool == kEraser ? "Eraser" : "Fill");
    return dirty;
}

IMMIJ_HOT bool Editor::PixelOp(int l, int f, const Bytes &before, PixelRect within, Op &op) {
    const Bytes &pixels = doc.layers[l].cels[f].pixels;
    int w = doc.width;
    // Shrink to what really changed; a stroke can cover pixels without changing them.
    PixelRect changed;
    for (int y = within.y; y < within.maxY(); y++) {
        int left = -1, right = -1;
        for (int x = within.x; x < within.maxX(); x++) {
            size_t i = (size_t)y * w + x;
            uint8_t was = before.empty() ? 0 : before[i], now = pixels.empty() ? 0 : pixels[i];
            if (now != was) {
                if (left < 0) left = x;
                right = x;
            }
        }
        if (left >= 0) changed = changed.united(PixelRect(left, y, right - left + 1, 1));
    }
    if (changed.isEmpty()) return false;
    op = Op();
    op.kind = Op::kPixels, op.a = l, op.b = f, op.rect = changed;
    for (int y = changed.y; y < changed.maxY(); y++) {
        for (int x = changed.x; x < changed.maxX(); x++) {
            size_t i = (size_t)y * w + x;
            op.before.push_back(before.empty() ? 0 : before[i]);
            op.after.push_back(pixels.empty() ? 0 : pixels[i]);
        }
    }
    return true;
}

void Editor::Commit(const char *name) {
    Op op;
    bool changed = PixelOp(layer, frame, base, dirty, op);
    base = Bytes();
    Normalize(layer, frame);
    if (!changed) {
        dirty = PixelRect();
        return;
    }
    dirty = op.rect;
    Step step = {name, {}, {layer, layer}, {frame, frame}};
    step.ops.push_back(static_cast<Op &&>(op));
    Record(static_cast<Step &&>(step));
}

size_t Op::Size() const {
    size_t n = before.size() + after.size() + sizeof(Op) + (colors[0].size() + colors[1].size()) * 3;
    for (int i = 0; i < 2; i++)
        for (const immij::Bytes &t : tiles[i]) n += t.size();
    for (const Cel &c : layer.cels) n += c.pixels.size() + c.cells.size() * 2;
    for (const Cel &c : column) n += c.pixels.size() + c.cells.size() * 2;
    for (const Document &d : other)
        for (const Layer &l : d.layers)
            for (const Cel &c : l.cels) n += c.pixels.size() + c.cells.size() * 2;
    return n;
}

size_t Editor::HistoryBytes() const {
    size_t n = 0;
    for (const Step &s : history)
        for (const Op &op : s.ops) n += op.kind == Op::kPixels ? op.before.size() + op.after.size() : op.Size();
    return n;
}

void Editor::Record(Step step) {
    // A new step forgets whatever had been undone.
    history.resize(history.size() - undone);
    undone = 0;
    history.push_back(static_cast<Step &&>(step));
    size_t bytes = HistoryBytes(), drop = 0;
    while (history.size() - drop > 1 && (bytes > historyLimit || history.size() - drop > 500)) {
        for (const Op &op : history[drop].ops) bytes -= op.kind == Op::kPixels ? op.before.size() + op.after.size() : op.Size();
        drop++;
    }
    history.erase(history.begin(), history.begin() + drop);
    changeCount++;
}

void Editor::Do(const char *name, std::vector<Op> ops, int layerAfter, int frameAfter) {
    if (stroking) Up();
    Step step = {name, static_cast<std::vector<Op> &&>(ops), {layer, layerAfter}, {frame, frameAfter}};
    for (Op &op : step.ops) Apply(op, true);
    layer = layerAfter, frame = frameAfter;
    Record(static_cast<Step &&>(step));
}

/// Ops keep what they remove, so undoing and redoing moves layers and frames, not copies.
void Editor::Apply(Op &op, bool forward) {
    Op::Kind kind = op.kind;
    if (!forward) {
        // Each op's inverse.
        if (kind == Op::kInsertLayer) kind = Op::kRemoveLayer;
        else if (kind == Op::kRemoveLayer) kind = Op::kInsertLayer;
        else if (kind == Op::kInsertFrame) kind = Op::kRemoveFrame;
        else if (kind == Op::kRemoveFrame) kind = Op::kInsertFrame;
    }
    int from = forward ? op.a : op.b, to = forward ? op.b : op.a;
    switch (kind) {
    case Op::kPixels: {
        Bitmap cel = Cel(op.a, op.b);
        const Bytes &pixels = forward ? op.after : op.before;
        for (int y = 0; y < op.rect.height; y++)
            memcpy(&cel.at(op.rect.x, op.rect.y + y), &pixels[(size_t)y * op.rect.width], op.rect.width);
        Normalize(op.a, op.b);
        break;
    }
    case Op::kInsertLayer:
        doc.layers.insert(doc.layers.begin() + op.a, static_cast<Layer &&>(op.layer));
        op.layer = Layer();
        break;
    case Op::kRemoveLayer:
        op.layer = static_cast<Layer &&>(doc.layers[op.a]);
        doc.layers.erase(doc.layers.begin() + op.a);
        break;
    case Op::kMoveLayer: {
        Layer moving = static_cast<Layer &&>(doc.layers[from]);
        doc.layers.erase(doc.layers.begin() + from);
        doc.layers.insert(doc.layers.begin() + to, static_cast<Layer &&>(moving));
        break;
    }
    case Op::kLayerInfo: {
        Layer &l = doc.layers[op.a];
        const Layer &info = op.info[forward ? 1 : 0];
        l.flags = info.flags, l.name = info.name, l.unicodeName = info.unicodeName;
        break;
    }
    case Op::kInsertFrame:
        doc.frames.insert(doc.frames.begin() + op.a, op.frame[0]);
        for (size_t l = 0; l < doc.layers.size(); l++)
            doc.layers[l].cels.insert(doc.layers[l].cels.begin() + op.a, static_cast<struct Cel &&>(op.column[l]));
        op.column.clear();
        break;
    case Op::kRemoveFrame:
        op.frame[0] = doc.frames[op.a];
        doc.frames.erase(doc.frames.begin() + op.a);
        op.column.clear();
        for (Layer &l : doc.layers) {
            op.column.push_back(static_cast<struct Cel &&>(l.cels[op.a]));
            l.cels.erase(l.cels.begin() + op.a);
        }
        break;
    case Op::kMoveFrame: {
        Frame f = doc.frames[from];
        doc.frames.erase(doc.frames.begin() + from);
        doc.frames.insert(doc.frames.begin() + to, f);
        for (Layer &l : doc.layers) {
            struct Cel c = static_cast<struct Cel &&>(l.cels[from]);
            l.cels.erase(l.cels.begin() + from);
            l.cels.insert(l.cels.begin() + to, static_cast<struct Cel &&>(c));
        }
        break;
    }
    case Op::kDuration:
        doc.frames[op.a] = op.frame[forward ? 1 : 0];
        break;
    case Op::kColors:
        doc.colors = op.colors[forward ? 1 : 0];
        doc.isIndexZeroTransparent = op.transparent[forward ? 1 : 0];
        doc.paletteName = op.paletteName[forward ? 1 : 0];
        doc.paletteUnicodeName = op.paletteUnicodeName[forward ? 1 : 0];
        break;
    case Op::kTiles:
        doc.tileset.tiles = op.tiles[forward ? 1 : 0];
        break;
    case Op::kDocument:
        // Its own inverse: whichever document is out is swapped back in.
        std::swap(doc, op.other[0]);
        lifted.valid = false;
        DropInvisibleSelection();
        break;
    }
}

PixelRect Editor::Replay(Step &step, bool forward) {
    if (stroking) Up();
    if (forward) {
        for (Op &op : step.ops) Apply(op, true);
    } else {
        for (size_t i = step.ops.size(); i-- > 0;) Apply(step.ops[i], false);
    }
    layer = step.layer[forward ? 1 : 0], frame = step.frame[forward ? 1 : 0];
    changeCount++;
    // As the modern app's validate(): undo can take away the colors being drawn with.
    if (foreground >= (int)doc.colors.size()) foreground = (int)doc.colors.size() - 1;
    if (background >= (int)doc.colors.size()) background = 0;
    if (step.ops.size() == 1 && step.ops[0].kind == Op::kPixels) return step.ops[0].rect;
    return PixelRect(0, 0, doc.width, doc.height);
}

PixelRect Editor::Undo() {
    if (!CanUndo()) return PixelRect();
    undone++;
    return Replay(history[history.size() - undone], false);
}

PixelRect Editor::Redo() {
    if (!CanRedo()) return PixelRect();
    undone--;
    return Replay(history[history.size() - 1 - undone], true);
}

// Layers and frames, as the modern app's Sprite and Editor do them.

static Op LayerOp(Op::Kind kind, int at, Layer l = Layer()) {
    Op op;
    op.kind = kind, op.a = at, op.layer = static_cast<Layer &&>(l);
    return op;
}

void Editor::AddLayer() {
    // The first "Layer n" not taken, counting on from the number of layers.
    for (int n = (int)doc.layers.size() + 1;; n++) {
        char text[24];
        int length = 0;
        for (const char *p = "Layer "; *p; p++) text[length++] = *p;
        char digits[12];
        int d = 0;
        for (int v = n; v; v /= 10) digits[d++] = (char)('0' + v % 10);
        while (d) text[length++] = digits[--d];
        Bytes name(text, text + length);
        bool taken = false;
        for (const Layer &l : doc.layers) taken = taken || l.unicodeName == name;
        if (taken) continue;
        Layer l;
        l.name = name, l.unicodeName = name;
        l.cels.resize(doc.frames.size());
        std::vector<Op> ops;
        ops.push_back(LayerOp(Op::kInsertLayer, layer + 1, static_cast<Layer &&>(l)));
        Do("Add Layer", static_cast<std::vector<Op> &&>(ops), layer + 1, frame);
        return;
    }
}

void Editor::DuplicateLayer() {
    const Layer &from = doc.layers[layer];
    Layer copy;
    // Shown and tiles carry over; the copy starts unlocked, as in the modern app.
    copy.flags = from.flags & (kLayerVisible | kLayerTiles);
    static const char kCopy[] = " copy";
    copy.name = from.name;
    copy.name.insert(copy.name.end(), kCopy, kCopy + 5);
    if (copy.name.size() > 255) copy.name.resize(255);
    copy.unicodeName = from.unicodeName;
    copy.unicodeName.insert(copy.unicodeName.end(), kCopy, kCopy + 5);
    copy.cels = from.cels;
    std::vector<Op> ops;
    ops.push_back(LayerOp(Op::kInsertLayer, layer + 1, static_cast<Layer &&>(copy)));
    Do("Duplicate Layer", static_cast<std::vector<Op> &&>(ops), layer + 1, frame);
}

void Editor::DeleteLayer() {
    if (!CanDeleteLayer()) return;
    std::vector<Op> ops;
    ops.push_back(LayerOp(Op::kRemoveLayer, layer));
    Do("Delete Layer", static_cast<std::vector<Op> &&>(ops), layer > 0 ? layer - 1 : 0, frame);
}

bool Editor::CanMergeDown() const {
    if (layer < 1) return false;
    const Layer &top = doc.layers[layer], &below = doc.layers[layer - 1];
    return !below.isTiles() && top.isVisible() && below.isVisible() && !(top.flags & kLayerLocked) && !(below.flags & kLayerLocked);
}

void Editor::MergeDown() {
    if (!CanMergeDown()) return;
    std::vector<Op> ops;
    // The top layer drawn onto the one below, frame by frame, then removed.
    for (int f = 0; f < (int)doc.frames.size(); f++) {
        Bytes before = doc.layers[layer - 1].cels[f].pixels;
        Bitmap cel = Cel(layer - 1, f);
        doc.DrawLayer(layer, f, cel.pixels, 0, 0, doc.width, doc.height);
        Op op;
        if (PixelOp(layer - 1, f, before, cel.bounds(), op)) ops.push_back(static_cast<Op &&>(op));
        // Put it back as it was: Do applies the ops.
        doc.layers[layer - 1].cels[f].pixels = before;
    }
    ops.push_back(LayerOp(Op::kRemoveLayer, layer));
    Do("Merge Down", static_cast<std::vector<Op> &&>(ops), layer - 1, frame);
}

void Editor::MoveLayer(int from, int to) {
    if (from == to || to < 0 || to >= (int)doc.layers.size()) return;
    Op op;
    op.kind = Op::kMoveLayer, op.a = from, op.b = to;
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    Do("Move Layer", static_cast<std::vector<Op> &&>(ops), to, frame);
}

static Op InfoOp(const Layer &l, int at) {
    Op op;
    op.kind = Op::kLayerInfo, op.a = at;
    op.info[0].flags = l.flags, op.info[0].name = l.name, op.info[0].unicodeName = l.unicodeName;
    op.info[1].flags = l.flags, op.info[1].name = l.name, op.info[1].unicodeName = l.unicodeName;
    return op;
}

void Editor::SetLayerFlags(int l, uint16_t flags) {
    const Layer &was = doc.layers[l];
    flags = (flags & (kLayerVisible | kLayerLocked)) | (was.flags & kLayerTiles);
    if (flags == was.flags) return;
    Op op = InfoOp(was, l);
    op.info[1].flags = flags;
    bool shown = (flags ^ was.flags) & kLayerVisible;
    const char *name = shown ? (flags & kLayerVisible ? "Show Layer" : "Hide Layer") : (flags & kLayerLocked ? "Lock Layer" : "Unlock Layer");
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    Do(name, static_cast<std::vector<Op> &&>(ops), layer, frame);
}

void Editor::RenameLayer(int l, const Bytes &name) {
    Bytes fitted(name.begin(), name.begin() + (name.size() > 255 ? 255 : name.size()));
    if (fitted == doc.layers[l].name || fitted.empty()) return;
    Op op = InfoOp(doc.layers[l], l);
    op.info[1].name = fitted;
    op.info[1].unicodeName = UTF8FromMacRoman(fitted);
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    Do("Rename Layer", static_cast<std::vector<Op> &&>(ops), layer, frame);
}

void Editor::AddFrame(bool duplicating) {
    Op op;
    op.kind = Op::kInsertFrame, op.a = frame + 1;
    op.frame[0] = doc.frames[frame];
    for (const Layer &l : doc.layers) op.column.push_back(duplicating ? l.cels[frame] : immij::Cel());
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    Do(duplicating ? "Duplicate Frame" : "Add Frame", static_cast<std::vector<Op> &&>(ops), layer, frame + 1);
}

void Editor::DeleteFrame() {
    if (!CanDeleteFrame()) return;
    Op op;
    op.kind = Op::kRemoveFrame, op.a = frame;
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    int after = frame < (int)doc.frames.size() - 1 ? frame : frame - 1;
    Do("Delete Frame", static_cast<std::vector<Op> &&>(ops), layer, after);
}

void Editor::MoveFrame(int from, int to) {
    if (from == to || to < 0 || to >= (int)doc.frames.size()) return;
    Op op;
    op.kind = Op::kMoveFrame, op.a = from, op.b = to;
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    Do("Move Frame", static_cast<std::vector<Op> &&>(ops), layer, to);
}

// The palette, as the modern app's Sprite and Editor change it.

static Op ColorsOp(const Document &doc, const std::vector<Color> &after, bool transparent) {
    Op op;
    op.kind = Op::kColors;
    op.colors[0] = doc.colors, op.colors[1] = after;
    op.transparent[0] = doc.isIndexZeroTransparent, op.transparent[1] = transparent;
    op.paletteName[0] = op.paletteName[1] = doc.paletteName;
    op.paletteUnicodeName[0] = op.paletteUnicodeName[1] = doc.paletteUnicodeName;
    return op;
}

std::vector<Op> Editor::Remap(const uint8_t table[256], const std::vector<Color> &colors) {
    std::vector<Op> ops;
    for (int l = 0; l < (int)doc.layers.size(); l++) {
        for (int f = 0; f < (int)doc.frames.size(); f++) {
            immij::Bytes &pixels = doc.layers[l].cels[f].pixels;
            if (pixels.empty()) continue;
            immij::Bytes before = pixels;
            for (uint8_t &v : pixels) v = table[v];
            Op op;
            if (PixelOp(l, f, before, PixelRect(0, 0, doc.width, doc.height), op)) ops.push_back(static_cast<Op &&>(op));
            pixels = before;  // Do applies the ops
        }
    }
    if (doc.hasTiles()) {
        Op op;
        op.kind = Op::kTiles;
        op.tiles[0] = op.tiles[1] = doc.tileset.tiles;
        for (size_t t = 1; t < op.tiles[1].size(); t++)
            for (uint8_t &v : op.tiles[1][t]) v = table[v];
        if (op.tiles[0] != op.tiles[1]) ops.push_back(static_cast<Op &&>(op));
    }
    ops.push_back(ColorsOp(doc, colors, doc.isIndexZeroTransparent));
    return ops;
}

void Editor::SetColor(int i, Color c) {
    if (i < 0 || i >= (int)doc.colors.size()) return;
    const Color &was = doc.colors[i];
    if (was.r == c.r && was.g == c.g && was.b == c.b) return;
    std::vector<Color> colors = doc.colors;
    colors[i] = c;
    std::vector<Op> ops(1, ColorsOp(doc, colors, doc.isIndexZeroTransparent));
    Do("Change Color", static_cast<std::vector<Op> &&>(ops), layer, frame);
}

void Editor::AddColor() {
    refusal = nullptr;
    if (doc.colors.size() >= 256) {
        refusal = "Palettes hold at most 256 colors.";
        return;
    }
    std::vector<Color> colors = doc.colors;
    colors.push_back(colors[foreground]);
    std::vector<Op> ops(1, ColorsOp(doc, colors, doc.isIndexZeroTransparent));
    Do("Add Color", static_cast<std::vector<Op> &&>(ops), layer, frame);
    foreground = (int)doc.colors.size() - 1;
}


void Editor::ReplacePalette(const Palette &p, bool matchColors) {
    if (p.colors.empty() || p.colors.size() > 256) return;
    const std::vector<Color> &old = doc.colors, &now = p.colors;
    uint8_t table[256];
    for (int i = 0; i < 256; i++) {
        if (i == 0) {
            table[i] = 0;
        } else if (matchColors && i < (int)old.size()) {
            table[i] = (uint8_t)Nearest(now, old[i]);
        } else {
            table[i] = (uint8_t)(i < (int)now.size() ? i : now.size() - 1);
        }
    }
    std::vector<Op> ops = Remap(table, now);
    Op &colors = ops.back();
    colors.paletteUnicodeName[1] = p.name;
    colors.paletteName[1] = MacRomanFromUTF8(p.name);
    Do("Replace Palette", static_cast<std::vector<Op> &&>(ops), layer, frame);
    if (foreground >= (int)doc.colors.size()) foreground = (int)doc.colors.size() - 1;
    if (background >= (int)doc.colors.size()) background = 0;
}

void Editor::RenamePalette(const Bytes &name) {
    if (name == doc.paletteUnicodeName) return;
    Op op = ColorsOp(doc, doc.colors, doc.isIndexZeroTransparent);
    op.paletteUnicodeName[1] = name;
    op.paletteName[1] = MacRomanFromUTF8(name);
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    Do("Rename Palette", static_cast<std::vector<Op> &&>(ops), layer, frame);
}

void Editor::RemoveColor(int i) {
    if (!CanRemoveColor(i)) return;
    std::vector<Color> colors = doc.colors;
    Color removed = colors[i];
    colors.erase(colors.begin() + i);
    // The nearest drawable color: never index 0, and the first of any equally near.
    int target = 1;
    for (int c = 2; c < (int)colors.size(); c++)
        if (Distance(colors[c], removed) < Distance(colors[target], removed)) target = c;
    uint8_t table[256];
    for (int v = 0; v < 256; v++) table[v] = (uint8_t)(v == i ? target : v > i ? v - 1 : v);
    Do("Remove Color", Remap(table, colors), layer, frame);
    if (foreground >= (int)doc.colors.size()) foreground = (int)doc.colors.size() - 1;
    if (background >= (int)doc.colors.size()) background = 0;
}

void Editor::MoveColor(int from, int to) {
    int n = (int)doc.colors.size();
    if (from < 1 || to < 1 || from >= n || to >= n || from == to) return;
    std::vector<Color> colors = doc.colors;
    Color moving = colors[from];
    colors.erase(colors.begin() + from);
    colors.insert(colors.begin() + to, moving);
    // Where each old number goes once the color has moved.
    int order[256];
    for (int v = 0; v < 256; v++) order[v] = v;
    int moved = order[from];
    for (int v = from; v < to; v++) order[v] = order[v + 1];
    for (int v = from; v > to; v--) order[v] = order[v - 1];
    order[to] = moved;
    uint8_t table[256];
    for (int v = 0; v < 256; v++) table[order[v]] = (uint8_t)v;
    Do("Reorder Palette", Remap(table, colors), layer, frame);
    if (foreground == from) foreground = to;
}

void Editor::SetIndexZeroTransparent(bool on) {
    if (on == doc.isIndexZeroTransparent) return;
    std::vector<Op> ops(1, ColorsOp(doc, doc.colors, on));
    Do("Index 0 Transparency", static_cast<std::vector<Op> &&>(ops), layer, frame);
}

static Frame FrameFor(int ms) {
    ms = ms < 10 ? 10 : ms > 10000 ? 10000 : ms;
    return {TicksFor(ms), (uint16_t)ms};
}

void Editor::ResizeCanvas(int width, int height, double anchorX, double anchorY) {
    if (width < 1 || height < 1 || width > 4096 || height > 4096 || (width == doc.width && height == doc.height && anchorX == 0 && anchorY == 0))
        return;
    Op op;
    op.kind = Op::kDocument;
    op.other.push_back(Resized(doc, width, height, anchorX, anchorY));
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    Do("Canvas Size", static_cast<std::vector<Op> &&>(ops), layer, frame);
}

void Editor::SetDuration(int f, int ms) {
    Frame now = FrameFor(ms);
    if (now.ms == doc.frames[f].ms && now.ticks == doc.frames[f].ticks) return;
    Op op;
    op.kind = Op::kDuration, op.a = f, op.frame[0] = doc.frames[f], op.frame[1] = now;
    std::vector<Op> ops(1, static_cast<Op &&>(op));
    Do("Frame Duration", static_cast<std::vector<Op> &&>(ops), layer, frame);
}

void Editor::SetDurationForAll(int ms) {
    Frame now = FrameFor(ms);
    std::vector<Op> ops;
    for (int f = 0; f < (int)doc.frames.size(); f++) {
        if (doc.frames[f].ms == now.ms && doc.frames[f].ticks == now.ticks) continue;
        Op op;
        op.kind = Op::kDuration, op.a = f, op.frame[0] = doc.frames[f], op.frame[1] = now;
        ops.push_back(static_cast<Op &&>(op));
    }
    if (!ops.empty()) Do("Frame Durations", static_cast<std::vector<Op> &&>(ops), layer, frame);
}

}  // namespace immij
