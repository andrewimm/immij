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
    int room = screen.bounds.right - screen.bounds.left - 64 - kSidebar,
        roomDown = screen.bounds.bottom - screen.bounds.top - GetMBarHeight() - 80 - kCaption;
    for (int i = kZoomCount - 1; i >= 0; i--) {
        d->zoom = kZooms[i];
        if (sprite.width * d->zoom <= room && sprite.height * d->zoom <= roomDown) break;
    }
    int width = sprite.width * d->zoom + 32 + kSidebar, height = sprite.height * d->zoom + 32 + kCaption;
    int sidebarHeight = kPaletteTop + PaletteRows((int)sprite.colors.size()) * kSwatch + kInset + kCaption;
    if (width < 240 + kSidebar) width = 240 + kSidebar;
    if (height < sidebarHeight) height = sidebarHeight;
    if (width > room + kSidebar) width = room + kSidebar;
    if (height > roomDown + kCaption) height = roomDown + kCaption;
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
    r.bottom -= kCaption;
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
    DrawCaption();
}

void DocWindow::TogglePlaying() {
    playing = !playing && editor->doc.frames.size() > 1;
    if (playing) nextTick = TickCount() + editor->doc.frames[editor->frame].ticks;
    SetPortWindowPort(window);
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
        if (d->playing && now >= d->nextTick) d->Step(1);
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
    DrawCaption();
}

void DocWindow::Undo(bool redo) {
    int frame = editor->frame;
    PixelRect r = redo ? editor->Redo() : editor->Undo();
    playing = false;
    SetPortWindowPort(window);
    if (editor->frame != frame) {
        SetFrame(editor->frame);
    } else {
        editor->doc.Flatten(frame, flat.data(), r.x, r.y, r.maxX(), r.maxY());
        DrawCanvas(&r);
        DrawCaption();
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
    DrawCaption();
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
        AppendPString(text, "%    frame ");
        AppendNumber(text, editor->frame + 1);
        AppendPString(text, " of ");
        AppendNumber(text, (long)doc.frames.size());
        AppendPString(text, playing ? ", playing    " : "    ");
        AppendPString(text, doc.layers[editor->layer].name.empty() ? "" : "layer ");
        Str255 name;
        name[0] = (unsigned char)doc.layers[editor->layer].name.size();
        memcpy(name + 1, doc.layers[editor->layer].name.data(), name[0]);
        AppendPString(text, name);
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

void DocWindow::Click(Point where, short modifiers) {
    SetPortWindowPort(window);
    GlobalToLocal(&where);
    if (message) {
        message = nullptr;
        DrawCaption();
    }
    Rect area = CanvasArea();
    if (PtInRect(where, &area)) Stroke(where, modifiers);
    else if (where.h < kSidebar) SidebarClick(where, modifiers);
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
    show(editor->Up());
    if (editor->foreground != foreground || editor->background != background) DrawSidebar();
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
