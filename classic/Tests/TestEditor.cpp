// The editor: strokes must leave exactly the pixels the modern app's would, and undo must put
// back exactly what was there.
#include <string.h>
#include <sstream>
#include "../Core/Editor.h"
#include "../Core/View.h"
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
        CHECK(steps > 20 && edited != original, "%s: only %d steps changed anything", name, steps);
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

static Bytes Hex(const std::string &h) {
    Bytes b;
    for (size_t i = 0; i + 1 < h.size(); i += 2) b.push_back((uint8_t)strtoul(h.substr(i, 2).c_str(), nullptr, 16));
    return b;
}

/// Swift's layer and frame edits, replayed: the file must match after every one, and undoing
/// them all must give back the original, byte for byte.
static void TestStructureMatchesSwift(const char *fixture) {
    std::string text((const char *)Load(fixture).data(), Load(fixture).size());
    size_t at = 0;
    Editor *e = nullptr;
    Bytes original;
    std::string name;
    int steps = 0;
    auto finish = [&]() {
        if (!e) return;
        Bytes edited = WriteIMJ(e->doc);
        int undone = 0;
        while (e->CanUndo()) e->Undo(), undone++;
        CHECK(WriteIMJ(e->doc) == original, "%s: undoing %d steps doesn't restore the file", name.c_str(), undone);
        while (e->CanRedo()) e->Redo();
        CHECK(WriteIMJ(e->doc) == edited, "%s: redoing doesn't restore the edits", name.c_str());
        delete e;
    };
    while (at < text.size()) {
        size_t end = text.find('\n', at);
        std::string line = text.substr(at, end - at);
        at = end + 1;
        if (line.empty() || line[0] == '#') continue;
        char op[32] = "";
        int a = 0, b = 0;
        char word[600] = "";
        sscanf(line.c_str(), "%31s", op);
        if (!strcmp(op, "file")) {
            finish();
            name = line.substr(5);
            e = new Editor(Fixture((name + ".imj").c_str()));
            e->historyLimit = 64 << 20;
            original = WriteIMJ(e->doc);
            continue;
        }
        std::string want = line.substr(line.rfind("= ") + 2);
        if (!strcmp(op, "new")) {
            // A new sprite, made without an editor.
            int w, h;
            sscanf(line.c_str(), "%*s %d %d %d", &a, &w, &h);
            CHECK(Fnv(WriteIMJ(NewDocument(w, h, a))) == want, "new sprite, palette %d, %dx%d", a, w, h);
            steps++;
            continue;
        }
        sscanf(line.c_str(), "%*s %d %d", &a, &b);
        unsigned long before = e->changeCount;
        if (!strcmp(op, "addlayer")) e->layer = a, e->AddLayer();
        else if (!strcmp(op, "duplayer")) e->layer = a, e->DuplicateLayer();
        else if (!strcmp(op, "deletelayer")) e->layer = a, e->DeleteLayer();
        else if (!strcmp(op, "merge")) e->layer = a, e->MergeDown();
        else if (!strcmp(op, "movelayer")) e->MoveLayer(a, b);
        else if (!strcmp(op, "flags")) e->SetLayerFlags(a, (uint16_t)b);
        else if (!strcmp(op, "rename")) sscanf(line.c_str(), "%*s %d %599s", &a, word), e->RenameLayer(a, Hex(word));
        else if (!strcmp(op, "addframe")) e->frame = a, e->AddFrame(b);
        else if (!strcmp(op, "deleteframe")) e->frame = a, e->DeleteFrame();
        else if (!strcmp(op, "moveframe")) e->MoveFrame(a, b);
        else if (!strcmp(op, "duration")) e->SetDuration(a, b);
        else if (!strcmp(op, "durationall")) e->SetDurationForAll(a);
        else if (!strcmp(op, "color")) {
            int r, g, bl;
            sscanf(line.c_str(), "%*s %d %d %d %d", &a, &r, &g, &bl);
            e->SetColor(a, Color{(uint8_t)r, (uint8_t)g, (uint8_t)bl});
        } else if (!strcmp(op, "addcolor")) e->foreground = a, e->AddColor();
        else if (!strcmp(op, "removecolor")) e->RemoveColor(a);
        else if (!strcmp(op, "movecolor")) e->MoveColor(a, b);
        else if (!strcmp(op, "transparent")) e->SetIndexZeroTransparent(a);
        else if (!strcmp(op, "replace")) {
            std::istringstream in(line);
            std::string word, mode, name, colors;
            in >> word >> mode >> name >> colors;
            Palette p;
            p.name = Hex(name);
            Bytes rgb = Hex(colors);
            for (size_t i = 0; i + 2 < rgb.size(); i += 3) p.colors.push_back(Color{rgb[i], rgb[i + 1], rgb[i + 2]});
            e->foreground = (int)e->doc.colors.size() - 1;
            e->ReplacePalette(p, mode == "match");
            CHECK(e->foreground < (int)e->doc.colors.size() && e->background < (int)e->doc.colors.size(), "colors in range");
        } else if (!strcmp(op, "resize")) {
            double ax, ay;
            sscanf(line.c_str(), "%*s %d %d %lf %lf", &a, &b, &ax, &ay);
            e->ResizeCanvas(a, b, ax, ay);
        }
        else CHECK(false, "unknown op %s", op);
        (void)before;
        Bytes file = WriteIMJ(e->doc);
        CHECK(Fnv(file) == want, "%s: after `%s` the file differs from Swift's", name.c_str(), line.substr(0, line.rfind(" =")).c_str());
        steps++;
    }
    finish();
    CHECK(steps > 150, "%s: only %d steps", fixture, steps);
}

/// Each command chooses the layer and frame the modern app would, and undo restores the choice.
static void TestStructureSelection() {
    Editor e(Blank(4, 4, 3, 3));
    e.layer = 1, e.frame = 1;
    e.AddLayer();
    CHECK(e.layer == 2 && e.doc.layers.size() == 4 && e.doc.layers[2].name == Bytes({'L', 'a', 'y', 'e', 'r', ' ', '4'}), "add above, named Layer 4");
    e.DuplicateLayer();
    CHECK(e.layer == 3 && e.doc.layers[3].name.size() == 12, "duplicate above");
    e.layer = 0;
    e.DeleteLayer();
    CHECK(e.layer == 0 && e.doc.layers.size() == 4, "deleting the bottom chooses the new bottom");
    e.Undo();
    CHECK(e.layer == 0 && e.doc.layers.size() == 5, "undo chooses the restored layer");
    e.doc.layers[e.layer].flags |= kLayerLocked;
    e.DuplicateLayer();
    CHECK(!(e.doc.layers[e.layer].flags & kLayerLocked) && (e.doc.layers[e.layer - 1].flags & kLayerLocked), "a copy starts unlocked");
    e.Undo();
    e.doc.layers[e.layer].flags &= ~kLayerLocked;
    e.AddFrame(false);
    CHECK(e.frame == 2 && e.doc.frames.size() == 4, "add frame after");
    e.frame = 1;
    e.DeleteFrame();
    CHECK(e.frame == 1 && e.doc.frames.size() == 3, "deleting a middle frame keeps its place");
    e.Undo();
    e.frame = 2;
    e.frame = 3;
    e.DeleteFrame();
    CHECK(e.frame == 2, "deleting the last frame chooses the one before");
    e.MoveFrame(2, 0);
    CHECK(e.frame == 0, "a moved frame stays chosen");
    e.SetDuration(0, 3);
    CHECK(e.doc.frames[0].ms == 10 && e.doc.frames[0].ticks == 1, "durations are at least 10 ms");
    e.RenameLayer(0, Bytes());
    CHECK(strcmp(e.UndoName(), "Frame Duration") == 0, "an empty name is refused");
    e.layer = 1;
    e.doc.layers[0].flags |= kLayerLocked;
    CHECK(!e.CanMergeDown(), "can't merge into a locked layer");
}

/// Thumbnails read single pixels; they must agree with flattening, for every fixture.
static void TestPixelAt() {
    for (const char *name : {"sample.imj", "tiles.imj", "picture.imj", "unicode.imj"}) {
        Document d = Fixture(name);
        Bytes flat((size_t)d.width * d.height), one((size_t)d.width * d.height);
        bool same = true;
        for (int f = 0; f < (int)d.frames.size(); f++) {
            d.Flatten(f, flat.data());
            for (int y = 0; y < d.height; y++)
                for (int x = 0; x < d.width; x++) same = same && d.PixelAt(-1, f, x, y) == flat[(size_t)y * d.width + x];
            for (int l = 0; l < (int)d.layers.size(); l++) {
                memset(one.data(), 0, one.size());
                d.DrawLayer(l, f, one.data(), 0, 0, d.width, d.height);
                for (int y = 0; y < d.height; y++)
                    for (int x = 0; x < d.width; x++) same = same && d.PixelAt(l, f, x, y) == one[(size_t)y * d.width + x];
            }
        }
        CHECK(same, "%s: PixelAt disagrees with Flatten", name);
    }
}

/// The drawing color follows palette edits as in the modern app.
static void TestPaletteChoices() {
    Editor e(Blank(4, 4, 1, 1));  // six colors
    e.foreground = 2;
    e.AddColor();
    CHECK(e.foreground == 6 && e.doc.colors[6].r == e.doc.colors[2].r, "a new color copies the drawing color and becomes it");
    e.MoveColor(6, 1);
    CHECK(e.foreground == 1, "a moved drawing color stays the drawing color");
    e.foreground = 6, e.background = 6;
    e.RemoveColor(6);
    CHECK(e.foreground == 5 && e.background == 0, "removing the last color moves the choices back in range");
    CHECK(!e.CanRemoveColor(0), "color 0 stays");
    while (e.doc.colors.size() < 256) e.AddColor();
    unsigned long count = e.changeCount;
    e.AddColor();
    CHECK(e.refusal && e.changeCount == count, "a palette holds 256 colors");
    Editor two(Blank(4, 4, 1, 1));
    while (two.doc.colors.size() > 2) two.RemoveColor(1);
    CHECK(!two.CanRemoveColor(1), "a palette keeps at least two colors");
}

/// A cel's pixels as rows of digits, for readable expectations.
static std::string Rows(const Editor &e, int l = 0, int f = 0) {
    Bytes p = Pixels(e, l, f);
    std::string s;
    for (int y = 0; y < e.doc.height; y++) {
        for (int x = 0; x < e.doc.width; x++) s += (char)('0' + p[(size_t)y * e.doc.width + x]);
        s += '\n';
    }
    return s;
}

static void SetRows(Editor &e, const char *rows) {
    Bytes &p = e.doc.layers[0].cels[0].pixels;
    p.assign((size_t)e.doc.width * e.doc.height, 0);
    for (size_t i = 0, k = 0; rows[k]; k++)
        if (rows[k] != '\n') p[i++] = (uint8_t)(rows[k] - '0');
}

static void Drag(Editor &e, std::initializer_list<PixelPoint> points, bool shift = false) {
    const PixelPoint *p = points.begin();
    e.Down(*p, false, shift, false);
    for (++p; p != points.end(); ++p) e.Drag(*p, shift);
    e.Up();
}

/// Shapes rubber-band from the cel as it was, and match the drawing rules Swift's tests verify.
static void TestShapes() {
    RNG r = {31};
    for (int trial = 0; trial < 600; trial++) {
        int w = r.Range(2, 24), h = r.Range(2, 24);
        Editor e(Blank(w, h, 1, 1));
        Bytes &cel = e.doc.layers[0].cels[0].pixels;
        cel.resize((size_t)w * h);
        for (uint8_t &v : cel) v = (uint8_t)r.Next(3);
        Bytes before = cel;
        e.tool = (Tool)(kLine + r.Next(3));
        e.filled = r.Next(2);
        e.SetBrush(r.Next(3) ? 1 : r.Range(2, 4));
        e.foreground = r.Range(3, 5);
        PixelPoint a = {r.Range(-3, w + 2), r.Range(-3, h + 2)};
        std::vector<PixelPoint> moves(1, a);
        for (int n = r.Range(1, 8); n; n--) moves.push_back({r.Range(-3, w + 2), r.Range(-3, h + 2)});
        e.Down(a, false, false, false);
        for (size_t i = 1; i < moves.size(); i++) e.Drag(moves[i]);
        e.Up();
        Bytes expected = before;
        Bitmap b = {w, h, expected.data()};
        PixelPoint end = moves.back();
        if (e.tool == kLine) {
            Path line = Line(a, end);
            Stamp(b, line.data(), line.size(), e.brush, (uint8_t)e.foreground, nullptr);
        } else if (e.tool == kRectangle) {
            DrawRectangle(b, PixelRect::Spanning(a, end), e.filled, (uint8_t)e.foreground, nullptr);
        } else {
            DrawEllipse(b, PixelRect::Spanning(a, end), e.filled, (uint8_t)e.foreground, nullptr);
        }
        CHECK(Pixels(e, 0, 0) == expected, "trial %d: tool %d leaves only the final shape", trial, e.tool);
    }

    // Shift: lines snap to horizontal, vertical or 45 degrees; boxes become squares.
    Editor e(Blank(8, 8, 1, 1));
    e.tool = kLine;
    Drag(e, {{0, 0}, {5, 2}}, true);
    CHECK(Rows(e) == "11111100\n00000000\n00000000\n00000000\n00000000\n00000000\n00000000\n00000000\n", "snapped flat:\n%s", Rows(e).c_str());
    e.Undo();
    Drag(e, {{0, 0}, {3, 4}}, true);
    CHECK(Rows(e) == "10000000\n01000000\n00100000\n00010000\n00001000\n00000000\n00000000\n00000000\n", "snapped diagonal:\n%s", Rows(e).c_str());
    e.Undo();
    // Neither nearly flat nor nearly upright: a 45 degree line.
    Drag(e, {{0, 0}, {4, 3}}, true);
    CHECK(Rows(e) == "10000000\n01000000\n00100000\n00010000\n00001000\n00000000\n00000000\n00000000\n", "snapped to 45 degrees:\n%s", Rows(e).c_str());
    e.Undo();
    // Shapes stay inside the selection too.
    e.selection = PixelRect(0, 0, 3, 8);
    Drag(e, {{0, 7}, {7, 7}});
    CHECK(Rows(e) == "00000000\n00000000\n00000000\n00000000\n00000000\n00000000\n00000000\n11100000\n", "a clipped line:\n%s", Rows(e).c_str());
    e.Undo();
    e.Deselect();
    e.tool = kRectangle;
    e.filled = true;
    Drag(e, {{1, 1}, {6, 3}}, true);
    CHECK(Rows(e) == "00000000\n01111110\n01111110\n01111110\n01111110\n01111110\n01111110\n00000000\n", "squared:\n%s", Rows(e).c_str());
    CHECK(strcmp(e.UndoName(), "Rectangle") == 0, "named");
}

static void TestSelection() {
    Editor e(Blank(6, 4, 1, 1));
    // Dragging selects, within the canvas; Shift makes it square; a click clears it.
    e.tool = kSelect;
    Drag(e, {{1, 1}, {9, 2}});
    CHECK(e.selection == PixelRect(1, 1, 5, 2), "selected %d,%d %dx%d", e.selection.x, e.selection.y, e.selection.width, e.selection.height);
    Drag(e, {{0, 0}, {2, 1}}, true);
    CHECK(e.selection == PixelRect(0, 0, 3, 3), "squared");
    Drag(e, {{3, 3}});
    CHECK(!e.HasSelection(), "a click deselects");
    unsigned long count = e.changeCount;
    e.doc.layers[0].cels[0].pixels.assign(24, 4);
    e.Down({1, 1}, false, false, true);
    e.Up();
    CHECK(e.changeCount == count && e.foreground == 1, "option doesn't pick with the select tool");
    e.doc.layers[0].cels[0].pixels = Bytes();

    // Every tool stays inside it.
    e.selection = PixelRect(1, 1, 3, 2);
    e.tool = kPencil;
    Drag(e, {{0, 1}, {5, 1}});
    e.tool = kFill;
    e.foreground = 2;
    Drag(e, {{2, 2}});
    CHECK(Rows(e) == "000000\n011100\n022200\n000000\n", "clipped:\n%s", Rows(e).c_str());
    e.ClearSelection();
    CHECK(Rows(e) == "000000\n000000\n000000\n000000\n" && strcmp(e.UndoName(), "Clear") == 0, "cleared");
    e.Undo();

    // Moving lifts the selection: index 0 is left behind, and the content's own 0s let the
    // layer show through. The selection goes along.
    SetRows(e, "330000\n301000\n000000\n000000\n");
    e.selection = PixelRect(0, 0, 2, 2);
    e.tool = kMove;
    e.Down({0, 0}, false, false, false);
    e.Drag({1, 0});
    CHECK(e.selection == PixelRect(1, 0, 2, 2), "the selection moves while dragging");
    e.Drag({2, 1});
    e.Up();
    CHECK(Rows(e) == "000000\n003300\n003000\n000000\n", "moved:\n%s", Rows(e).c_str());
    CHECK(e.selection == PixelRect(2, 1, 2, 2), "the selection moved with it");
    e.Undo();
    CHECK(Rows(e) == "330000\n301000\n000000\n000000\n", "undo puts it back:\n%s", Rows(e).c_str());
    e.selection = PixelRect(0, 0, 2, 2);
    SetRows(e, "330000\n301000\n000000\n000000\n");
    e.selection = PixelRect(0, 0, 2, 1);
    Drag(e, {{0, 0}, {1, 1}});
    CHECK(Rows(e) == "000000\n333000\n000000\n000000\n", "transparent over the ground:\n%s", Rows(e).c_str());
    // The moved pixels' own 0s don't cover what's under them.
    SetRows(e, "330000\n301000\n000000\n000000\n");
    e.selection = PixelRect(0, 0, 2, 2);
    Drag(e, {{0, 0}, {1, 0}});
    CHECK(Rows(e) == "033000\n031000\n000000\n000000\n", "see-through over color:\n%s", Rows(e).c_str());

    // Moved off the edge and back, nothing's lost: the lifted pixels are kept between moves.
    e.Deselect();
    SetRows(e, "120000\n340000\n000000\n000000\n");
    for (int i = 0; i < 3; i++) e.Nudge(-1, 0);
    CHECK(Rows(e) == "000000\n000000\n000000\n000000\n", "all gone off the edge");
    for (int i = 0; i < 3; i++) e.Nudge(1, 0);
    CHECK(Rows(e) == "120000\n340000\n000000\n000000\n", "all back:\n%s", Rows(e).c_str());
    // A selection that leaves the canvas entirely is dropped.
    e.selection = PixelRect(0, 0, 1, 1);
    e.Nudge(-1, 0);
    CHECK(!e.HasSelection(), "an invisible selection goes");
}

/// Copy, Cut, Paste and Flip, as the modern app's Editor does them.
static void TestClipboard() {
    Editor e(Blank(6, 4, 1, 1));
    SetRows(e, "123000\n450000\n000000\n000000\n");

    // Copying takes the selection, with its place and palette; or the whole layer.
    Clip c;
    e.selection = PixelRect(0, 0, 2, 2);
    CHECK(e.Copy(c) && c.x == 0 && c.y == 0 && c.width == 2 && c.height == 2, "copied the selection");
    CHECK(c.pixels == Bytes({1, 2, 4, 5}) && c.colors.size() == 6 && c.colors[3].r == 120, "its pixels and colors");
    unsigned long count = e.changeCount;
    e.selection = PixelRect(4, 3, 9, 9);
    CHECK(e.Copy(c) && c.x == 4 && c.y == 3 && c.width == 2 && c.height == 1, "only what's on the canvas");
    CHECK(e.changeCount == count, "copying changes nothing");
    e.Deselect();
    CHECK(e.Copy(c) && c.width == 6 && c.height == 4 && c.pixels.size() == 24 && c.pixels[2] == 3, "the whole layer");

    // Pasting puts it back where it came from, over the layer, ready to move.
    e.selection = PixelRect(0, 0, 2, 1);
    e.Copy(c);
    e.Deselect();
    e.tool = kPencil;
    e.layer = 0;
    SetRows(e, "000000\n000000\n000000\n000000\n");
    e.Paste(c);
    CHECK(Rows(e) == "120000\n000000\n000000\n000000\n", "pasted in place:\n%s", Rows(e).c_str());
    CHECK(e.selection == PixelRect(0, 0, 2, 1) && e.tool == kMove && strcmp(e.UndoName(), "Paste") == 0, "selected, to move");
    // What it lands on comes back when it moves on: it floats until something else happens.
    SetRows(e, "330000\n000000\n000000\n000000\n");
    e.Deselect();
    e.selection = PixelRect(0, 0, 1, 1);
    Clip one;
    e.Copy(one);
    e.selection = PixelRect();
    SetRows(e, "000000\n050000\n000000\n000000\n");
    one.x = 1, one.y = 1;
    e.Paste(one);
    CHECK(Rows(e) == "000000\n030000\n000000\n000000\n", "over the 5:\n%s", Rows(e).c_str());
    e.Nudge(1, 0);
    CHECK(Rows(e) == "000000\n053000\n000000\n000000\n", "the 5 is still under it:\n%s", Rows(e).c_str());
    e.Undo();
    e.Undo();
    CHECK(Rows(e) == "000000\n050000\n000000\n000000\n", "undone:\n%s", Rows(e).c_str());
    // The clip's 0s let the layer show through.
    Clip holey;
    holey.width = 2, holey.height = 1, holey.pixels = {0, 2}, holey.colors = e.doc.colors;
    holey.x = 0, holey.y = 1;
    e.Paste(holey);
    CHECK(Rows(e) == "000000\n020000\n000000\n000000\n", "see-through:\n%s", Rows(e).c_str());

    // Off this canvas, it comes in at the top left.
    Clip far = holey;
    far.x = 20, far.y = -3;
    e.Deselect();
    e.Paste(far);
    CHECK(e.selection == PixelRect(0, 0, 2, 1) && Rows(e).substr(0, 7) == "020000\n", "top left:\n%s", Rows(e).c_str());

    // From another palette, each color becomes this one's nearest: never 0, and 0 stays 0.
    Clip other;
    other.width = 4, other.height = 1, other.x = 0, other.y = 3;
    other.colors = {{200, 0, 0}, {205, 0, 0}, {39, 1, 0}, {0, 0, 0}};
    other.pixels = {0, 1, 2, 3};
    e.Deselect();
    e.Paste(other);
    CHECK(Rows(e).substr(21) == "051100\n", "nearest colors:\n%s", Rows(e).c_str());
    e.Undo();
    other.pixels = {7, 9, 1, 1};
    e.Paste(other);
    CHECK(Rows(e).substr(21) == "005500\n", "indices past its palette are 0:\n%s", Rows(e).c_str());
    Clip junk = other;
    junk.pixels.pop_back();
    count = e.changeCount;
    e.Paste(junk);
    CHECK(e.changeCount == count, "a clip that doesn't add up is ignored");

    // A locked layer refuses.
    e.doc.layers[0].flags |= kLayerLocked;
    CHECK(e.Paste(other).isEmpty() && e.refusal, "locked");
    e.doc.layers[0].flags &= ~kLayerLocked;

    // Cutting copies, then clears; Clear without a selection clears the layer, like Delete.
    SetRows(e, "123000\n450000\n000000\n000000\n");
    e.selection = PixelRect(1, 0, 2, 2);
    e.Cut(c);
    CHECK(c.pixels == Bytes({2, 3, 5, 0}) && Rows(e) == "100000\n400000\n000000\n000000\n", "cut:\n%s", Rows(e).c_str());
    CHECK(strcmp(e.UndoName(), "Clear") == 0, "cutting is a Clear");
    e.Deselect();
    e.ClearSelection();
    CHECK(Rows(e) == "000000\n000000\n000000\n000000\n" && e.doc.layers[0].cels[0].pixels.empty(), "whole layer cleared");
    e.Undo();
    CHECK(Rows(e) == "100000\n400000\n000000\n000000\n", "and back");

    // Flips mirror the selection, or the layer.
    SetRows(e, "123000\n450000\n000000\n000000\n");
    e.selection = PixelRect(0, 0, 3, 2);
    e.Flip(true);
    CHECK(Rows(e) == "321000\n054000\n000000\n000000\n" && strcmp(e.UndoName(), "Flip Horizontal") == 0, "flipped across:\n%s", Rows(e).c_str());
    e.Flip(false);
    CHECK(Rows(e) == "054000\n321000\n000000\n000000\n" && strcmp(e.UndoName(), "Flip Vertical") == 0, "flipped over:\n%s", Rows(e).c_str());
    e.Deselect();
    e.Flip(true);
    CHECK(Rows(e) == "000450\n000123\n000000\n000000\n", "the whole layer:\n%s", Rows(e).c_str());
    e.Flip(false);
    CHECK(Rows(e) == "000000\n000000\n000123\n000450\n", "the whole layer over:\n%s", Rows(e).c_str());
    e.Undo(), e.Undo(), e.Undo(), e.Undo();
    CHECK(Rows(e) == "123000\n450000\n000000\n000000\n", "all undone:\n%s", Rows(e).c_str());

    // Tile layers aren't copied yet.
    e.doc.layers[0].flags |= kLayerTiles;
    CHECK(!e.Copy(c) && e.refusal, "tile layer");
    e.doc.layers[0].flags &= ~kLayerTiles;
}

/// The scrap's own flavor, and pictures from other apps.
static void TestClipData() {
    Clip c;
    c.x = -3, c.y = 300, c.width = 2, c.height = 3;
    c.colors = {{1, 2, 3}, {250, 251, 252}};
    c.pixels = {0, 1, 1, 0, 0, 1};
    Bytes d = ClipData(c);
    CHECK(d.size() == 10 + 6 + 6 && d[0] == 0xFF && d[1] == 0xFD, "encoded, x signed");
    Clip back;
    CHECK(ReadClip(d.data(), d.size(), back) && back.x == -3 && back.y == 300 && back.width == 2 && back.height == 3, "read back");
    CHECK(back.pixels == c.pixels && back.colors.size() == 2 && back.colors[1].b == 252, "pixels and colors");
    CHECK(!ReadClip(d.data(), d.size() - 1, back) && !ReadClip(d.data(), 9, back), "short");
    d.push_back(0);
    CHECK(!ReadClip(d.data(), d.size(), back), "long");
    Bytes zero = ClipData(Clip());
    CHECK(!ReadClip(zero.data(), zero.size(), back), "empty");

    // Each new color gets the next index after 0, which stays for transparency.
    uint8_t rgb[2][3][4] = {{{0, 9, 9, 9}, {0, 0, 0, 0}, {0, 9, 9, 9}}, {{0, 1, 2, 3}, {0, 0, 0, 0}, {0, 0, 0, 0}}};
    Clip pic;
    pic.x = 5;
    CHECK(ClipFromRGB(&rgb[0][0][0], 3, 2, 12, pic) == kImageOK, "imported");
    CHECK(pic.x == 0 && pic.width == 3 && pic.height == 2 && pic.pixels == Bytes({1, 2, 1, 3, 2, 2}), "indices in order");
    CHECK(pic.colors.size() == 4 && pic.colors[0].r == 0 && pic.colors[1].g == 9 && pic.colors[2].r == 0 && pic.colors[3].b == 3, "colors");
    // 255 colors fit beside index 0; 256 don't.
    std::vector<uint8_t> many(256 * 4);
    for (int i = 0; i < 256; i++) many[i * 4 + 1] = (uint8_t)i, many[i * 4 + 2] = 7;
    CHECK(ClipFromRGB(many.data(), 255, 1, 1024, pic) == kImageOK && pic.colors.size() == 256, "255 colors");
    CHECK(ClipFromRGB(many.data(), 256, 1, 1024, pic) == kImageTooManyColors, "256 colors");
    CHECK(ClipFromRGB(many.data(), 4097, 1, 1024, pic) == kImageTooLarge, "too wide");
}

/// Onion skins and grid colors, as the modern app's scene and shader make them.
static void TestView() {
    // Farthest first, red before and blue after, at half strength over the distance.
    std::vector<OnionSkin> s = OnionSkins(3, 8, 2, 1);
    CHECK(s.size() == 3 && s[0].frame == 1 && s[1].frame == 2 && s[2].frame == 4, "frames %d", (int)s.size());
    CHECK(s[0].alpha == 64 && s[1].alpha == 128 && s[2].alpha == 128, "alphas");
    CHECK(s[0].tint.r == 242 && s[1].tint.r == 242 && s[2].tint.b == 255 && s[2].tint.r == 51, "tints");
    CHECK(OnionSkins(0, 8, 1, 1).size() == 1 && OnionSkins(7, 8, 1, 1)[0].frame == 6, "the ends have one side");
    CHECK(OnionSkins(0, 1, 4, 4).empty() && OnionSkins(3, 8, 0, 0).empty(), "none");
    s = OnionSkins(4, 9, 9, 9);
    CHECK(s.size() == 8 && s[0].frame == 0 && s[0].alpha == 32 && s[7].frame == 5, "reach stops at 4");
    CHECK(OnionSkins(4, 9, 3, 3)[0].alpha == 43, "a third, rounded");

    // Mixing rounds to nearest, both ways.
    Color c = Mix({0, 255, 100}, {255, 0, 100}, 128);
    CHECK(c.r == 128 && c.g == 127 && c.b == 100, "half %d %d %d", c.r, c.g, c.b);
    c = Mix({10, 20, 30}, {200, 100, 0}, 0);
    CHECK(c.r == 10 && c.g == 20 && c.b == 30, "none");
    c = Mix({10, 20, 30}, {200, 100, 0}, 256);
    CHECK(c.r == 200 && c.g == 100 && c.b == 0, "all");
    // The shader's numbers: 0.6 of the tint, then the skin's alpha; 0.28 gray; 0.75 blue.
    c = Ghost({255, 255, 255}, {0, 0, 0}, {0, {242, 64, 64}, 128});
    CHECK(c.r == 200 && c.g == 147 && c.b == 147, "ghost %d %d %d", c.r, c.g, c.b);
    c = PixelLine({255, 255, 255});
    CHECK(c.r == 219, "pixel line %d", c.r);
    c = TileLine({0, 0, 0});
    CHECK(c.r == 29 && c.g == 105 && c.b == 191, "tile line %d %d %d", c.r, c.g, c.b);
}

void RunEditorTests() {
    TestView();
    TestClipboard();
    TestClipData();
    TestShapes();
    TestSelection();
    TestPaletteChoices();
    TestPixelAt();
    TestStructureMatchesSwift("structure.txt");
    TestStructureMatchesSwift("palette.txt");
    TestStructureMatchesSwift("canvas.txt");
    TestStructureMatchesSwift("replace.txt");
    TestStructureSelection();
    TestStrokesMatchTheWholeStrokeRule();
    TestUndoRestoresExactly();
    TestRules();
    TestHistoryLimit();
}
