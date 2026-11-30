// The editor: strokes must leave exactly the pixels the modern app's would, and undo must put
// back exactly what was there.
#include <string.h>
#include "../Core/Editor.h"
#include "../Core/IMJ.h"
#include "Check.h"

using namespace immij;

namespace {

struct RNG {
    uint64_t state;
    int Next(int n) {
        state = state * 6364136223846793005ull + 1442695040888963407ull;
        return (int)((state >> 33) % (uint64_t)n);
    }
    int Range(int lo, int hi) { return lo + Next(hi - lo + 1); }
};

Document Blank(int w, int h, int layers, int frames) {
    Document d;
    d.width = (uint16_t)w, d.height = (uint16_t)h;
    for (int i = 0; i < 6; i++) d.colors.push_back({(uint8_t)(i * 40), 0, 0});
    d.frames.assign(frames, Frame{6, 100});
    d.layers.resize(layers);
    for (Layer &l : d.layers) l.cels.resize(frames);
    return d;
}

Document Fixture(const char *name) {
    Bytes b = Load(name);
    Document d;
    ReadIMJ(b.data(), b.size(), d, 1u << 30);
    return d;
}

Bytes Pixels(const Editor &e, int l, int f) {
    const Bytes &p = e.doc.layers[l].cels[f].pixels;
    return p.empty() ? Bytes((size_t)e.doc.width * e.doc.height, 0) : p;
}

/// A mouse's worth of positions: mostly small moves, sometimes a jump, sometimes off the canvas.
std::vector<PixelPoint> Moves(RNG &r, int w, int h) {
    std::vector<PixelPoint> m(1, PixelPoint{r.Range(-2, w + 1), r.Range(-2, h + 1)});
    for (int n = r.Range(0, 40); n > 0; n--) {
        PixelPoint p = r.Next(6) == 0 ? PixelPoint{r.Range(-3, w + 2), r.Range(-3, h + 2)}
                                      : PixelPoint{m.back().x + r.Range(-2, 2), m.back().y + r.Range(-2, 2)};
        m.push_back(p);
    }
    return m;
}

}  // namespace

/// Following the pointer a point at a time must equal Swift's rule for the whole stroke:
/// lines between positions, made pixel-perfect, stamped onto the cel as it was.
static void TestStrokesMatchTheWholeStrokeRule() {
    RNG r = {77};
    for (int trial = 0; trial < 3000; trial++) {
        int w = r.Range(1, 30), h = r.Range(1, 30);
        Editor e(Blank(w, h, 1, 1));
        Bytes &cel = e.doc.layers[0].cels[0].pixels;
        if (r.Next(2)) {
            cel.resize((size_t)w * h);
            for (uint8_t &v : cel) v = (uint8_t)r.Next(4);
        }
        Bytes before = Pixels(e, 0, 0);
        e.tool = r.Next(3) ? kPencil : kEraser;
        e.SetBrush(r.Next(3) ? 1 : r.Range(2, 6));
        e.pixelPerfect = r.Next(4) != 0;
        e.foreground = r.Range(1, 5), e.background = r.Range(0, 5);
        bool secondary = r.Next(4) == 0;
        std::vector<PixelPoint> moves = Moves(r, w, h);

        e.Down(moves[0], secondary, false, false);
        for (size_t i = 1; i < moves.size(); i++) e.Drag(moves[i]);
        e.Up();

        Path path(1, moves[0]);
        for (size_t i = 1; i < moves.size(); i++)
            if (moves[i] != moves[i - 1]) {
                Path segment = Line(moves[i - 1], moves[i]);
                path.insert(path.end(), segment.begin() + 1, segment.end());
            }
        uint8_t index = e.tool == kEraser ? 0 : (uint8_t)(secondary ? e.background : e.foreground);
        if (e.brush == 1 && e.pixelPerfect && e.tool == kPencil) path = PixelPerfect(path);
        Bytes expected = before;
        Bitmap b = {w, h, expected.data()};
        Stamp(b, path.data(), path.size(), e.brush, index, nullptr);
        CHECK(Pixels(e, 0, 0) == expected, "trial %d: %dx%d brush %d", trial, w, h, e.brush);
        bool blank = true;
        for (uint8_t v : expected) blank = blank && !v;
        CHECK(blank == e.doc.layers[0].cels[0].pixels.empty(), "trial %d: blank cels aren't kept", trial);
    }
}

/// Random strokes, fills and picks across layers and frames; undoing them all gives back the
/// file byte for byte, and redoing them all gives the edited one.
static void TestUndoRestoresExactly() {
    RNG r = {5};
    for (const char *name : {"sample.imj", "picture.imj", "timing.imj"}) {
        Editor e(Fixture(name));
        Bytes original = WriteIMJ(e.doc);
        int steps = 0;
        for (int i = 0; i < 120; i++) {
            e.layer = r.Next((int)e.doc.layers.size());
            e.frame = r.Next((int)e.doc.frames.size());
            e.tool = (Tool)r.Next(kToolCount);
            e.SetBrush(r.Range(1, 4));
            e.foreground = r.Range(1, (int)e.doc.colors.size() - 1);
            std::vector<PixelPoint> moves = Moves(r, e.doc.width, e.doc.height);
            unsigned long before = e.changeCount;
            e.Down(moves[0], r.Next(4) == 0, false, false);
            for (size_t k = 1; k < moves.size(); k++) e.Drag(moves[k]);
            e.Up();
            steps += e.changeCount != before;
        }
        Bytes edited = WriteIMJ(e.doc);
        CHECK(steps > 30 && edited != original, "%s: only %d steps changed anything", name, steps);
        int undone = 0;
        while (e.CanUndo()) e.Undo(), undone++;
        CHECK(undone == steps, "%s: %d steps, %d undone", name, steps, undone);
        CHECK(WriteIMJ(e.doc) == original, "%s: undoing everything doesn't restore the file", name);
        while (e.CanRedo()) e.Redo();
        CHECK(WriteIMJ(e.doc) == edited, "%s: redoing everything doesn't restore the edits", name);
    }
}

static void TestRules() {
    Editor e(Blank(8, 8, 2, 2));
    // Drawing then erasing every pixel leaves no cel behind.
    e.Down({3, 3}, false, false, false);
    e.Up();
    CHECK(!e.doc.layers[1].cels[0].pixels.empty(), "drawn");
    e.tool = kEraser;
    e.Down({3, 3}, false, false, false);
    e.Up();
    CHECK(e.doc.layers[1].cels[0].pixels.empty(), "erased back to blank");
    CHECK(e.CanUndo() && strcmp(e.UndoName(), "Eraser") == 0, "named step");

    // Shift draws a line from where the last stroke ended.
    e.tool = kPencil;
    e.Down({0, 0}, false, false, false);
    e.Up();
    e.Down({7, 0}, false, true, false);
    e.Up();
    int row = 0;
    for (int x = 0; x < 8; x++) row += e.doc.layers[1].cels[0].pixels[x] == 1;
    CHECK(row == 8, "shift-click line covers %d of 8", row);

    // ...but not from a stroke on another frame.
    e.frame = 1;
    e.Down({7, 7}, false, true, false);
    e.Up();
    int drawn = 0;
    for (uint8_t v : e.doc.layers[1].cels[1].pixels) drawn += v != 0;
    CHECK(drawn == 1, "shift-click on another frame draws %d pixels, not a line", drawn);
    e.frame = 0;

    // A step keeps only the pixels it changed.
    {
        Editor small(Blank(30, 30, 1, 1));
        small.Down({10, 10}, false, false, false);
        small.Up();
        CHECK(small.HistoryBytes() == 2, "one pixel costs %zu bytes of undo", small.HistoryBytes());
        // A line whose first pixel already had the color keeps just the two it changed.
        small.Down({20, 20}, false, false, false);
        small.Up();
        small.Down({20, 20}, false, false, false);
        small.Drag({22, 20});
        small.Up();
        CHECK(small.HistoryBytes() == 2 + 2 + 4, "a line over a drawn pixel costs %zu bytes of undo", small.HistoryBytes());
        small.Undo();
        small.Undo();
        // A new step forgets what was undone.
        small.Undo();
        CHECK(small.CanRedo(), "can redo");
        small.Down({3, 3}, false, false, false);
        small.Up();
        CHECK(!small.CanRedo() && small.HistoryBytes() == 2, "redo is gone after a new step");
    }

    // Hidden, locked and tile layers refuse, and say why.
    unsigned long count = e.changeCount;
    e.doc.layers[1].flags = 0;
    e.Down({5, 5}, false, false, false);
    CHECK(e.refusal && strstr(e.refusal, "hidden") && e.changeCount == count, "hidden");
    e.doc.layers[1].flags = kLayerVisible | kLayerLocked;
    e.Down({5, 5}, false, false, false);
    CHECK(e.refusal && strstr(e.refusal, "locked") && e.changeCount == count, "locked");
    e.doc.layers[1].flags = kLayerVisible;

    // The eyedropper reads what's shown; option picks with any tool; index 0 goes only to
    // the secondary color.
    e.doc.layers[0].cels[0].pixels.assign(64, 4);
    e.tool = kFill;
    e.Down({6, 6}, false, false, true);
    e.Up();
    CHECK(e.foreground == 4 && e.changeCount == count, "option-click picks instead of filling");
    e.tool = kEyedropper;
    e.Down({0, 0}, false, false, false);
    CHECK(e.foreground == 1, "picks the top layer's color");
    e.Drag({5, 5});
    e.Up();
    CHECK(e.foreground == 4, "dragging keeps picking");
    e.doc.layers[0].cels[0].pixels = Bytes();
    e.Down({6, 6}, true, false, false);
    e.Up();
    CHECK(e.background == 0 && e.foreground == 4, "secondary picks 0");
    e.Down({6, 6}, false, false, false);
    e.Up();
    CHECK(e.foreground == 4, "primary never picks 0");

    // Swap never makes index 0 the drawing color.
    e.background = 0;
    e.SwapColors();
    CHECK(e.foreground == 4 && e.background == 0, "swap with 0");
    e.background = 2;
    e.SwapColors();
    CHECK(e.foreground == 2 && e.background == 4, "swap");
    e.SetBrush(99);
    CHECK(e.brush == 32, "brush limit");
}

/// Undo keeps a bounded amount of memory, dropping the oldest steps.
static void TestHistoryLimit() {
    Editor e(Blank(64, 64, 1, 1));
    e.historyLimit = 20000;
    e.tool = kFill;
    for (int i = 0; i < 40; i++) {
        e.foreground = 1 + i % 5;
        e.Down({0, 0}, false, false, false);
        e.Up();
    }
    int n = 0;
    while (e.CanUndo()) e.Undo(), n++;
    CHECK(n >= 1 && n * 64 * 64 * 2 <= 20000 + 64 * 64 * 2, "kept %d steps of 8 KB in 20 KB", n);
    CHECK(!e.doc.layers[0].cels[0].pixels.empty(), "the oldest steps were dropped, so not back to blank");
}

void RunEditorTests() {
    TestStrokesMatchTheWholeStrokeRule();
    TestUndoRestoresExactly();
    TestRules();
    TestHistoryLimit();
}
