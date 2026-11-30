#include "DocWindow.h"
#include <string.h>
#include "../Compat/Accessors.h"
#include "../Core/IMJ.h"
#include "Files.h"

using namespace immij;

constexpr short kCaption = 16, kGrowBox = 15, kChecker = 8;
// The sidebar: tools in a row, the two colors, the brush size, then the palette.
constexpr short kSidebar = 112, kToolSize = 24, kToolsTop = 8, kWellsTop = 42, kWellSize = 22;
constexpr short kBrushTop = 90, kSwatch = 12, kSwatchColumns = 8, kPaletteTop = 116, kInset = 8;
// The layers panel on the right and the timeline along the bottom, as in the modern app.
constexpr short kLayers = 160, kLayerRow = 24, kLayersTop = 24, kPanelButtons = 24, kThumb = 18;
constexpr short kTimeline = 80, kCell = 44, kCellThumb = 34, kControls = 26;
enum { kRenameDialog = 131, kDurationDialog = 132 };

// Small buttons for the panels, 12 × 12.
enum Glyph { kAddGlyph, kDuplicateGlyph, kMergeGlyph, kDeleteGlyph, kPreviousGlyph, kPlayGlyph, kStopGlyph, kNextGlyph, kEyeGlyph, kLockGlyph, kGlyphCount };
static const char *const kGlyphs[kGlyphCount][12] = {
    {"............", ".....##.....", ".....##.....", ".....##.....", ".....##.....", ".##########.", ".##########.", ".....##.....", ".....##.....", ".....##.....", ".....##.....", "............"},
    {"............", "#######.....", "#.....#.....", "#.....#.....", "#...#######.", "#...#.....#.", "#...#.....#.", "#####.....#.", "....#.....#.", "....#.....#.", "....#######.", "............"},
    {"............", ".....##.....", ".....##.....", ".....##.....", ".....##.....", "..########..", "...######...", "....####....", ".....##.....", "............", ".##########.", "............"},
    {"....####....", ".##########.", "............", "..########..", "..#.#..#.#..", "..#.#..#.#..", "..#.#..#.#..", "..#.#..#.#..", "..#.#..#.#..", "..#.#..#.#..", "..########..", "............"},
    {"............", ".##.....##..", ".##....###..", ".##...####..", ".##..#####..", ".##.######..", ".##.######..", ".##..#####..", ".##...####..", ".##....###..", ".##.....##..", "............"},
    {"............", "..#.........", "..##........", "..###.......", "..####......", "..#####.....", "..#####.....", "..####......", "..###.......", "..##........", "..#.........", "............"},
    {"............", "............", "..########..", "..########..", "..########..", "..########..", "..########..", "..########..", "..########..", "..########..", "............", "............"},
    {"............", "..##.....##.", "..###....##.", "..####...##.", "..#####..##.", "..######.##.", "..######.##.", "..#####..##.", "..####...##.", "..###....##.", "..##.....##.", "............"},
    {"............", "............", "....####....", "..##....##..", ".#...##...#.", "#...####...#", "#...####...#", ".#...##...#.", "..##....##..", "....####....", "............", "............"},
    {"............", "....####....", "...#....#...", "...#....#...", "...#....#...", "..########..", "..########..", "..###..###..", "..###..###..", "..########..", "..########..", "............"},
};
static const int kZooms[] = {1, 2, 3, 4, 6, 8, 12, 16, 24, 32};
constexpr int kZoomCount = sizeof kZooms / sizeof kZooms[0];
enum { kSaveChangesAlert = 130, kSaveButton = 1, kCancelButton = 2, kDontSaveButton = 3 };

// Tool icons, 16 × 16, one bit each: drawn as the 1997 version would have, pixel by pixel.
static const char *const kIcons[kToolCount][16] = {
    {"............##..", "...........#..#.", "..........#..#..", ".........#..#...", "........#..#....", ".......#..#.....",
     "......#..#......", ".....#..#.......", "....#..#........", "...##.#.........", "...#.#..........", "..#.#...........",
     "..##............", ".#..............", "................", "................"},
    {"................", "................", "......#######...", ".....#.....##...", "....#.....#.#...", "...#.....#..#...",
     "..#.....#..#....", ".#######..#.....", ".#.....#.#......", ".#.....##.......", ".#######........", "................",
     "................", "................", "................", "................"},
    {"................", ".....##.........", "....#..#........", "....#..##.......", "...#..#..#......", "..#..#....#.....",
     ".#..#......#....", ".#.#........#...", "..#........#.#..", "...#......#..#..", "....#....#...#..", ".....#..#....##.",
     "......##.....##.", ".............#..", "................", "................"},
    {"............##..", "...........####.", "..........#####.", "........#.####..", ".........###....", "........#.#.....",
     ".......#.#......", "......#.#.......", ".....#.#........", "....#.#.........", "...#.#..........", "..#.#...........",
     "..##............", ".#..............", "................", "................"},
};
static const char kToolKeys[kToolCount] = {'b', 'e', 'g', 'i'};

DocWindow *DocWindow::windows = nullptr;

DocWindow *DocWindow::From(WindowRef w) {
    for (DocWindow *d = windows; d; d = d->next)
        if (d->window == w) return d;
    return nullptr;
}

void DocWindow::Update(WindowRef w) {
    BeginUpdate(w);
    if (DocWindow *d = From(w)) d->Draw();
    EndUpdate(w);
}

DocWindow *DocWindow::Front() { return From(FrontWindow()); }

static bool SameFile(const FSSpec &a, const FSSpec &b) {
    return a.vRefNum == b.vRefNum && a.parID == b.parID && EqualString(a.name, b.name, false, true);
}

static const char *Advice(IMJResult r) {
    switch (r) {
    case kIMJNotIMJ: return "It isn't an Immij document.";
    case kIMJNewer: return "It was made by a newer version of Immij.";
    case kIMJTooLarge: return "There isn't enough memory. Try giving Immij more in the Finder's Get Info window.";
    default: return "The file is damaged.";
    }
}

static int PaletteRows(int colors) { return (colors + kSwatchColumns - 1) / kSwatchColumns; }

DocWindow *DocWindow::Open(const FSSpec &spec) {
    for (DocWindow *d = windows; d; d = d->next) {
        if (SameFile(d->file, spec)) {
            SelectWindow(d->window);
            return d;
        }
    }
    Str255 problem;
    SetPString(problem, "\"");
    AppendPString(problem, spec.name);
    AppendPString(problem, "\" couldn't be opened.");
    char text[256];
    memcpy(text, problem + 1, problem[0]);
    text[problem[0]] = 0;

    Bytes bytes;
    OSErr err = ReadWholeFile(spec, bytes);
    if (err) {
        ShowError(text, err == memFullErr ? Advice(kIMJTooLarge) : "The file couldn't be read.");
        return nullptr;
    }
#if TARGET_API_MAC_CARBON
    uint32_t limit = 256u << 20;
#else
    // What's left once this file is in memory, with room to spare for drawing and undo.
    uint32_t limit = (uint32_t)MaxBlock() / 3;
#endif
    Document doc;
    IMJResult r = ReadIMJ(bytes.data(), bytes.size(), doc, limit);
    bytes = Bytes();
    if (r != kIMJOK) {
        ShowError(text, Advice(r));
        return nullptr;
    }
    DocWindow *d = new DocWindow;
    d->file = spec;
    d->editor = new Editor(static_cast<Document &&>(doc));
    const Document &sprite = d->editor->doc;
    d->flat.resize((size_t)sprite.width * sprite.height);
    if (!d->MakeColorTable()) {
        delete d;
        ShowError(text, Advice(kIMJTooLarge));
        return nullptr;
    }

    // The largest zoom at which the whole sprite fits on the screen beside the sidebar.
    BitMap screen;
    GetQDGlobalsScreenBits(&screen);
    int room = screen.bounds.right - screen.bounds.left - 64 - kSidebar - kLayers,
        roomDown = screen.bounds.bottom - screen.bounds.top - GetMBarHeight() - 80 - kCaption - kTimeline;
    for (int i = kZoomCount - 1; i >= 0; i--) {
        d->zoom = kZooms[i];
        if (sprite.width * d->zoom <= room && sprite.height * d->zoom <= roomDown) break;
    }
    int width = sprite.width * d->zoom + 32 + kSidebar + kLayers, height = sprite.height * d->zoom + 32 + kCaption + kTimeline;
    int sidebarHeight = kPaletteTop + PaletteRows((int)sprite.colors.size()) * kSwatch + kInset + kCaption;
    if (width < 240 + kSidebar + kLayers) width = 240 + kSidebar + kLayers;
    if (height < sidebarHeight) height = sidebarHeight;
    if (width > room + kSidebar + kLayers) width = room + kSidebar + kLayers;
    if (height > roomDown + kCaption + kTimeline) height = roomDown + kCaption + kTimeline;
    Rect bounds;
    // Stagger new windows so each is seen.
    int count = 0;
    for (DocWindow *w = windows; w; w = w->next) count++;
    short left = 12 + 20 * (count % 8), top = GetMBarHeight() + 28 + 20 * (count % 8);
    SetRect(&bounds, left, top, left + width, top + height);
    d->window = NewCWindow(NULL, &bounds, spec.name, false, zoomDocProc, (WindowRef)-1, true, 0);
    if (!d->window) {
        delete d;
        ShowError(text, Advice(kIMJTooLarge));
        return nullptr;
    }
    d->next = windows;
    windows = d;
    d->SetFrame(0);
    ShowWindow(d->window);
    return d;
}

DocWindow::~DocWindow() {
    if (view) DisposeGWorld(view);
    if (thumb) DisposeGWorld(thumb);
    if (colors) DisposeHandle((Handle)colors);
    if (window) DisposeWindow(window);
    delete editor;
}

bool DocWindow::Close() {
    if (HasChanges()) {
        SelectWindow(window);
        Str255 name;
        memcpy(name, file.name, file.name[0] + 1);
        ParamText(name, "\p", "\p", "\p");
        InitCursor();
        short hit = CautionAlert(kSaveChangesAlert, AlertFilter(kCancelButton, kDontSaveButton));
        if (hit == kCancelButton) return false;
        if (hit == kSaveButton && !Save(false)) return false;
    }
    for (DocWindow **p = &windows; *p; p = &(*p)->next) {
        if (*p == this) {
            *p = next;
            break;
        }
    }
    delete this;
    return true;
}

/// The palette as a QuickDraw color table, so pixels stay indices all the way to the screen,
/// plus two shades for the checkerboard that shows where index 0 is see-through.
bool DocWindow::MakeColorTable() {
    const Document &doc = editor->doc;
    int n = (int)doc.colors.size();
    checker[0] = n < 256 ? n : 0;
    checker[1] = n + 1 < 256 ? n + 1 : checker[0];
    int size = checker[1] + 1 > n ? checker[1] + 1 : n;
    colors = (CTabHandle)NewHandleClear(sizeof(ColorTable) + (size - 1) * sizeof(ColorSpec));
    if (!colors) return false;
    (**colors).ctSeed = GetCTSeed();
    (**colors).ctFlags = 0;
    (**colors).ctSize = size - 1;
    for (int i = 0; i < size; i++) {
        ColorSpec &c = (**colors).ctTable[i];
        c.value = i;
        if (i < n && !(i == checker[0] && doc.isIndexZeroTransparent)) {
            c.rgb.red = doc.colors[i].r * 257;
            c.rgb.green = doc.colors[i].g * 257;
            c.rgb.blue = doc.colors[i].b * 257;
        } else {
            unsigned short shade = i == checker[1] && checker[1] != checker[0] ? 0xCCCC : 0xFFFF;
            c.rgb.red = c.rgb.green = c.rgb.blue = shade;
        }
    }
    return true;
}

Rect DocWindow::CanvasArea() const {
    Rect r;
    GetWindowPortBounds(window, &r);
    r.left += kSidebar + 1;
    r.right -= kLayers + 1;
    r.bottom -= kCaption + kTimeline + 1;
    return r;
}

Rect DocWindow::LayersPanel() const {
    Rect r;
    GetWindowPortBounds(window, &r);
    r.left = r.right - kLayers;
    r.bottom -= kCaption;
    return r;
}

Rect DocWindow::Timeline() const {
    Rect r;
    GetWindowPortBounds(window, &r);
    r.left += kSidebar + 1;
    r.right -= kLayers + 1;
    r.bottom -= kCaption;
    r.top = r.bottom - kTimeline;
    return r;
}

/// The whole sprite at the current zoom, centered; it may be larger than the window.
Rect DocWindow::CanvasRect() const {
    Rect area = CanvasArea(), r;
    int w = editor->doc.width * zoom, h = editor->doc.height * zoom;
    short left = area.left + (area.right - area.left - w) / 2, top = area.top + (area.bottom - area.top - h) / 2;
    SetRect(&r, left, top, left + w, top + h);
    return r;
}

/// Rounds down, so points left of or above the sprite get negative pixels, not pixel 0.
static int FloorDiv(int a, int b) { return a >= 0 ? a / b : -((-a + b - 1) / b); }

PixelPoint DocWindow::PixelAt(Point p) const {
    Rect canvas = CanvasRect();
    return {FloorDiv(p.h - canvas.left, zoom), FloorDiv(p.v - canvas.top, zoom)};
}

bool DocWindow::IsOverCanvas(Point where) {
    SetPortWindowPort(window);
    GlobalToLocal(&where);
    Rect area = CanvasArea();
    return PtInRect(where, &area);
}

void DocWindow::SetFrame(int f) {
    editor->frame = f;
    editor->doc.Flatten(f, flat.data());
    nextTick = TickCount() + editor->doc.frames[f].ticks;
    SetPortWindowPort(window);
    DrawCanvas(nullptr);
    DrawTimeline();
    DrawCaption();
}

void DocWindow::Changed() {
    playing = playing && editor->doc.frames.size() > 1;
    message = editor->refusal;
    SetFrame(editor->frame);
    SetPortWindowPort(window);
    DrawLayers();
}

void DocWindow::TogglePlaying() {
    playing = !playing && editor->doc.frames.size() > 1;
    if (playing) nextTick = TickCount() + editor->doc.frames[editor->frame].ticks;
    SetPortWindowPort(window);
    DrawTimeline();
    DrawCaption();
}

UInt32 DocWindow::SleepTicks() {
    UInt32 now = TickCount(), sleep = 60;
    for (DocWindow *d = windows; d; d = d->next)
        if (d->playing) sleep = d->nextTick <= now ? 0 : d->nextTick - now < sleep ? d->nextTick - now : sleep;
    return sleep;
}

void DocWindow::Tick() {
    UInt32 now = TickCount();
    for (DocWindow *d = windows; d; d = d->next)
        if (d->playing && now >= d->nextTick) d->Step(1), d->DrawLayers();
}

void DocWindow::ZoomBy(int direction) {
    int i = 0;
    while (i < kZoomCount - 1 && kZooms[i] < zoom) i++;
    i += direction;
    if (i < 0 || i >= kZoomCount) return;
    zoom = kZooms[i];
    Resized();
}

void DocWindow::Resized() {
    SetPortWindowPort(window);
    Rect r;
    GetWindowPortBounds(window, &r);
    InvalWindowRect(window, &r);
}

void DocWindow::Activate(bool) {
    SetPortWindowPort(window);
    DrawCaption();
}

void DocWindow::Say(const char *text) {
    message = text;
    if (text) SysBeep(10);
    DrawCaption();
}

void DocWindow::SetTool(Tool t) {
    editor->tool = t;
    SetPortWindowPort(window);
    DrawSidebar();
}

void DocWindow::SetLayer(int l) {
    editor->layer = l;
    message = nullptr;
    SetPortWindowPort(window);
    DrawLayers();
    DrawCaption();
}

void DocWindow::Undo(bool redo) {
    int frame = editor->frame;
    size_t layers = editor->doc.layers.size(), frames = editor->doc.frames.size();
    PixelRect r = redo ? editor->Redo() : editor->Undo();
    playing = false;
    SetPortWindowPort(window);
    bool small = r.width < editor->doc.width || r.height < editor->doc.height;
    if (editor->frame == frame && small && layers == editor->doc.layers.size() && frames == editor->doc.frames.size()) {
        editor->doc.Flatten(frame, flat.data(), r.x, r.y, r.maxX(), r.maxY());
        DrawCanvas(&r);
        DrawTimeline();
        DrawLayers();
        DrawCaption();
    } else {
        Changed();
    }
}

/// Fills `view`, the visible part of the canvas at screen size, for the screen rectangle
/// `screen` within it: each sprite pixel becomes a zoom × zoom square, and see-through pixels
/// become the checkerboard.
void DocWindow::Compose(const Rect &screen, const Rect &visible, const Rect &canvas) {
    int w = visible.right - visible.left, h = visible.bottom - visible.top;
    Rect bounds;
    SetRect(&bounds, 0, 0, w, h);
    if (view) {
        Rect old = (**GetGWorldPixMap(view)).bounds;
        if (old.right - old.left != w || old.bottom - old.top != h) {
            DisposeGWorld(view);
            view = nullptr;
        }
    }
    if (!view && NewGWorld(&view, 8, &bounds, colors, NULL, 0) != noErr) {
        view = nullptr;
        return;
    }
    PixMapHandle pm = GetGWorldPixMap(view);
    if (!LockPixels(pm)) return;
    uint8_t *base = (uint8_t *)GetPixBaseAddr(pm);
    long rowBytes = (**pm).rowBytes & 0x3FFF;
    const Document &doc = editor->doc;
    bool see = doc.isIndexZeroTransparent;
    int px = screen.left - canvas.left;  // where the row starts within the enlarged sprite
    for (int sy = screen.top; sy < screen.bottom; sy++) {
        int py = sy - canvas.top;
        const uint8_t *src = flat.data() + (size_t)(py / zoom) * doc.width;
        uint8_t *out = base + (sy - visible.top) * rowBytes + (screen.left - visible.left);
        int x = px / zoom, sub = px % zoom, band = py / kChecker;
        for (int sx = 0; sx < screen.right - screen.left; sx++) {
            uint8_t v = src[x];
            out[sx] = v || !see ? v : checker[((px + sx) / kChecker + band) & 1];
            if (++sub == zoom) sub = 0, x++;
        }
    }
    UnlockPixels(pm);
}

/// The canvas, or only the part showing some sprite pixels.
void DocWindow::DrawCanvas(const PixelRect *only) {
    SetPortWindowPort(window);
    Rect area = CanvasArea(), canvas = CanvasRect(), visible, screen;
    SectRect(&area, &canvas, &visible);
    RGBColor black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    if (!only) {
        // The desk around the canvas, drawn in bands so the canvas itself never flickers.
        RGBColor desk = {0xB8B8, 0xB8B8, 0xB8B8};
        RGBBackColor(&desk);
        Rect band;
        SetRect(&band, area.left, area.top, area.right, visible.top);
        EraseRect(&band);
        SetRect(&band, area.left, visible.bottom, area.right, area.bottom);
        EraseRect(&band);
        SetRect(&band, area.left, visible.top, visible.left, visible.bottom);
        EraseRect(&band);
        SetRect(&band, visible.right, visible.top, area.right, visible.bottom);
        EraseRect(&band);
        screen = visible;
    } else {
        Rect pixels;
        SetRect(&pixels, canvas.left + only->x * zoom, canvas.top + only->y * zoom, canvas.left + only->maxX() * zoom,
                canvas.top + only->maxY() * zoom);
        SectRect(&pixels, &visible, &screen);
    }
    if (!EmptyRect(&screen)) {
        Compose(screen, visible, canvas);
        // CopyBits colorizes with the pen colors unless they're black on white.
        RGBForeColor(&black);
        RGBBackColor(&white);
        PixMapHandle pm = view ? GetGWorldPixMap(view) : NULL;
        if (pm && LockPixels(pm)) {
            Rect source = screen;
            OffsetRect(&source, -visible.left, -visible.top);
            CopyBits(GetPortBitMapForCopyBits((CGrafPtr)view), GetPortBitMapForCopyBits(GetWindowPort(window)), &source, &screen, srcCopy, NULL);
            UnlockPixels(pm);
        }
    }
    RGBForeColor(&black);
    RGBBackColor(&white);
}

static void ToolRect(int t, Rect &r) {
    short left = kInset + t * kToolSize;
    SetRect(&r, left, kToolsTop, left + kToolSize, kToolsTop + kToolSize);
}

static void SwatchRect(int i, Rect &r) {
    short left = kInset + (i % kSwatchColumns) * kSwatch, top = kPaletteTop + (i / kSwatchColumns) * kSwatch;
    SetRect(&r, left, top, left + kSwatch, top + kSwatch);
}

static void BrushButton(int direction, Rect &r) {
    short left = direction < 0 ? kSidebar - kInset - 2 * 16 - 2 : kSidebar - kInset - 16;
    SetRect(&r, left, kBrushTop, left + 16, kBrushTop + 16);
}

static void SetColor(const Color &c) {
    RGBColor rgb = {(unsigned short)(c.r * 257), (unsigned short)(c.g * 257), (unsigned short)(c.b * 257)};
    RGBForeColor(&rgb);
}

/// A color well; index 0 shows as the checkerboard's see-through when it is.
static void DrawWell(const Document &doc, int index, const Rect &r) {
    RGBColor black = {0, 0, 0};
    Rect inner = r;
    InsetRect(&inner, 1, 1);
    if (index == 0 && doc.isIndexZeroTransparent) {
        RGBColor light = {0xFFFF, 0xFFFF, 0xFFFF}, dark = {0xCCCC, 0xCCCC, 0xCCCC};
        RGBForeColor(&light);
        PaintRect(&inner);
        RGBForeColor(&dark);
        Rect q;
        short mx = (inner.left + inner.right) / 2, my = (inner.top + inner.bottom) / 2;
        SetRect(&q, inner.left, inner.top, mx, my);
        PaintRect(&q);
        SetRect(&q, mx, my, inner.right, inner.bottom);
        PaintRect(&q);
    } else {
        SetColor(doc.colors[index]);
        PaintRect(&inner);
    }
    RGBForeColor(&black);
    FrameRect(&r);
}

void DocWindow::DrawSidebar() {
    SetPortWindowPort(window);
    const Document &doc = editor->doc;
    Rect bounds, side;
    GetWindowPortBounds(window, &bounds);
    SetRect(&side, bounds.left, bounds.top, bounds.left + kSidebar, bounds.bottom - kCaption);
    RGBColor face = {0xDDDD, 0xDDDD, 0xDDDD}, black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    RGBBackColor(&face);
    EraseRect(&side);
    RGBForeColor(&black);
    MoveTo(side.right, side.top);
    LineTo(side.right, side.bottom);

    // Tools: the chosen one is drawn pressed in.
    for (int t = 0; t < kToolCount; t++) {
        Rect r;
        ToolRect(t, r);
        uint16_t rows[16];
        for (int y = 0; y < 16; y++) {
            rows[y] = 0;
            for (int x = 0; x < 16; x++)
                if (kIcons[t][y][x] == '#') rows[y] |= 0x8000 >> x;
        }
        BitMap icon;
        icon.baseAddr = (Ptr)rows;
        icon.rowBytes = 2;
        SetRect(&icon.bounds, 0, 0, 16, 16);
        bool chosen = editor->tool == t;
        RGBBackColor(chosen ? &black : &white);
        EraseRect(&r);
        RGBForeColor(chosen ? &white : &black);
        RGBBackColor(chosen ? &black : &white);
        Rect at;
        SetRect(&at, r.left + 4, r.top + 4, r.left + 20, r.top + 20);
        // A one-bit image draws in the pen colors, so it inverts with them.
        CopyBits(&icon, GetPortBitMapForCopyBits(GetWindowPort(window)), &icon.bounds, &at, srcCopy, NULL);
        RGBForeColor(&black);
        RGBBackColor(&face);
        FrameRect(&r);
    }

    // The drawing color in front, the secondary color behind it, as paint programs show them.
    Rect fg, bg;
    SetRect(&bg, kInset + 12, kWellsTop + 12, kInset + 12 + kWellSize, kWellsTop + 12 + kWellSize);
    SetRect(&fg, kInset, kWellsTop, kInset + kWellSize, kWellsTop + kWellSize);
    DrawWell(doc, editor->background, bg);
    DrawWell(doc, editor->foreground, fg);
    RGBBackColor(&face);

    // The brush size, with smaller and larger buttons.
    TextFont(kFontIDGeneva);
    TextSize(9);
    Str255 text;
    SetPString(text, "Brush ");
    AppendNumber(text, editor->brush);
    MoveTo(kInset, kBrushTop + 12);
    DrawString(text);
    for (int direction : {-1, 1}) {
        Rect r;
        BrushButton(direction, r);
        RGBBackColor(&white);
        EraseRect(&r);
        FrameRect(&r);
        MoveTo(r.left + 5, r.top + 12);
        DrawChar(direction < 0 ? '-' : '+');
    }
    RGBBackColor(&face);

    // The palette, with the two chosen colors marked.
    for (int i = 0; i < (int)doc.colors.size(); i++) {
        Rect r;
        SwatchRect(i, r);
        DrawWell(doc, i, r);
    }
    for (int pass = 0; pass < 2; pass++) {
        int i = pass ? editor->foreground : editor->background;
        if (pass == 0 && i == editor->foreground) continue;
        Rect r;
        SwatchRect(i, r);
        InsetRect(&r, -1, -1);
        PenSize(2, 2);
        RGBForeColor(pass ? &black : &white);
        FrameRect(&r);
        PenNormal();
    }
    RGBForeColor(&black);
    RGBBackColor(&white);
}

void DocWindow::Draw() {
    SetPortWindowPort(window);
    DrawSidebar();
    DrawCanvas(nullptr);
    DrawLayers();
    DrawTimeline();
    DrawCaption();
}

static void DrawGlyph(Glyph g, short left, short top) {
    uint16_t rows[12];
    for (int y = 0; y < 12; y++) {
        rows[y] = 0;
        for (int x = 0; x < 12; x++)
            if (kGlyphs[g][y][x] == '#') rows[y] |= 0x8000 >> x;
    }
    BitMap bits;
    bits.baseAddr = (Ptr)rows;
    bits.rowBytes = 2;
    SetRect(&bits.bounds, 0, 0, 12, 12);
    Rect at;
    SetRect(&at, left, top, left + 12, top + 12);
    GrafPtr port;
    GetPort(&port);
    // A one-bit image draws in the pen colors; srcOr leaves what's behind it.
    CopyBits(&bits, GetPortBitMapForCopyBits((CGrafPtr)port), &bits.bounds, &at, srcOr, NULL);
}

/// A small push button with a glyph, dimmed when it can't be used.
static void DrawButton(const Rect &r, Glyph g, bool enabled) {
    RGBColor black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF}, dim = {0x9999, 0x9999, 0x9999};
    RGBBackColor(&white);
    EraseRect(&r);
    RGBForeColor(enabled ? &black : &dim);
    FrameRect(&r);
    DrawGlyph(g, r.left + (r.right - r.left - 12) / 2, r.top + (r.bottom - r.top - 12) / 2);
    RGBForeColor(&black);
}

/// The panel buttons, left to right.
static void PanelButton(const Rect &panel, int i, Rect &r) {
    short left = panel.left + 6 + i * 26, top = panel.bottom - kPanelButtons + 2;
    SetRect(&r, left, top, left + 22, top + 18);
}

static void FitName(const Bytes &name, short width, Str255 out) {
    out[0] = (unsigned char)(name.size() > 255 ? 255 : name.size());
    memcpy(out + 1, name.data(), out[0]);
    if (!out[0]) SetPString(out, "Untitled");
    if (StringWidth(out) <= width) return;
    while (out[0] > 1 && StringWidth(out) + CharWidth((char)0xC9) > width) out[0]--;
    out[++out[0]] = 0xC9;  // the ellipsis, in Mac OS Roman
}

/// A thumbnail of one layer, or of the whole frame (layer -1), fitted to `r` and sampled a
/// pixel at a time, so it costs the same however big the sprite is.
void DocWindow::DrawThumbnail(const Rect &r, int l, int f) {
    const Document &doc = editor->doc;
    int w = r.right - r.left, h = r.bottom - r.top;
    Rect bounds;
    SetRect(&bounds, 0, 0, w, h);
    if (thumb) {
        Rect old = (**GetGWorldPixMap(thumb)).bounds;
        if (old.right - old.left != w || old.bottom - old.top != h) DisposeGWorld(thumb), thumb = nullptr;
    }
    if (!thumb && NewGWorld(&thumb, 8, &bounds, colors, NULL, 0) != noErr) {
        thumb = nullptr;
        return;
    }
    PixMapHandle pm = GetGWorldPixMap(thumb);
    if (!LockPixels(pm)) return;
    uint8_t *base = (uint8_t *)GetPixBaseAddr(pm);
    long rowBytes = (**pm).rowBytes & 0x3FFF;
    // Fit the sprite, keeping its shape; the rest shows as see-through.
    int scaleW = doc.width * h > doc.height * w ? w : doc.width * h / doc.height, scaleH = doc.width * h > doc.height * w ? doc.height * w / doc.width : h;
    if (scaleW < 1) scaleW = 1;
    if (scaleH < 1) scaleH = 1;
    int ox = (w - scaleW) / 2, oy = (h - scaleH) / 2;
    uint8_t blank = doc.isIndexZeroTransparent ? checker[0] : 0;
    for (int y = 0; y < h; y++) {
        uint8_t *row = base + y * rowBytes;
        int sy = (y - oy) * doc.height / scaleH;
        for (int x = 0; x < w; x++) {
            int sx = (x - ox) * doc.width / scaleW;
            uint8_t v = 0;
            if (y >= oy && y < oy + scaleH && x >= ox && x < ox + scaleW) v = doc.PixelAt(l, f, sx, sy);
            row[x] = v || !doc.isIndexZeroTransparent ? v : blank;
        }
    }
    UnlockPixels(pm);
    RGBColor black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    RGBForeColor(&black);
    RGBBackColor(&white);
    if (LockPixels(pm)) {
        CopyBits(GetPortBitMapForCopyBits((CGrafPtr)thumb), GetPortBitMapForCopyBits(GetWindowPort(window)), &bounds, &r, srcCopy, NULL);
        UnlockPixels(pm);
    }
}

void DocWindow::DrawLayers() {
    SetPortWindowPort(window);
    const Document &doc = editor->doc;
    Rect panel = LayersPanel();
    RGBColor face = {0xDDDD, 0xDDDD, 0xDDDD}, black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF}, chosen = {0xCCCC, 0xCCCC, 0xFFFF},
             dim = {0x9999, 0x9999, 0x9999};
    RGBBackColor(&face);
    EraseRect(&panel);
    RGBForeColor(&black);
    MoveTo(panel.left - 1, panel.top);
    LineTo(panel.left - 1, panel.bottom);
    TextFont(kFontIDGeneva);
    TextSize(9);
    TextFace(bold);
    MoveTo(panel.left + 8, panel.top + 16);
    DrawString("\pLayers");
    TextFace(0);

    // Rows top layer first, scrolled so the chosen layer shows.
    int n = (int)doc.layers.size(), fit = (panel.bottom - kPanelButtons - panel.top - kLayersTop) / kLayerRow;
    int row = n - 1 - editor->layer;
    if (row < firstRow) firstRow = row;
    if (row >= firstRow + fit) firstRow = row - fit + 1;
    if (firstRow > n - fit) firstRow = n - fit > 0 ? n - fit : 0;
    Rect list;
    SetRect(&list, panel.left + 4, panel.top + kLayersTop, panel.right - 4, panel.top + kLayersTop + fit * kLayerRow);
    RGBBackColor(&white);
    EraseRect(&list);
    for (int i = firstRow; i < n && i < firstRow + fit; i++) {
        int l = n - 1 - i;
        const Layer &layer = doc.layers[l];
        Rect r;
        SetRect(&r, list.left, list.top + (i - firstRow) * kLayerRow, list.right, list.top + (i - firstRow + 1) * kLayerRow);
        RGBBackColor(l == editor->layer ? &chosen : &white);
        EraseRect(&r);
        RGBForeColor(layer.isVisible() ? &black : &dim);
        DrawGlyph(kEyeGlyph, r.left + 4, r.top + 6);
        Rect t;
        SetRect(&t, r.left + 22, r.top + 3, r.left + 22 + kThumb, r.top + 3 + kThumb);
        DrawThumbnail(t, l, editor->frame);
        RGBForeColor(&dim);
        InsetRect(&t, -1, -1);
        FrameRect(&t);
        RGBForeColor(layer.isVisible() ? &black : &dim);
        RGBBackColor(l == editor->layer ? &chosen : &white);
        Str255 name;
        FitName(layer.name, r.right - r.left - 22 - kThumb - 30 - (layer.isTiles() ? 30 : 0), name);
        MoveTo(r.left + 46, r.top + 15);
        DrawString(name);
        if (layer.isTiles()) DrawString("\p (tiles)");
        RGBForeColor(layer.flags & kLayerLocked ? &black : &face);
        DrawGlyph(kLockGlyph, r.right - 16, r.top + 6);
        RGBForeColor(&face);
        MoveTo(r.left, r.bottom - 1);
        LineTo(r.right - 1, r.bottom - 1);
    }
    RGBForeColor(&black);
    InsetRect(&list, -1, -1);
    FrameRect(&list);

    bool enabled[4] = {true, true, editor->CanMergeDown(), editor->CanDeleteLayer()};
    Glyph glyphs[4] = {kAddGlyph, kDuplicateGlyph, kMergeGlyph, kDeleteGlyph};
    for (int i = 0; i < 4; i++) {
        Rect b;
        PanelButton(panel, i, b);
        DrawButton(b, glyphs[i], enabled[i]);
    }
    RGBForeColor(&black);
    RGBBackColor(&white);
}

static void TimelineButton(const Rect &t, int i, Rect &r) {
    // Previous, play and next at the left; add, duplicate and delete at the right.
    short left = i < 3 ? t.left + 6 + i * 26 : t.right - 6 - (6 - i) * 26;
    SetRect(&r, left, t.top + 4, left + 22, t.top + 4 + 18);
}

static void DurationBox(const Rect &t, Rect &r) { SetRect(&r, t.left + 124, t.top + 4, t.left + 186, t.top + 22); }

void DocWindow::DrawTimeline() {
    SetPortWindowPort(window);
    const Document &doc = editor->doc;
    Rect t = Timeline();
    RGBColor face = {0xDDDD, 0xDDDD, 0xDDDD}, black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    RGBBackColor(&face);
    EraseRect(&t);
    RGBForeColor(&black);
    MoveTo(t.left, t.top - 1);
    LineTo(t.right, t.top - 1);
    TextFont(kFontIDGeneva);
    TextSize(9);

    Glyph glyphs[6] = {kPreviousGlyph, playing ? kStopGlyph : kPlayGlyph, kNextGlyph, kAddGlyph, kDuplicateGlyph, kDeleteGlyph};
    for (int i = 0; i < 6; i++) {
        Rect b;
        TimelineButton(t, i, b);
        DrawButton(b, glyphs[i], i != 5 || editor->CanDeleteFrame());
    }
    RGBBackColor(&face);
    Str255 text;
    SetPString(text, "");
    AppendNumber(text, editor->frame + 1);
    AppendPString(text, " of ");
    AppendNumber(text, (long)doc.frames.size());
    MoveTo(t.left + 86, t.top + 16);
    DrawString(text);
    // The duration, a button that asks for a new one.
    Rect box;
    DurationBox(t, box);
    RGBBackColor(&white);
    EraseRect(&box);
    FrameRect(&box);
    SetPString(text, "");
    AppendNumber(text, doc.frames[editor->frame].ms);
    AppendPString(text, " ms");
    MoveTo(box.left + 6, box.top + 12);
    DrawString(text);

    // The frames, scrolled so the chosen one shows.
    int n = (int)doc.frames.size(), fit = (t.right - t.left - 8) / kCell;
    if (fit < 1) fit = 1;
    if (editor->frame < firstFrame) firstFrame = editor->frame;
    if (editor->frame >= firstFrame + fit) firstFrame = editor->frame - fit + 1;
    if (firstFrame > n - fit) firstFrame = n - fit > 0 ? n - fit : 0;
    RGBBackColor(&face);
    for (int i = firstFrame; i < n && i < firstFrame + fit; i++) {
        Rect cell;
        short left = t.left + 6 + (i - firstFrame) * kCell;
        SetRect(&cell, left, t.top + kControls + 2, left + kCellThumb, t.top + kControls + 2 + kCellThumb);
        DrawThumbnail(cell, -1, i);
        RGBForeColor(&black);
        Rect frame = cell;
        InsetRect(&frame, i == editor->frame ? -3 : -1, i == editor->frame ? -3 : -1);
        PenSize(i == editor->frame ? 2 : 1, i == editor->frame ? 2 : 1);
        FrameRect(&frame);
        PenNormal();
        RGBBackColor(&face);
        SetPString(text, "");
        AppendNumber(text, i + 1);
        TextFace(i == editor->frame ? bold : 0);
        MoveTo((cell.left + cell.right - StringWidth(text)) / 2, cell.bottom + 12);
        DrawString(text);
        TextFace(0);
    }
    RGBForeColor(&black);
    RGBBackColor(&white);
}

int DocWindow::LayerRowAt(Point where) const {
    Rect panel = LayersPanel();
    int n = (int)editor->doc.layers.size(), fit = (panel.bottom - kPanelButtons - panel.top - kLayersTop) / kLayerRow;
    int i = (where.v - panel.top - kLayersTop) / kLayerRow;
    if (where.v < panel.top + kLayersTop || i >= fit || firstRow + i >= n) return -1;
    return n - 1 - (firstRow + i);
}

int DocWindow::FrameCellAt(Point where) const {
    Rect t = Timeline();
    if (where.v < t.top + kControls) return -1;
    int i = firstFrame + (where.h - t.left - 4) / kCell;
    return where.h < t.left + 4 || i >= (int)editor->doc.frames.size() ? -1 : i;
}

void DocWindow::LayersClick(Point where, UInt32 when) {
    Rect panel = LayersPanel();
    for (int i = 0; i < 4; i++) {
        Rect b;
        PanelButton(panel, i, b);
        if (!PtInRect(where, &b)) continue;
        if (i == 0) editor->AddLayer();
        else if (i == 1) editor->DuplicateLayer();
        else if (i == 2) editor->MergeDown();
        else editor->DeleteLayer();
        return Changed();
    }
    int l = LayerRowAt(where);
    if (l < 0) return;
    Rect row;
    int top = panel.top + kLayersTop + (editor->doc.layers.size() - 1 - l - firstRow) * kLayerRow;
    SetRect(&row, panel.left + 4, top, panel.right - 4, top + kLayerRow);
    // The eye and the lock toggle without choosing the layer.
    uint16_t flags = editor->doc.layers[l].flags;
    if (where.h < row.left + 20) {
        editor->SetLayerFlags(l, flags ^ kLayerVisible);
        return Changed();
    }
    if (where.h > row.right - 20) {
        editor->SetLayerFlags(l, flags ^ kLayerLocked);
        return Changed();
    }
    bool twice = l == lastRow && when - lastClick <= DoubleClickTicks();
    lastClick = when, lastRow = l;
    SetLayer(l);
    if (twice) return RenameLayer(l);

    // Dragging a row moves the layer, with a line showing where it'll go.
    int target = l;
    Point start = where;
    bool moving = false;
    Rect line = {0, 0, 0, 0};
    while (StillDown()) {
        Point now;
        GetMouse(&now);
        if (!moving && (now.v - start.v > 4 || start.v - now.v > 4)) moving = true;
        if (!moving) continue;
        int n = (int)editor->doc.layers.size();
        int slot = (now.v - panel.top - kLayersTop + kLayerRow / 2) / kLayerRow + firstRow;  // a gap between rows, from the top
        if (slot < 0) slot = 0;
        if (slot > n) slot = n;
        // The layer's index once it's in that gap.
        int to = n - slot - (n - 1 - l < slot ? 0 : 1);
        if (to < 0) to = 0;
        if (to > n - 1) to = n - 1;
        Rect next;
        short y = panel.top + kLayersTop + (slot - firstRow) * kLayerRow - 1;
        SetRect(&next, row.left, y, row.right, y + 2);
        if (!EqualRect(&next, &line)) {
            if (!EmptyRect(&line)) InvertRect(&line);
            line = next;
            InvertRect(&line);
        }
        target = to;
    }
    if (!EmptyRect(&line)) InvertRect(&line);
    if (moving && target != l) {
        editor->MoveLayer(l, target);
        Changed();
    }
}

void DocWindow::TimelineClick(Point where) {
    Rect t = Timeline();
    for (int i = 0; i < 6; i++) {
        Rect b;
        TimelineButton(t, i, b);
        if (!PtInRect(where, &b)) continue;
        if (i == 0) return Step(-1);
        if (i == 1) return TogglePlaying(), DrawTimeline();
        if (i == 2) return Step(1);
        if (i == 3) editor->AddFrame(false);
        else if (i == 4) editor->AddFrame(true);
        else editor->DeleteFrame();
        return Changed();
    }
    Rect box;
    DurationBox(t, box);
    if (PtInRect(where, &box)) return EditDuration();
    int f = FrameCellAt(where);
    if (f < 0) return;
    playing = false;
    SetFrame(f);
    DrawLayers();
    // Dragging a frame along the strip moves it.
    int target = f;
    Rect line = {0, 0, 0, 0};
    Point start = where;
    bool moving = false;
    while (StillDown()) {
        Point now;
        GetMouse(&now);
        if (!moving && (now.h - start.h > 4 || start.h - now.h > 4)) moving = true;
        if (!moving) continue;
        int n = (int)editor->doc.frames.size();
        int slot = (now.h - t.left - 4 + kCell / 2) / kCell + firstFrame;
        if (slot < 0) slot = 0;
        if (slot > n) slot = n;
        int to = slot > f ? slot - 1 : slot;
        Rect next;
        short x = t.left + 4 + (slot - firstFrame) * kCell - 2;
        SetRect(&next, x, t.top + kControls, x + 2, t.bottom - 2);
        if (!EqualRect(&next, &line)) {
            if (!EmptyRect(&line)) InvertRect(&line);
            line = next;
            InvertRect(&line);
        }
        target = to;
    }
    if (!EmptyRect(&line)) InvertRect(&line);
    if (moving && target != f) {
        editor->MoveFrame(f, target);
        Changed();
    }
}

void DocWindow::RenameLayer(int l) {
    Str255 name;
    const Bytes &now = editor->doc.layers[l].name;
    name[0] = (unsigned char)now.size();
    memcpy(name + 1, now.data(), name[0]);
    if (!AskText(kRenameDialog, name)) return;
    // Spaces at either end are dropped, and an empty name changes nothing, as in the modern app.
    int start = 1, end = name[0];
    while (start <= end && name[start] == ' ') start++;
    while (end >= start && name[end] == ' ') end--;
    editor->RenameLayer(l, Bytes(name + start, name + end + 1));
    Changed();
}

void DocWindow::EditDuration() {
    Str255 text;
    NumToString(editor->doc.frames[editor->frame].ms, text);
    bool all = false;
    if (!AskText(kDurationDialog, text, &all)) return;
    long ms = 0;
    bool digits = text[0] > 0;
    for (int i = 1; i <= text[0]; i++) digits = digits && text[i] >= '0' && text[i] <= '9';
    if (!digits) return Say("A duration is a number of milliseconds.");
    StringToNum(text, &ms);
    if (all) editor->SetDurationForAll((int)ms);
    else editor->SetDuration(editor->frame, (int)ms);
    Changed();
}

void DocWindow::DrawCaption() {
    Rect r;
    GetWindowPortBounds(window, &r);
    Rect caption = r;
    caption.top = r.bottom - kCaption;
    EraseRect(&caption);
    MoveTo(caption.left, caption.top);
    LineTo(caption.right, caption.top);

    const Document &doc = editor->doc;
    Str255 text;
    if (message) {
        SetPString(text, message);
    } else {
        SetPString(text, "");
        AppendNumber(text, doc.width);
        AppendPString(text, " x ");
        AppendNumber(text, doc.height);
        AppendPString(text, "    ");
        AppendNumber(text, zoom * 100);
        AppendPString(text, "%");
        if (playing) AppendPString(text, "    playing");
    }
    TextFont(kFontIDGeneva);
    TextSize(9);
    MoveTo(caption.left + 6, caption.bottom - 4);
    DrawString(text);

    // The grow box, without the scroll bar outlines DrawGrowIcon would draw beside it.
    RgnHandle clip = NewRgn();
    GetClip(clip);
    Rect box;
    SetRect(&box, r.right - kGrowBox, r.bottom - kGrowBox, r.right, r.bottom);
    ClipRect(&box);
    DrawGrowIcon(window);
    SetClip(clip);
    DisposeRgn(clip);
}

void DocWindow::Click(Point where, short modifiers, UInt32 when) {
    SetPortWindowPort(window);
    GlobalToLocal(&where);
    if (message) {
        message = nullptr;
        DrawCaption();
    }
    Rect area = CanvasArea(), layers = LayersPanel(), timeline = Timeline();
    if (PtInRect(where, &area)) Stroke(where, modifiers);
    else if (where.h < kSidebar) SidebarClick(where, modifiers);
    else if (PtInRect(where, &layers)) LayersClick(where, when);
    else if (PtInRect(where, &timeline)) TimelineClick(where);
}

/// Follows the mouse until it's released, drawing as it goes, the way classic apps did.
void DocWindow::Stroke(Point where, short modifiers) {
    playing = false;
    bool secondary = modifiers & ControlKey;  // the one-button Mac's right click
    // Before Down: the eyedropper picks as soon as it touches.
    int foreground = editor->foreground, background = editor->background;
    PixelRect r = editor->Down(PixelAt(where), secondary, modifiers & shiftKey, modifiers & optionKey);
    if (editor->refusal) {
        Say(editor->refusal);
        return;
    }
    auto show = [&](const PixelRect &r) {
        if (r.isEmpty()) return;
        editor->doc.Flatten(editor->frame, flat.data(), r.x, r.y, r.maxX(), r.maxY());
        DrawCanvas(&r);
    };
    show(r);
    if (editor->foreground != foreground || editor->background != background) {
        foreground = editor->foreground, background = editor->background;
        DrawSidebar();
    }
    PixelPoint last = PixelAt(where);
    while (StillDown() && editor->IsStroking()) {
        Point now;
        GetMouse(&now);
        PixelPoint p = PixelAt(now);
        if (p != last) {
            show(editor->Drag(p));
            last = p;
            if (editor->foreground != foreground || editor->background != background) {
                foreground = editor->foreground, background = editor->background;
                DrawSidebar();
            }
        }
    }
    PixelRect changed = editor->Up();
    show(changed);
    if (editor->foreground != foreground || editor->background != background) DrawSidebar();
    if (!changed.isEmpty()) {
        DrawLayers();
        DrawTimeline();
    }
    DrawCaption();
}

void DocWindow::SidebarClick(Point where, short modifiers) {
    for (int t = 0; t < kToolCount; t++) {
        Rect r;
        ToolRect(t, r);
        if (PtInRect(where, &r)) return SetTool((Tool)t);
    }
    Rect wells;
    SetRect(&wells, kInset, kWellsTop, kInset + 12 + kWellSize, kWellsTop + 12 + kWellSize);
    if (PtInRect(where, &wells)) {
        editor->SwapColors();
        return DrawSidebar();
    }
    for (int direction : {-1, 1}) {
        Rect r;
        BrushButton(direction, r);
        if (PtInRect(where, &r)) {
            editor->SetBrush(editor->brush + direction);
            return DrawSidebar();
        }
    }
    for (int i = 0; i < (int)editor->doc.colors.size(); i++) {
        Rect r;
        SwatchRect(i, r);
        if (!PtInRect(where, &r)) continue;
        // Control-click sets the secondary color; index 0 only ever goes there.
        if (modifiers & ControlKey) editor->background = i;
        else if (i != 0) editor->foreground = i;
        else editor->background = 0;
        return DrawSidebar();
    }
}

bool DocWindow::Key(char c) {
    for (int t = 0; t < kToolCount; t++) {
        if (c == kToolKeys[t] || c == kToolKeys[t] - 32) {
            SetTool((Tool)t);
            return true;
        }
    }
    switch (c) {
    case 'x': case 'X': editor->SwapColors(); SetPortWindowPort(window); DrawSidebar(); return true;
    case '[': editor->SetBrush(editor->brush - 1); SetPortWindowPort(window); DrawSidebar(); return true;
    case ']': editor->SetBrush(editor->brush + 1); SetPortWindowPort(window); DrawSidebar(); return true;
    case ',': case 0x1C: Step(-1); return true;  // and the left arrow
    case '.': case 0x1D: Step(1); return true;   // and the right arrow
    case ' ': case 0x0D: case 0x03: TogglePlaying(); return true;
    }
    return false;
}

bool DocWindow::Save(bool choosing) {
    FSSpec target = file;
    if (choosing && !ChooseFileToSave(file.name, &target)) return false;
    Bytes bytes = WriteIMJ(editor->doc);
    OSErr err = SaveWholeFile(target, bytes);
    if (err) {
        ShowError("The sprite couldn't be saved.", err == dskFulErr ? "The disk is full." : err == wPrErr || err == vLckdErr ? "The disk is locked." : "Try saving it somewhere else.");
        return false;
    }
    savedCount = editor->changeCount;
    if (choosing) {
        file = target;
        SetWTitle(window, file.name);
    }
    return true;
}
