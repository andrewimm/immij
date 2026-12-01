#include "DocWindow.h"
#include "../Core/Hot.h"
#include <string.h>
#include "../Compat/Accessors.h"
#include "../Core/IMJ.h"
#include "../Core/MacRoman.h"
#include <stdio.h>
#include "Library.h"
#include "Files.h"
#include "Clipboard.h"
#include "Preferences.h"
#include "ExportDialog.h"
#include "Preview.h"

using namespace immij;

constexpr short kCaption = 16, kGrowBox = 15, kChecker = 8;
// The sidebar: tools in a row, the two colors, the brush size, then the palette.
constexpr short kSidebar = 128, kToolSize = 24, kToolsTop = 8, kToolsPerRow = 4, kWellsTop = 90, kWellSize = 22;
constexpr short kBrushTop = 138, kOptionTop = 160, kSwatch = 12, kSwatchColumns = 8, kPaletteTop = 182, kInset = 8;
// The layers panel on the right and the timeline along the bottom, as in the modern app.
constexpr short kLayers = 160, kLayerRow = 24, kLayersTop = 24, kPanelButtons = 24, kThumb = 18;
constexpr short kMinTimeline = 300, kTimeline = 96, kCell = 44, kCellThumb = 34, kControls = 26, kBar = 16;
enum { kRenameDialog = 131, kDurationDialog = 132, kSaveToLibraryDialog = 136 };
enum { kScrollBarProc = 16 };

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
    {"................", ".............#..", "............#...", "...........#....", "..........#.....", ".........#......",
     "........#.......", ".......#........", "......#.........", ".....#..........", "....#...........", "...#............",
     "..#.............", ".#..............", "................", "................"},
    {"................", "................", "................", "..############..", "..#..........#..", "..#..........#..",
     "..#..........#..", "..#..........#..", "..#..........#..", "..#..........#..", "..#..........#..", "..#..........#..",
     "..############..", "................", "................", "................"},
    {"................", "................", "................", ".....######.....", "...##......##...", "..#..........#..",
     ".#............#.", ".#............#.", ".#............#.", ".#............#.", "..#..........#..", "...##......##...",
     ".....######.....", "................", "................", "................"},
    {"................", "................", "................", "...#.#.#.#.#.#..", "..#.............", ".............#..",
     "..#.............", ".............#..", "..#.............", ".............#..", "..#.............", ".............#..",
     "..#.#.#.#.#.#...", "................", "................", "................"},
    {"................", ".......#........", "......###.......", ".....#####......", ".......#........", "...#...#...#....",
     "..##...#...##...", ".#############..", "..##...#...##...", "...#...#...#....", ".......#........", ".....#####......",
     "......###.......", ".......#........", "................", "................"},
};
static const char kToolKeys[kToolCount] = {'b', 'e', 'g', 'i', 'l', 'u', 'o', 'm', 'v'};

DocWindow *DocWindow::windows = nullptr;
DocWindow *DocWindow::tracking = nullptr;

static void DrawButton(const Rect &r, Glyph g, bool enabled);
static void TimelineButton(const Rect &t, int i, Rect &r);

DocWindow *DocWindow::From(WindowRef w) {
    for (DocWindow *d = windows; d; d = d->next)
        if (d->window == w) return d;
    return nullptr;
}

void DocWindow::Update(WindowRef w) {
    if (Preview::Is(w)) return Preview::Update();
    BeginUpdate(w);
    if (DocWindow *d = From(w)) d->Draw();
    EndUpdate(w);
}

DocWindow *DocWindow::Front() {
    for (WindowRef w = FrontWindow(); w; w = NextWindow(w))
        if (DocWindow *d = From(w)) return WindowVisible(w) ? d : nullptr;
    return nullptr;
}

void DocWindow::SyncActivation(bool appActive) {
    DocWindow *front = appActive ? Front() : nullptr;
    for (DocWindow *d = windows; d; d = d->next) {
        bool should = d == front;
        if (d->active == should) continue;
        HiliteWindow(d->window, should);
        d->Activate(should);
    }
}

int DocWindow::PreviewFrame() const {
    int n = (int)editor->doc.frames.size();
    return playing && Preview::Shows(this) && playFrame < n ? playFrame : editor->frame;
}

void DocWindow::PreviewToggled() {
    playFrame = editor->frame;
    if (playing) nextTick = TickCount() + editor->doc.frames[editor->frame].ticks;
}

void DocWindow::MinimumSize(short *width, short *height) {
    *width = kMinTimeline + kSidebar + kLayers;
    *height = kPaletteTop + 4 * kSwatch + kPanelButtons + kCaption + 8;
}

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
        if (d->hasFile && SameFile(d->file, spec)) {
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
    return Show(static_cast<Document &&>(doc), &spec, spec.name, text);
}

DocWindow *DocWindow::New() {
    static int width = 32, height = 32, palette = 0;
    if (!AskNewSprite(width, height, palette)) return nullptr;
    immij::Palette chosen = PaletteChoice(palette);
#if !TARGET_API_MAC_CARBON
    // The flattened frame and the undo steps need room: a new sprite shouldn't start full.
    if ((long)width * height > MaxBlock() / 3) {
        ShowError("The sprite couldn't be created.", Advice(kIMJTooLarge));
        return nullptr;
    }
#endif
    // Untitled, then Untitled 2, 3 and so on, skipping names still in use.
    Str255 title;
    for (int n = 1;; n++) {
        SetPString(title, "Untitled");
        if (n > 1) AppendPString(title, " "), AppendNumber(title, n);
        bool taken = false;
        for (DocWindow *d = windows; d; d = d->next) taken = taken || (!d->hasFile && EqualString(d->file.name, title, false, true));
        if (!taken) break;
    }
    return Show(NewDocument(width, height, chosen), nullptr, title, "The sprite couldn't be created.");
}

DocWindow *DocWindow::Show(Document doc, const FSSpec *spec, ConstStr255Param title, const char *text) {
    DocWindow *d = new DocWindow;
    static unsigned long serials = 0;
    d->serial = ++serials;
    if (spec) {
        d->file = *spec;
    } else {
        memset(&d->file, 0, sizeof d->file);
        memcpy(d->file.name, title, title[0] + 1 > 64 ? 64 : title[0] + 1);
        d->hasFile = false;
    }
    d->editor = new Editor(static_cast<Document &&>(doc));
    const Document &sprite = d->editor->doc;
    d->flat.resize((size_t)sprite.width * sprite.height);
    if (!d->MakeColorTable()) {
        delete d;
        ShowError(text, Advice(kIMJTooLarge));
        return nullptr;
    }

    // Stagger new windows so each is seen.
    int count = 0;
    for (DocWindow *w = windows; w; w = w->next) count++;
    // The largest zoom at which the sprite and every panel fit where windows can go.
    Rect room = WindowArea();
    short left = room.left + 12 + 20 * (count % 8), top = room.top + 28 + 20 * (count % 8);
    int maxWidth = room.right - left - 8, maxHeight = room.bottom - top - 8;
    int chromeWidth = kSidebar + kLayers + 2 + kBar + 16, chromeHeight = kCaption + kTimeline + 1 + kBar + 16;
    d->zoom = 1;
    for (int i = kZoomCount - 1; i >= 0; i--) {
        d->zoom = kZooms[i];
        if (sprite.width * d->zoom + chromeWidth <= maxWidth && sprite.height * d->zoom + chromeHeight <= maxHeight) break;
    }
    short minWidth, minHeight;
    MinimumSize(&minWidth, &minHeight);
    int width = sprite.width * d->zoom + chromeWidth, height = sprite.height * d->zoom + chromeHeight;
    // Tall enough for the whole palette, if the screen is.
    int paletteHeight = kPaletteTop + PaletteRows((int)sprite.colors.size()) * kSwatch + kPanelButtons + kCaption + 4;
    if (height < paletteHeight) height = paletteHeight;
    if (width < minWidth) width = minWidth;
    if (height < minHeight) height = minHeight;
    if (width > maxWidth) width = maxWidth;
    if (height > maxHeight) height = maxHeight;
    Rect bounds;
    SetRect(&bounds, left, top, left + width, top + height);
    d->window = NewCWindow(NULL, &bounds, title, false, zoomDocProc, (WindowRef)-1, true, 0);
    if (!d->window) {
        delete d;
        ShowError(text, Advice(kIMJTooLarge));
        return nullptr;
    }
    d->next = windows;
    windows = d;
    d->MakeBars();
    d->Layout();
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

/// The canvas with its scroll bars.
Rect DocWindow::CanvasFrame() const {
    Rect r;
    GetWindowPortBounds(window, &r);
    r.left += kSidebar + 1;
    r.right -= kLayers + 1;
    r.bottom -= kCaption + kTimeline + 1;
    return r;
}

/// The canvas, inside its scroll bars.
Rect DocWindow::CanvasArea() const {
    Rect r = CanvasFrame();
    r.right -= kBar - 1;
    r.bottom -= kBar - 1;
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

/// The whole sprite at the current zoom: centered when it fits, scrolled when it doesn't.
Rect DocWindow::CanvasRect() const {
    Rect area = CanvasArea(), r;
    int w = editor->doc.width * zoom, h = editor->doc.height * zoom, aw = area.right - area.left, ah = area.bottom - area.top;
    long left = w <= aw ? area.left + (aw - w) / 2 : area.left - scrollX, top = h <= ah ? area.top + (ah - h) / 2 : area.top - scrollY;
    // QuickDraw coordinates are 16 bits: a huge sprite at a big zoom is clipped to them.
    long right = left + w, bottom = top + h;
    if (right > 32000) right = 32000;
    if (bottom > 32000) bottom = 32000;
    SetRect(&r, (short)left, (short)top, (short)right, (short)bottom);
    return r;
}

// Scroll bars.

void DocWindow::MakeBars() {
    Rect r = {0, 0, 16, 16};
    for (int b = 0; b < kBarCount; b++) bars[b] = NewControl(window, &r, "\p", true, 0, 0, 0, kScrollBarProc, b);
}

/// Rows, cells or swatch rows a bar's list shows at once.
int DocWindow::Fit(int bar) const {
    Rect panel = LayersPanel(), t = Timeline(), bounds;
    GetWindowPortBounds(window, &bounds);
    int fit = 1;
    if (bar == kLayersBar) fit = (panel.bottom - kPanelButtons - panel.top - kLayersTop) / kLayerRow;
    if (bar == kFramesBar) fit = (t.right - t.left - 8) / kCell;
    if (bar == kPaletteBar) fit = (bounds.bottom - kCaption - kPanelButtons - kPaletteTop) / kSwatch;
    return fit < 1 ? 1 : fit;
}

static void Place(ControlHandle c, short left, short top, short right, short bottom) {
    MoveControl(c, left, top);
    SizeControl(c, right - left, bottom - top);
}

static void SetRange(ControlHandle c, int max, int value) {
    if (max < 0) max = 0;
    SetControlMaximum(c, (short)max);
    SetControlValue(c, (short)(value < 0 ? 0 : value > max ? max : value));
}

void DocWindow::Layout() {
    SetPortWindowPort(window);
    const Document &doc = editor->doc;
    Rect frame = CanvasFrame(), area = CanvasArea(), panel = LayersPanel(), t = Timeline(), bounds;
    GetWindowPortBounds(window, &bounds);
    Place(bars[kCanvasV], frame.right - kBar + 1, frame.top - 1, frame.right + 1, frame.bottom - kBar + 2);
    Place(bars[kCanvasH], frame.left - 1, frame.bottom - kBar + 1, frame.right - kBar + 2, frame.bottom + 1);
    Place(bars[kLayersBar], panel.right - 4 - kBar, panel.top + kLayersTop - 1, panel.right - 4, panel.top + kLayersTop + Fit(kLayersBar) * kLayerRow + 1);
    Place(bars[kFramesBar], t.left - 1, t.bottom - kBar + 1, t.right + 1, t.bottom + 1);
    Place(bars[kPaletteBar], kSidebar - kInset - kBar + 4, kPaletteTop - 1, kSidebar - kInset + 4, kPaletteTop + Fit(kPaletteBar) * kSwatch + 1);

    // Canvas pixels per step, so the range fits in a control's 16 bits.
    int overW = doc.width * zoom - (area.right - area.left), overH = doc.height * zoom - (area.bottom - area.top);
    int most = overW > overH ? overW : overH;
    scrollUnit = most > 30000 ? most / 30000 + 1 : 1;
    if (scrollX > overW) scrollX = overW > 0 ? overW : 0;
    if (scrollY > overH) scrollY = overH > 0 ? overH : 0;
    SetRange(bars[kCanvasH], (overW + scrollUnit - 1) / scrollUnit, scrollX / scrollUnit);
    SetRange(bars[kCanvasV], (overH + scrollUnit - 1) / scrollUnit, scrollY / scrollUnit);
    SetRange(bars[kLayersBar], (int)doc.layers.size() - Fit(kLayersBar), firstRow);
    SetRange(bars[kFramesBar], (int)doc.frames.size() - Fit(kFramesBar), firstFrame);
    SetRange(bars[kPaletteBar], PaletteRows((int)doc.colors.size()) - Fit(kPaletteBar), firstSwatchRow);
    firstRow = GetControlValue(bars[kLayersBar]);
    firstFrame = GetControlValue(bars[kFramesBar]);
    firstSwatchRow = GetControlValue(bars[kPaletteBar]);
}

/// Scrolls to the chosen layer, frame and color, but only when the choice has changed, so a
/// list someone has scrolled stays where they put it.
void DocWindow::Reveal() {
    int n = (int)editor->doc.layers.size(), row = n - 1 - editor->layer, fit = Fit(kLayersBar);
    if (row != revealed[0]) {
        if (row < firstRow) firstRow = row;
        if (row >= firstRow + fit) firstRow = row - fit + 1;
        revealed[0] = row;
    }
    fit = Fit(kFramesBar);
    if (editor->frame != revealed[1]) {
        if (editor->frame < firstFrame) firstFrame = editor->frame;
        if (editor->frame >= firstFrame + fit) firstFrame = editor->frame - fit + 1;
        revealed[1] = editor->frame;
    }
    fit = Fit(kPaletteBar);
    int swatchRow = editor->foreground / kSwatchColumns;
    if (editor->foreground != revealed[2]) {
        if (swatchRow < firstSwatchRow) firstSwatchRow = swatchRow;
        if (swatchRow >= firstSwatchRow + fit) firstSwatchRow = swatchRow - fit + 1;
        revealed[2] = editor->foreground;
    }
    SetControlValue(bars[kLayersBar], (short)firstRow);
    SetControlValue(bars[kFramesBar], (short)firstFrame);
    SetControlValue(bars[kPaletteBar], (short)firstSwatchRow);
    firstRow = GetControlValue(bars[kLayersBar]);
    firstFrame = GetControlValue(bars[kFramesBar]);
    firstSwatchRow = GetControlValue(bars[kPaletteBar]);
}

void DocWindow::Scrolled(int bar) {
    SetPortWindowPort(window);
    int v = GetControlValue(bars[bar]);
    switch (bar) {
    case kCanvasH: scrollX = v * scrollUnit; DrawCanvas(nullptr); break;
    case kCanvasV: scrollY = v * scrollUnit; DrawCanvas(nullptr); break;
    case kLayersBar: firstRow = v; DrawLayers(); break;
    case kFramesBar: firstFrame = v; DrawTimeline(); break;
    case kPaletteBar: firstSwatchRow = v; DrawPalette(); break;
    }
    FlushWindow(window);
}

/// Arrows move a row (or 16 pixels); the track above or below moves a page.
void DocWindow::ScrollAction(ControlHandle c, short part) {
    DocWindow *d = this;
    int bar = 0;
    while (bar < kBarCount && d->bars[bar] != c) bar++;
    if (bar == kBarCount) return;
    Rect area = d->CanvasArea();
    int step = 1, page = d->Fit(bar) - 1;
    if (bar == kCanvasH || bar == kCanvasV) {
        step = (16 + d->scrollUnit - 1) / d->scrollUnit;
        page = ((bar == kCanvasH ? area.right - area.left : area.bottom - area.top) - 16) / d->scrollUnit;
    }
    if (page < 1) page = 1;
    int delta = part == inUpButton ? -step : part == inDownButton ? step : part == inPageUp ? -page : part == inPageDown ? page : 0;
    int value = GetControlValue(c) + delta, max = GetControlMaximum(c);
    SetControlValue(c, (short)(value < 0 ? 0 : value > max ? max : value));
    d->Scrolled(bar);
}

static pascal void ScrollActionProc(ControlHandle c, short part) {
    if (DocWindow::tracking) DocWindow::tracking->ScrollAction(c, part);
}

bool DocWindow::BarClick(Point where) {
    ControlHandle c = NULL;
    short part = FindControl(where, window, &c);
    if (!c || !part) return false;
    int bar = 0;
    while (bar < kBarCount && bars[bar] != c) bar++;
    if (bar == kBarCount) return false;
    tracking = this;
    if (part == inThumb) {
        TrackControl(c, where, NULL);
        Scrolled(bar);
    } else {
        static ControlActionUPP action = NewControlActionUPP(ScrollActionProc);
        TrackControl(c, where, action);
    }
    tracking = nullptr;
    return true;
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
    int was = editor->frame, first = firstFrame;
    editor->frame = f;
    Reveal();
    editor->doc.Flatten(f, flat.data());
    nextTick = TickCount() + editor->doc.frames[f].ticks;
    SetPortWindowPort(window);
    DrawCanvas(nullptr);
    // The strip redraws whole only when it has to scroll; otherwise two outlines change.
    if (firstFrame != first) DrawTimeline();
    else UpdateTimeline(was, f);
    UpdateLayerThumbnails();
    Preview::Changed(this);
}

void DocWindow::Changed() {
    playing = playing && editor->doc.frames.size() > 1;
    message = editor->refusal;
    // The palette may have changed: QuickDraw needs a new color table, and new offscreens with it.
    if (colors) DisposeHandle((Handle)colors), colors = nullptr;
    if (view) DisposeGWorld(view), view = nullptr;
    if (thumb) DisposeGWorld(thumb), thumb = nullptr;
    MakeColorTable();
    flat.resize((size_t)editor->doc.width * editor->doc.height);
    Layout();
    Reveal();
    SetFrame(editor->frame);
    SetPortWindowPort(window);
    DrawSidebar();
    DrawLayers();
    DrawTimeline();
    DrawCaption();
}

void DocWindow::TogglePlaying() {
    playing = !playing && editor->doc.frames.size() > 1;
    playFrame = editor->frame;
    if (playing) nextTick = TickCount() + editor->doc.frames[editor->frame].ticks;
    // Stopping puts the preview back on the canvas's frame.
    Preview::Changed(this);
    SetPortWindowPort(window);
    Rect b;
    TimelineButton(Timeline(), 1, b);
    DrawButton(b, playing ? kStopGlyph : kPlayGlyph, true);
    DrawCaption();
    // Onion skins hide while it plays.
    if (onion) DrawCanvas(nullptr);
}

UInt32 DocWindow::SleepTicks() {
    UInt32 now = TickCount(), sleep = 60;
    for (DocWindow *d = windows; d; d = d->next) {
        if (d->playing) sleep = d->nextTick <= now ? 0 : d->nextTick - now < sleep ? d->nextTick - now : sleep;
        if (d->editor->HasSelection() && sleep > 8) sleep = 8;
    }
    return sleep;
}

void DocWindow::Tick() {
    UInt32 now = TickCount();
    for (DocWindow *d = windows; d; d = d->next) {
        if (d->playing && now >= d->nextTick) {
            if (Preview::Shows(d)) {
                // The preview plays; the canvas stays where it is, to draw on.
                int n = (int)d->editor->doc.frames.size();
                d->playFrame = (d->playFrame + 1) % n;
                d->nextTick = now + d->editor->doc.frames[d->playFrame].ticks;
                Preview::Changed(d);
            } else {
                d->Step(1);
            }
        }
        // The front window's ants march every eighth of a second.
        if (d->editor->HasSelection() && d == Front() && now >= d->antsTick) {
            d->antsPhase = (d->antsPhase + 1) & 7;
            d->antsTick = now + 8;
            d->DrawMarquee();
            FlushWindow(d->window);
        }
    }
}

void DocWindow::ZoomBy(int direction) {
    int i = 0;
    while (i < kZoomCount - 1 && kZooms[i] < zoom) i++;
    i += direction;
    if (i >= 0 && i < kZoomCount) SetZoom(kZooms[i]);
}

void DocWindow::SetZoom(int z) {
    if (z == zoom) return;
    // Keep the middle of the view in the middle.
    Rect area = CanvasArea();
    int cx = scrollX + (area.right - area.left) / 2, cy = scrollY + (area.bottom - area.top) / 2;
    scrollX = cx * z / zoom - (area.right - area.left) / 2;
    scrollY = cy * z / zoom - (area.bottom - area.top) / 2;
    if (scrollX < 0) scrollX = 0;
    if (scrollY < 0) scrollY = 0;
    zoom = z;
    Resized();
}

void DocWindow::ZoomToFit() {
    // The largest zoom that shows the whole sprite; whole numbers only, so every pixel is the same
    // size, as the modern app does.
    Rect area = CanvasArea();
    int fit = 1;
    for (int i = 0; i < kZoomCount; i++)
        if (editor->doc.width * kZooms[i] <= area.right - area.left && editor->doc.height * kZooms[i] <= area.bottom - area.top) fit = kZooms[i];
    scrollX = scrollY = 0;
    if (fit == zoom) return Resized();
    zoom = fit;
    Resized();
}

void DocWindow::Resized() {
    SetPortWindowPort(window);
    Layout();
    Rect r;
    GetWindowPortBounds(window, &r);
    InvalWindowRect(window, &r);
}

void DocWindow::Activate(bool on) {
    active = on;
    SetPortWindowPort(window);
    for (ControlHandle c : bars) HiliteControl(c, on ? 0 : 255);
    DrawCaption();
}

void DocWindow::Say(const char *text, bool problem) {
    message = text;
    if (text && problem) SysBeep(10);
    DrawCaption();
}

void DocWindow::Export() {
    immij::ExportOptions o;
    o.frame = editor->frame;
    if (!AskExport(editor->doc, o)) return;
    const char *said = ExportFiles(editor->doc, o, file.name);
    SetPortWindowPort(window);
    if (said) Say(said, false);
}

void DocWindow::SetTool(Tool t) {
    editor->tool = t;
    SetPortWindowPort(window);
    DrawSidebar();
}

void DocWindow::SetLayer(int l) {
    bool tiles = IsTileLayer();
    editor->layer = l;
    message = nullptr;
    Reveal();
    SetPortWindowPort(window);
    DrawLayers();
    DrawCaption();
    // The stage grid follows the layer: tile edges or guides.
    if (tiles != IsTileLayer() && !hidesGrids) DrawCanvas(nullptr);
}

void DocWindow::Undo(bool redo) {
    int frame = editor->frame;
    size_t layers = editor->doc.layers.size(), frames = editor->doc.frames.size();
    PixelRect r = redo ? editor->Redo() : editor->Undo();
    // Undo stops playback on the canvas; in the Preview it plays on. Stopping brings back onion
    // skins, all over the canvas.
    bool stopped = playing && onion && !Preview::Shows(this);
    if (!Preview::Shows(this)) playing = false;
    SetPortWindowPort(window);
    bool small = !stopped && (r.width < editor->doc.width || r.height < editor->doc.height);
    if (editor->frame == frame && small && layers == editor->doc.layers.size() && frames == editor->doc.frames.size()) {
        editor->doc.Flatten(frame, flat.data(), r.x, r.y, r.maxX(), r.maxY());
        DrawCanvas(&r);
        Preview::Changed(this, &r);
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
IMMIJ_HOT void DocWindow::Compose(const Rect &screen, const Rect &visible, const Rect &canvas) {
    int w = visible.right - visible.left, h = visible.bottom - visible.top;
    // Onion skins and grids blend colors, which palette indices can't: then the view is 32-bit.
    bool rgb = HasOverlays();
    short depth = rgb ? 32 : 8;
    Rect bounds;
    SetRect(&bounds, 0, 0, w, h);
    if (view) {
        PixMapHandle pm = GetGWorldPixMap(view);
        Rect old = (**pm).bounds;
        if (old.right - old.left != w || old.bottom - old.top != h || (**pm).pixelSize != depth) {
            DisposeGWorld(view);
            view = nullptr;
        }
    }
    if (!view && NewGWorld(&view, depth, &bounds, rgb ? NULL : colors, NULL, 0) != noErr) {
        view = nullptr;
        return;
    }
    if (rgb) return ComposeRGB(screen, visible, canvas);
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

bool DocWindow::IsTileLayer() const { return editor->doc.layers[editor->layer].isTiles() && editor->doc.hasTiles(); }

/// The grid bit the stage grid means for the chosen layer.
static uint32_t StageGridBit(bool tiles) { return tiles ? immij::kGridStageTiles : immij::kGridStageGuides; }

bool DocWindow::ShowsStageGrid() const { return !hidesGrids && (Grids() & StageGridBit(IsTileLayer())); }
bool DocWindow::ShowsPixelGrid() const { return !hidesGrids && (Grids() & immij::kGridStagePixels); }

void DocWindow::StageGridSize(int &width, int &height) const {
    width = height = 0;
    if (!ShowsStageGrid()) return;
    if (IsTileLayer()) width = editor->doc.tileset.width, height = editor->doc.tileset.height;
    else width = height = guideSize;
}

bool DocWindow::HasOverlays() const {
    int w, h;
    StageGridSize(w, h);
    return w || (ShowsPixelGrid() && zoom >= immij::kPixelGridZoom) || (onion && !playing && editor->doc.frames.size() > 1);
}

void DocWindow::GridsChanged() {
    for (DocWindow *d = windows; d; d = d->next) {
        d->DrawCanvas(nullptr);
        FlushWindow(d->window);
    }
}

/// As the modern app's: asking for one grid while all are hidden means wanting to see it, and
/// only it.
static void ShowGrid(bool &hidden, uint32_t bit, bool on) {
    uint32_t grids = Grids();
    if (hidden) {
        hidden = false;
        grids = on ? bit : grids & ~bit;
    } else {
        grids = on ? grids | bit : grids & ~bit;
    }
    SetGrids(grids);
}

void DocWindow::SetShowsGrids(bool on) {
    hidesGrids = !on;
    DrawCanvas(nullptr);
    FlushWindow(window);
}

void DocWindow::SetShowsStageGrid(bool on) {
    ShowGrid(hidesGrids, StageGridBit(IsTileLayer()), on);
    GridsChanged();
}

void DocWindow::SetShowsPixelGrid(bool on) {
    ShowGrid(hidesGrids, immij::kGridStagePixels, on);
    GridsChanged();
}

void DocWindow::SetGuideSize(int size) {
    guideSize = size;
    DrawCanvas(nullptr);
    FlushWindow(window);
}

void DocWindow::SetShowsOnionSkin(bool on) {
    onion = on;
    if (!on) skins.clear(), skinPixels.clear(), onionKey[0] = ~0UL;
    DrawCanvas(nullptr);
    FlushWindow(window);
}

void DocWindow::SetOnionReach(int before, int after) {
    onionBefore = before, onionAfter = after;
    DrawCanvas(nullptr);
    FlushWindow(window);
}

/// Flattens the frames the onion skins show, when the frame, the reach or the document changed.
void DocWindow::UpdateOnionSkins() {
    unsigned long key[4] = {(unsigned long)editor->frame, editor->changeCount, (unsigned long)onionBefore, (unsigned long)onionAfter};
    if (!memcmp(key, onionKey, sizeof key)) return;
    memcpy(onionKey, key, sizeof key);
    const Document &doc = editor->doc;
    skins = immij::OnionSkins(editor->frame, (int)doc.frames.size(), onionBefore, onionAfter);
    skinPixels.resize(skins.size());
    for (size_t i = 0; i < skins.size(); i++) {
        skinPixels[i].resize((size_t)doc.width * doc.height);
        doc.Flatten(skins[i].frame, skinPixels[i].data());
    }
}

/// Compose, in color: the art over its onion skins, with the grids over both, blended as the
/// modern app's shader blends them.
IMMIJ_HOT void DocWindow::ComposeRGB(const Rect &screen, const Rect &visible, const Rect &canvas) {
    if (onion && !playing) UpdateOnionSkins();
    size_t ghosts = onion && !playing ? skins.size() : 0;
    int gw, gh;
    StageGridSize(gw, gh);
    bool pixelGrid = ShowsPixelGrid() && zoom >= immij::kPixelGridZoom;
    PixMapHandle pm = GetGWorldPixMap(view);
    if (!LockPixels(pm)) return;
    uint8_t *base = (uint8_t *)GetPixBaseAddr(pm);
    long rowBytes = (**pm).rowBytes & 0x3FFF;
    const Document &doc = editor->doc;
    int n = (int)doc.colors.size();
    bool see = doc.isIndexZeroTransparent;
    const immij::Color squares[2] = {{255, 255, 255}, {204, 204, 204}};
    int px = screen.left - canvas.left;
    for (int sy = screen.top; sy < screen.bottom; sy++) {
        int py = sy - canvas.top, y = py / zoom;
        size_t row = (size_t)y * doc.width;
        const uint8_t *src = flat.data() + row;
        uint8_t *out = base + (sy - visible.top) * rowBytes + (screen.left - visible.left) * 4;
        bool top = py % zoom == 0, tileTop = gh && top && y % gh == 0 && y != 0;
        int x = px / zoom, sub = px % zoom, band = py / kChecker;
        for (int sx = 0; sx < screen.right - screen.left; sx++, out += 4) {
            uint8_t v = src[x];
            immij::Color c;
            if (v) {
                c = doc.colors[v < n ? v : n - 1];
            } else {
                c = see ? squares[((px + sx) / kChecker + band) & 1] : doc.colors[0];
                for (size_t g = 0; g < ghosts; g++)
                    if (uint8_t o = skinPixels[g][row + x]) c = immij::Ghost(c, doc.colors[o < n ? o : n - 1], skins[g]);
            }
            bool left = sub == 0;
            if (tileTop || (gw && left && x % gw == 0 && x != 0)) c = immij::TileLine(c);
            if (pixelGrid && (left || top)) c = immij::PixelLine(c);
            out[0] = 0, out[1] = c.r, out[2] = c.g, out[3] = c.b;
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
    DrawMarquee();
}

/// Marching ants: a striped pen pattern around the selection, shifted a step at a time.
void DocWindow::DrawMarquee() {
    shownSelection = editor->selection;
    if (!editor->HasSelection()) return;
    SetPortWindowPort(window);
    Rect canvas = CanvasRect(), area = CanvasArea(), r;
    const PixelRect &s = editor->selection;
    SetRect(&r, canvas.left + s.x * zoom, canvas.top + s.y * zoom, canvas.left + s.maxX() * zoom, canvas.top + s.maxY() * zoom);
    RgnHandle clip = NewRgn();
    GetClip(clip);
    ClipRect(&area);
    Pattern ants;
    for (int y = 0; y < 8; y++) {
        // Diagonal stripes four pixels wide, moved along by the phase.
        uint8_t row = 0x0F;
        int shift = (y + antsPhase) & 7;
        ants.pat[y] = (uint8_t)((row << shift) | (row >> (8 - shift)));
    }
    RGBColor black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    RGBForeColor(&black);
    RGBBackColor(&white);
    PenPat(&ants);
    FrameRect(&r);
    PenNormal();
    SetClip(clip);
    DisposeRgn(clip);
}

void DocWindow::SelectionChanged() {
    const PixelRect &now = editor->selection;
    if (now == shownSelection) return;
    PixelRect bounds(0, 0, editor->doc.width, editor->doc.height), was = shownSelection;
    // The old ants are on the canvas, or over its edge on the desk, which only a full redraw covers.
    bool inside = (was.isEmpty() || bounds.intersection(was) == was) && (now.isEmpty() || bounds.intersection(now) == now);
    if (!inside) {
        DrawCanvas(nullptr);
    } else if (!was.isEmpty()) {
        DrawCanvas(&was);
    } else {
        DrawMarquee();
    }
    FlushWindow(window);
}

void DocWindow::AfterEdit(const PixelRect &changed) {
    SetPortWindowPort(window);
    if (!changed.isEmpty()) {
        editor->doc.Flatten(editor->frame, flat.data(), changed.x, changed.y, changed.maxX(), changed.maxY());
        DrawCanvas(&changed);
        Preview::Changed(this, &changed);
    }
    SelectionChanged();
    if (!changed.isEmpty()) {
        UpdateLayerThumbnails();
        DrawTimeline();
    }
    message = editor->refusal;
    if (message) SysBeep(10);
    DrawCaption();
    FlushWindow(window);
}

void DocWindow::SelectAll() {
    editor->SelectAll();
    AfterEdit(PixelRect());
}

void DocWindow::Deselect() {
    editor->Deselect();
    AfterEdit(PixelRect());
}

void DocWindow::ClearSelection() { AfterEdit(editor->ClearSelection()); }

void DocWindow::Copy() {
    immij::Clip c;
    if (editor->Copy(c) && PutClip(c, editor->doc.isIndexZeroTransparent) != noErr) editor->refusal = "There isn't enough memory to copy that.";
    AfterEdit(PixelRect());
}

void DocWindow::Cut() {
    immij::Clip c;
    if (!editor->Copy(c)) return AfterEdit(PixelRect());
    if (PutClip(c, editor->doc.isIndexZeroTransparent) != noErr) {
        editor->refusal = "There isn't enough memory to cut that.";
        return AfterEdit(PixelRect());
    }
    AfterEdit(editor->ClearSelection());
}

void DocWindow::Paste() {
    immij::Clip c;
    const char *problem;
    if (!GetClip(c, &problem)) return Say(problem);
    AfterEdit(editor->Paste(c));
    // Pasted pixels are ready to move.
    DrawSidebar();
}

void DocWindow::Flip(bool horizontally) { AfterEdit(editor->Flip(horizontally)); }


static void ToolRect(int t, Rect &r) {
    short left = kInset + (t % kToolsPerRow) * kToolSize, top = kToolsTop + (t / kToolsPerRow) * kToolSize;
    SetRect(&r, left, top, left + kToolSize, top + kToolSize);
}

/// The one option the chosen tool has, if any: pixel-perfect lines, contiguous fills, or filled shapes.
static const char *OptionName(Tool t) {
    switch (t) {
    case kPencil: return "Pixel-perfect";
    case kFill: return "Contiguous";
    case kRectangle: case kEllipse: return "Filled";
    default: return nullptr;
    }
}

static bool *OptionValue(Editor &e) {
    switch (e.tool) {
    case kPencil: return &e.pixelPerfect;
    case kFill: return &e.contiguous;
    case kRectangle: case kEllipse: return &e.filled;
    default: return nullptr;
    }
}

static void OptionBox(Rect &r) { SetRect(&r, kInset, kOptionTop, kInset + 11, kOptionTop + 11); }

/// A swatch's place, with the palette scrolled to show from row `first`.
static void SwatchRect(int i, int first, Rect &r) {
    short left = kInset + (i % kSwatchColumns) * kSwatch, top = kPaletteTop + (i / kSwatchColumns - first) * kSwatch;
    SetRect(&r, left, top, left + kSwatch, top + kSwatch);
}

/// Add and remove, under the palette.
static void PaletteButton(const Rect &window, int i, Rect &r) {
    short left = kInset + i * 26, top = window.bottom - kCaption - kPanelButtons + 2;
    SetRect(&r, left, top, left + 22, top + 18);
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

    // The chosen tool's option, as a checkbox.
    if (const char *name = OptionName(editor->tool)) {
        Rect box;
        OptionBox(box);
        RGBBackColor(&white);
        EraseRect(&box);
        RGBForeColor(&black);
        FrameRect(&box);
        if (*OptionValue(*editor)) {
            MoveTo(box.left + 2, box.top + 2);
            LineTo(box.right - 3, box.bottom - 3);
            MoveTo(box.right - 3, box.top + 2);
            LineTo(box.left + 2, box.bottom - 3);
        }
        RGBBackColor(&face);
        Str255 label;
        SetPString(label, name);
        MoveTo(box.right + 5, box.bottom - 2);
        DrawString(label);
    }
    RGBForeColor(&black);
    RGBBackColor(&white);
    DrawPalette();
}

void DocWindow::DrawPalette() {
    SetPortWindowPort(window);
    const Document &doc = editor->doc;
    RGBColor face = {0xDDDD, 0xDDDD, 0xDDDD}, black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    Rect bounds, area;
    GetWindowPortBounds(window, &bounds);
    int fit = Fit(kPaletteBar);
    SetRect(&area, kInset - 2, kPaletteTop - 2, kInset + kSwatchColumns * kSwatch + 2, kPaletteTop + fit * kSwatch + 2);
    RGBBackColor(&face);
    EraseRect(&area);
    // The rows the scroll bar shows, with the two chosen colors marked.
    int from = firstSwatchRow * kSwatchColumns, to = (firstSwatchRow + fit) * kSwatchColumns;
    for (int i = from; i < (int)doc.colors.size() && i < to; i++) {
        Rect r;
        SwatchRect(i, firstSwatchRow, r);
        DrawWell(doc, i, r);
    }
    for (int pass = 0; pass < 2; pass++) {
        int i = pass ? editor->foreground : editor->background;
        if ((pass == 0 && i == editor->foreground) || i < from || i >= to) continue;
        Rect r;
        SwatchRect(i, firstSwatchRow, r);
        InsetRect(&r, -1, -1);
        PenSize(2, 2);
        RGBForeColor(pass ? &black : &white);
        FrameRect(&r);
        PenNormal();
    }
    for (int i = 0; i < 2; i++) {
        Rect b;
        PaletteButton(bounds, i, b);
        DrawButton(b, i ? kDeleteGlyph : kAddGlyph, i ? editor->CanRemoveColor(editor->foreground) : doc.colors.size() < 256);
    }
    RGBForeColor(&black);
    RGBBackColor(&white);
    Draw1Control(bars[kPaletteBar]);
}

void DocWindow::Draw() {
    SetPortWindowPort(window);
    DrawSidebar();
    DrawCanvas(nullptr);
    Draw1Control(bars[kCanvasH]);
    Draw1Control(bars[kCanvasV]);
    // The square where the canvas's scroll bars meet.
    Rect frame = CanvasFrame(), corner;
    SetRect(&corner, frame.right - kBar + 2, frame.bottom - kBar + 2, frame.right, frame.bottom);
    RGBColor face = {0xDDDD, 0xDDDD, 0xDDDD}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    RGBBackColor(&face);
    EraseRect(&corner);
    RGBBackColor(&white);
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
void DocWindow::DrawThumbnail(const Rect &r, int l, int f, Bytes *shown) {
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
    if (shown) {
        // Unchanged since it was last drawn: leave the screen alone.
        Bytes now;
        now.reserve((size_t)w * h);
        for (int y = 0; y < h; y++) now.insert(now.end(), base + y * rowBytes, base + y * rowBytes + w);
        if (now == *shown) {
            UnlockPixels(pm);
            return;
        }
        *shown = static_cast<Bytes &&>(now);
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

/// Each visible layer row's thumbnail rectangle, top row first.
static void RowThumb(const Rect &panel, int slot, Rect &t) {
    short top = panel.top + kLayersTop + slot * kLayerRow;
    SetRect(&t, panel.left + 4 + 22, top + 3, panel.left + 4 + 22 + kThumb, top + 3 + kThumb);
}

void DocWindow::UpdateLayerThumbnails() {
    SetPortWindowPort(window);
    const Document &doc = editor->doc;
    Rect panel = LayersPanel();
    int n = (int)doc.layers.size(), fit = Fit(kLayersBar);
    rowThumbs.resize(fit);
    for (int i = firstRow; i < n && i < firstRow + fit; i++) {
        Rect t;
        RowThumb(panel, i - firstRow, t);
        DrawThumbnail(t, n - 1 - i, editor->frame, &rowThumbs[i - firstRow]);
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

    // Rows top layer first, from where the scroll bar says.
    int n = (int)doc.layers.size(), fit = Fit(kLayersBar);
    Rect list;
    SetRect(&list, panel.left + 4, panel.top + kLayersTop, panel.right - 4 - kBar + 1, panel.top + kLayersTop + fit * kLayerRow);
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
        RowThumb(panel, i - firstRow, t);
        rowThumbs.resize(fit);
        rowThumbs[i - firstRow].clear();  // just erased: draw it whatever it showed before
        DrawThumbnail(t, l, editor->frame, &rowThumbs[i - firstRow]);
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
    Draw1Control(bars[kLayersBar]);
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
    DrawTimelineStatus();

    // The frames, from where the scroll bar says.
    int n = (int)doc.frames.size(), fit = Fit(kFramesBar);
    for (int i = firstFrame; i < n && i < firstFrame + fit; i++) {
        Rect cell;
        short left = t.left + 6 + (i - firstFrame) * kCell;
        SetRect(&cell, left, t.top + kControls + 2, left + kCellThumb, t.top + kControls + 2 + kCellThumb);
        DrawThumbnail(cell, -1, i);
        DrawCellFrame(i);
    }
    RGBForeColor(&black);
    RGBBackColor(&white);
    Draw1Control(bars[kFramesBar]);
}

/// The frame counter and the duration box.
void DocWindow::DrawTimelineStatus() {
    SetPortWindowPort(window);
    const Document &doc = editor->doc;
    Rect t = Timeline();
    RGBColor face = {0xDDDD, 0xDDDD, 0xDDDD}, black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    TextFont(kFontIDGeneva);
    TextSize(9);
    RGBForeColor(&black);
    RGBBackColor(&face);
    Rect counter;
    SetRect(&counter, t.left + 84, t.top + 5, t.left + 122, t.top + 20);
    EraseRect(&counter);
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
    Rect inside = box;
    InsetRect(&inside, 1, 1);
    EraseRect(&inside);
    FrameRect(&box);
    SetPString(text, "");
    AppendNumber(text, doc.frames[editor->frame].ms);
    AppendPString(text, " ms");
    MoveTo(box.left + 6, box.top + 12);
    DrawString(text);
    RGBBackColor(&white);
}

/// A frame cell's outline, heavy for the chosen frame, and its number underneath.
void DocWindow::DrawCellFrame(int i) {
    int fit = Fit(kFramesBar);
    if (i < firstFrame || i >= firstFrame + fit || i >= (int)editor->doc.frames.size()) return;
    SetPortWindowPort(window);
    Rect t = Timeline(), cell;
    short left = t.left + 6 + (i - firstFrame) * kCell;
    SetRect(&cell, left, t.top + kControls + 2, left + kCellThumb, t.top + kControls + 2 + kCellThumb);
    RGBColor face = {0xDDDD, 0xDDDD, 0xDDDD}, black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    bool chosen = i == editor->frame;
    Rect outer = cell, inner = cell;
    InsetRect(&outer, -3, -3);
    InsetRect(&inner, -1, -1);
    // Two rings around the thumbnail: the outer one black only for the chosen frame, the inner
    // one black only for the others. Drawn over each other, never erased.
    PenSize(2, 2);
    RGBForeColor(chosen ? &black : &face);
    FrameRect(&outer);
    PenSize(1, 1);
    RGBForeColor(chosen ? &face : &black);
    FrameRect(&inner);
    PenNormal();
    TextFont(kFontIDGeneva);
    TextSize(9);
    Rect number;
    SetRect(&number, cell.left - 4, cell.bottom + 3, cell.right + 4, cell.bottom + 15);
    RGBBackColor(&face);
    EraseRect(&number);
    RGBForeColor(&black);
    Str255 text;
    SetPString(text, "");
    AppendNumber(text, i + 1);
    TextFace(chosen ? bold : 0);
    MoveTo((cell.left + cell.right - StringWidth(text)) / 2, cell.bottom + 12);
    DrawString(text);
    TextFace(0);
    RGBBackColor(&white);
}

void DocWindow::UpdateTimeline(int from, int to) {
    if (from != to) DrawCellFrame(from);
    DrawCellFrame(to);
    DrawTimelineStatus();
}

int DocWindow::LayerRowAt(Point where) const {
    Rect panel = LayersPanel();
    int n = (int)editor->doc.layers.size(), fit = Fit(kLayersBar);
    int i = (where.v - panel.top - kLayersTop) / kLayerRow;
    if (where.v < panel.top + kLayersTop || i >= fit || firstRow + i >= n) return -1;
    return n - 1 - (firstRow + i);
}

int DocWindow::FrameCellAt(Point where) const {
    Rect t = Timeline();
    if (where.v < t.top + kControls || where.v >= t.bottom - kBar) return -1;
    int i = firstFrame + (where.h - t.left - 4) / kCell;
    return where.h < t.left + 4 || i >= (int)editor->doc.frames.size() || i >= firstFrame + Fit(kFramesBar) ? -1 : i;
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
    SetRect(&row, panel.left + 4, top, panel.right - 4 - kBar + 1, top + kLayerRow);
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
            FlushWindow(window);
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
            FlushWindow(window);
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

void DocWindow::CanvasSize() {
    int width = editor->doc.width, height = editor->doc.height, anchor = 0;
    if (!AskCanvasSize(width, height, anchor)) return;
#if !TARGET_API_MAC_CARBON
    if ((long)width * height * 2 > MaxBlock()) {
        ShowError("The canvas couldn't be resized.", Advice(kIMJTooLarge));
        return;
    }
#endif
    // The anchor grid is left, center, right across and top, center, bottom down.
    editor->ResizeCanvas(width, height, (anchor % 3) * 0.5, (anchor / 3) * 0.5);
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
    clickWhen = when;
    Rect area = CanvasArea(), layers = LayersPanel(), timeline = Timeline();
    if (BarClick(where)) return;
    if (PtInRect(where, &area)) Stroke(where, modifiers);
    else if (where.h < kSidebar) SidebarClick(where, modifiers);
    else if (PtInRect(where, &layers)) LayersClick(where, when);
    else if (PtInRect(where, &timeline)) TimelineClick(where);
}

/// Follows the mouse until it's released, drawing as it goes, the way classic apps did.
void DocWindow::Stroke(Point where, short modifiers) {
    // Drawing stops playback on the canvas, which it needs; in the Preview it plays on.
    if (!Preview::Shows(this)) playing = false;
    bool secondary = modifiers & ControlKey;  // the one-button Mac's right click
    // Before Down: the eyedropper picks as soon as it touches.
    int foreground = editor->foreground, background = editor->background;
    PixelRect r = editor->Down(PixelAt(where), secondary, modifiers & shiftKey, modifiers & optionKey);
    if (editor->refusal) {
        Say(editor->refusal);
        return;
    }
    auto show = [&](const PixelRect &r) {
        if (!r.isEmpty()) {
            editor->doc.Flatten(editor->frame, flat.data(), r.x, r.y, r.maxX(), r.maxY());
            DrawCanvas(&r);
            Preview::Changed(this, &r);
        }
        SelectionChanged();
        FlushWindow(window);
    };
    show(r);
    if (editor->foreground != foreground || editor->background != background) {
        foreground = editor->foreground, background = editor->background;
        DrawSidebar();
    }
    PixelPoint last = PixelAt(where);
    bool shift = modifiers & shiftKey;
    while (StillDown() && editor->IsStroking()) {
        Point now;
        GetMouse(&now);
        PixelPoint p = PixelAt(now);
        bool held = ShiftHeld();
        // Shapes and selections change with Shift even while the pointer holds still.
        if (p != last || held != shift) {
            show(editor->Drag(p, held));
            last = p, shift = held;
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
    if (OptionName(editor->tool) && where.v >= kOptionTop && where.v < kOptionTop + 12) {
        bool *value = OptionValue(*editor);
        *value = !*value;
        return DrawSidebar();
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
    Rect bounds;
    GetWindowPortBounds(window, &bounds);
    for (int i = 0; i < 2; i++) {
        Rect b;
        PaletteButton(bounds, i, b);
        if (!PtInRect(where, &b)) continue;
        if (i == 0) editor->AddColor();
        else editor->RemoveColor(editor->foreground);
        return Changed();
    }
    int i = SwatchAt(where);
    if (i >= 0) SwatchClick(i, where, modifiers, clickWhen);
}

int DocWindow::SwatchAt(Point where) const {
    int fit = Fit(kPaletteBar);
    if (where.h < kInset || where.h >= kInset + kSwatchColumns * kSwatch || where.v < kPaletteTop || where.v >= kPaletteTop + fit * kSwatch) return -1;
    int i = ((where.v - kPaletteTop) / kSwatch + firstSwatchRow) * kSwatchColumns + (where.h - kInset) / kSwatch;
    return i < (int)editor->doc.colors.size() ? i : -1;
}

/// Click to choose, control-click for the secondary color, double-click to edit, drag to reorder.
void DocWindow::SwatchClick(int i, Point where, short modifiers, UInt32 when) {
    bool twice = i == lastSwatch && when - lastClick <= DoubleClickTicks();
    lastSwatch = i, lastClick = when;
    // Control-click sets the secondary color; index 0 only ever goes there.
    if (modifiers & ControlKey) editor->background = i;
    else if (i != 0) editor->foreground = i;
    else editor->background = 0;
    DrawSidebar();
    if (twice) return EditColor(i);

    // Colors 1 and up can be dragged onto each other to reorder; 0 stays first.
    if (i == 0) return;
    int target = i;
    Rect shown = {0, 0, 0, 0};
    bool moving = false;
    while (StillDown()) {
        Point now;
        GetMouse(&now);
        if (!moving && (now.h - where.h > 3 || where.h - now.h > 3 || now.v - where.v > 3 || where.v - now.v > 3)) moving = true;
        if (!moving) continue;
        int over = SwatchAt(now);
        if (over < 1) over = target;
        Rect r;
        SwatchRect(over, firstSwatchRow, r);
        if (!EqualRect(&r, &shown)) {
            if (!EmptyRect(&shown)) InvertRect(&shown);
            shown = r;
            InvertRect(&shown);
            FlushWindow(window);
        }
        target = over;
    }
    if (!EmptyRect(&shown)) InvertRect(&shown);
    if (moving && target != i) {
        editor->MoveColor(i, target);
        Changed();
    }
}

void DocWindow::EditColor(int i) {
    const Color &c = editor->doc.colors[i];
    RGBColor now = {(unsigned short)(c.r * 257), (unsigned short)(c.g * 257), (unsigned short)(c.b * 257)}, chosen;
    Point where = {0, 0};  // centered on the main screen
    Str255 prompt;
    SetPString(prompt, "Color ");
    AppendNumber(prompt, i);
    AppendPString(prompt, ":");
    if (!GetColor(where, prompt, &now, &chosen)) return;
    // Rounded to 8 bits a channel, as .imj files are read.
    auto channel = [](unsigned short v) { return (uint8_t)((v * 255L + 32767) / 65535); };
    editor->SetColor(i, Color{channel(chosen.red), channel(chosen.green), channel(chosen.blue)});
    Changed();
}

void DocWindow::ReplacePalette(const immij::Palette &p) {
    Bytes roman = MacRomanFromUTF8(p.name);
    Str255 name;
    name[0] = (unsigned char)roman.size();
    memcpy(name + 1, roman.data(), roman.size());
    int had = (int)editor->doc.colors.size(), has = (int)p.colors.size();
    char detail[128];
    if (has < had)
        snprintf(detail, sizeof detail, "It has %d colors instead of %d, so some artwork colors will merge.", has, had);
    else
        snprintf(detail, sizeof detail, "Keep index numbers for a palette swap, or match colors to preserve how the art looks.");
    int choice = AskReplacePalette(name, detail);
    if (!choice) return;
    editor->ReplacePalette(p, choice == 1);
    Changed();
}

void DocWindow::LoadPalette() {
    FSSpec spec;
    if (!ChooseFileToOpen(&spec, true)) return;
    Bytes bytes;
    OSErr err = ReadWholeFile(spec, bytes);
    if (err) {
        ShowError("The file couldn't be read.", err == memFullErr ? "There isn't enough memory to read it." : "It may be damaged, or in use.");
        return;
    }
    // A sprite lends its palette; anything else is read as a palette file, named after itself.
    immij::Palette p;
    Document doc;
    if (ReadIMJ(bytes.data(), bytes.size(), doc, (uint32_t)MaxBlock() / 3) == kIMJOK) {
        p = PaletteOf(doc);
    } else {
        Bytes name(spec.name + 1, spec.name + 1 + spec.name[0]);
        for (size_t i = name.size(); i-- > 1;)
            if (name[i] == '.') {
                name.resize(i);
                break;
            }
        int count = 0;
        PaletteResult r = ReadPalette(bytes.data(), bytes.size(), UTF8FromMacRoman(name), p, &count);
        if (r == kPaletteTooMany) {
            char problem[96];
            snprintf(problem, sizeof problem, "The palette has %d colors; Immij supports up to 256.", count);
            ShowError(problem, "Remove some colors in another app, then load it again.");
            return;
        }
        if (r != kPaletteOK) {
            ShowError("This isn't a palette Immij can read.",
                      "Immij reads GIMP (.gpl), JASC (.pal), hex list and Immij palette files, and the palettes of .imj sprites.");
            return;
        }
    }
    ReplacePalette(p);
}

void DocWindow::ExportPalette(bool gpl) {
    // Named after the palette, as the modern app does: at most 31 characters, no colons.
    const Bytes &paletteName = editor->doc.paletteName;
    Str255 name;
    name[0] = 0;
    for (size_t i = 0; i < paletteName.size() && name[0] < 27; i++) name[++name[0]] = paletteName[i] == ':' ? '-' : paletteName[i];
    if (!name[0]) AppendPString(name, "Palette");
    AppendPString(name, gpl ? ".gpl" : ".hex");
    FSSpec target;
    if (!ChooseFileToSave(name, &target, gpl ? "Export palette as GPL:" : "Export palette as hex:", kTextType)) return;
    // Each system's own line endings: return on classic Mac OS, line feed on Mac OS X.
    const char *newline = HasAquaMenus() ? "\n" : "\r";
    immij::Palette p = PaletteOf(editor->doc);
    OSErr err = SaveWholeFile(target, gpl ? PaletteGPL(p, newline) : PaletteHexList(p, newline), kTextType, kTextCreator);
    if (err)
        ShowError("The palette couldn't be exported.", err == dskFulErr ? "The disk is full." : err == wPrErr || err == vLckdErr ? "The disk is locked." : "Try saving it somewhere else.");
}

void DocWindow::SaveToLibrary() {
    const Bytes &was = editor->doc.paletteName;
    Str255 text;
    text[0] = (unsigned char)was.size();
    memcpy(text + 1, was.data(), was.size());
    if (!AskText(kSaveToLibraryDialog, text)) return;
    // Trimmed of spaces, tabs and non-breaking spaces, as the modern app trims.
    unsigned char *start = text + 1, *end = text + 1 + text[0];
    auto space = [](unsigned char c) { return c == ' ' || c == '\t' || c == 0xCA; };
    while (start < end && space(*start)) start++;
    while (end > start && space(end[-1])) end--;
    if (start == end) return;
    Bytes roman(start, end);
    // A name left as it was keeps whatever Unicode it had beyond Mac OS Roman.
    immij::Palette p = PaletteOf(editor->doc);
    p.name = roman == was ? editor->doc.paletteUnicodeName : UTF8FromMacRoman(roman);
    OSErr err = ::SaveToLibrary(p);
    if (err) {
        ShowError("The palette couldn't be saved to the library.", err == dskFulErr ? "The disk is full." : err == wPrErr || err == vLckdErr ? "The disk is locked." : "The library folder may be locked.");
        return;
    }
    editor->RenamePalette(p.name);
    Changed();
    static char saved[300];
    snprintf(saved, sizeof saved, "Saved \xD2%.*s\xD3 to the library", (int)roman.size(), (const char *)roman.data());
    message = saved;
    DrawCaption();
}

bool DocWindow::Key(char c, short modifiers) {
    for (int t = 0; t < kToolCount; t++) {
        if (c == kToolKeys[t] || c == kToolKeys[t] - 32) {
            SetTool((Tool)t);
            return true;
        }
    }
    int step = modifiers & shiftKey ? 8 : 1;
    switch (c) {
    case 'x': case 'X': editor->SwapColors(); SetPortWindowPort(window); DrawSidebar(); return true;
    case '[': editor->SetBrush(editor->brush - 1); SetPortWindowPort(window); DrawSidebar(); return true;
    case ']': editor->SetBrush(editor->brush + 1); SetPortWindowPort(window); DrawSidebar(); return true;
    case ',': Step(-1); return true;
    case '.': Step(1); return true;
    // The arrows nudge the selection, or the whole layer, as in the modern app.
    case 0x1C: AfterEdit(editor->Nudge(-step, 0)); return true;
    case 0x1D: AfterEdit(editor->Nudge(step, 0)); return true;
    case 0x1E: AfterEdit(editor->Nudge(0, -step)); return true;
    case 0x1F: AfterEdit(editor->Nudge(0, step)); return true;
    case 0x08: case 0x7F: ClearSelection(); return true;  // Delete, and forward delete
    case 0x1B: Deselect(); return true;                    // Escape
    case ' ': case 0x0D: case 0x03: TogglePlaying(); return true;
    }
    return false;
}

bool DocWindow::Save(bool choosing) {
    // A sprite that's never been saved has nowhere to go yet.
    if (!hasFile) choosing = true;
    FSSpec target = file;
    // Mac OS X knows files by their extensions as well as their types, so names end in .imj
    // there. Classic Mac OS names stay as they are.
    Str255 name;
    memcpy(name, file.name, file.name[0] + 1);
    bool hasExtension = name[0] >= 4 && name[name[0] - 3] == '.' && (name[name[0] - 2] | 0x20) == 'i' &&
                        (name[name[0] - 1] | 0x20) == 'm' && (name[name[0]] | 0x20) == 'j';
    if (HasAquaMenus() && !hasExtension && name[0] <= 27) AppendPString(name, ".imj");
    if (choosing && !ChooseFileToSave(name, &target)) return false;
    Bytes bytes = WriteIMJ(editor->doc);
    OSErr err = SaveWholeFile(target, bytes);
    if (err) {
        ShowError("The sprite couldn't be saved.", err == dskFulErr ? "The disk is full." : err == wPrErr || err == vLckdErr ? "The disk is locked." : "Try saving it somewhere else.");
        return false;
    }
    savedCount = editor->changeCount;
    if (choosing) {
        file = target;
        hasFile = true;
        SetWTitle(window, file.name);
    }
    return true;
}
