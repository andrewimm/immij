#include "DocWindow.h"
#include <string.h>
#include "../Compat/Accessors.h"
#include "../Core/IMJ.h"
#include "Files.h"

using namespace immij;

constexpr short kCaption = 16, kGrowBox = 15, kChecker = 8;
static const int kZooms[] = {1, 2, 3, 4, 6, 8, 12, 16, 24, 32};
constexpr int kZoomCount = sizeof kZooms / sizeof kZooms[0];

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
    DocWindow *d = new DocWindow;
    d->file = spec;
#if TARGET_API_MAC_CARBON
    uint32_t limit = 256u << 20;
#else
    // What's left once this file is in memory, with room to spare for drawing.
    uint32_t limit = (uint32_t)MaxBlock() / 2;
#endif
    IMJResult r = ReadIMJ(bytes.data(), bytes.size(), d->doc, limit);
    bytes = Bytes();
    if (r != kIMJOK) {
        delete d;
        ShowError(text, Advice(r));
        return nullptr;
    }
    d->flat.resize((size_t)d->doc.width * d->doc.height);
    if (!d->MakeColorTable()) {
        delete d;
        ShowError(text, Advice(kIMJTooLarge));
        return nullptr;
    }

    // The largest zoom at which the whole sprite fits on the screen.
    BitMap screen;
    GetQDGlobalsScreenBits(&screen);
    int room = screen.bounds.right - screen.bounds.left - 64, roomDown = screen.bounds.bottom - screen.bounds.top - GetMBarHeight() - 80 - kCaption;
    for (int i = kZoomCount - 1; i >= 0; i--) {
        d->zoom = kZooms[i];
        if (d->doc.width * d->zoom <= room && d->doc.height * d->zoom <= roomDown) break;
    }
    int width = d->doc.width * d->zoom + 32, height = d->doc.height * d->zoom + 32 + kCaption;
    if (width < 240) width = 240;
    if (height < 120) height = 120;
    if (width > room) width = room;
    if (height > roomDown + kCaption) height = roomDown + kCaption;
    Rect bounds;
    // Stagger new windows so each is seen.
    int count = 0;
    for (DocWindow *w = windows; w; w = w->next) count++;
    short left = 24 + 20 * (count % 8), top = GetMBarHeight() + 28 + 20 * (count % 8);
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
    if (d->doc.frames.size() > 1) d->TogglePlaying();
    return d;
}

DocWindow::~DocWindow() {
    if (view) DisposeGWorld(view);
    if (colors) DisposeHandle((Handle)colors);
    if (window) DisposeWindow(window);
}

void DocWindow::Close() {
    for (DocWindow **p = &windows; *p; p = &(*p)->next) {
        if (*p == this) {
            *p = next;
            break;
        }
    }
    delete this;
}

/// The palette as a QuickDraw color table, so pixels stay indices all the way to the screen,
/// plus two shades for the checkerboard that shows where index 0 is see-through.
bool DocWindow::MakeColorTable() {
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
    r.bottom -= kCaption;
    return r;
}

/// The whole sprite at the current zoom, centered; it may be larger than the window.
Rect DocWindow::CanvasRect() const {
    Rect area = CanvasArea(), r;
    int w = doc.width * zoom, h = doc.height * zoom;
    short left = area.left + (area.right - area.left - w) / 2, top = area.top + (area.bottom - area.top - h) / 2;
    SetRect(&r, left, top, left + w, top + h);
    return r;
}

void DocWindow::SetFrame(int f) {
    frame = f;
    doc.Flatten(frame, flat.data());
    nextTick = TickCount() + doc.frames[frame].ticks;
    SetPortWindowPort(window);
    Draw();
}

void DocWindow::TogglePlaying() {
    playing = !playing && doc.frames.size() > 1;
    if (playing) nextTick = TickCount() + doc.frames[frame].ticks;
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
    SetPortWindowPort(window);
    Rect r;
    GetWindowPortBounds(window, &r);
    InvalWindowRect(window, &r);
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

/// Fills `view`, the visible part of the canvas, at screen size: each sprite pixel becomes a
/// zoom × zoom square, and see-through pixels become the checkerboard.
void DocWindow::Compose(const Rect &visible, const Rect &canvas) {
    int w = visible.right - visible.left, h = visible.bottom - visible.top;
    Rect bounds;
    SetRect(&bounds, 0, 0, w, h);
    if (view) {
        PixMapHandle pm = GetGWorldPixMap(view);
        Rect old = (**pm).bounds;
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
    bool see = doc.isIndexZeroTransparent;
    int px = visible.left - canvas.left;  // where the view starts within the enlarged sprite
    for (int y = 0; y < h; y++) {
        int py = y + visible.top - canvas.top;
        const uint8_t *src = flat.data() + (size_t)(py / zoom) * doc.width;
        uint8_t *out = base + y * rowBytes;
        int x = px / zoom, sub = px % zoom, band = py / kChecker;
        for (int sx = 0; sx < w; sx++) {
            uint8_t v = src[x];
            out[sx] = v || !see ? v : checker[((px + sx) / kChecker + band) & 1];
            if (++sub == zoom) sub = 0, x++;
        }
    }
    UnlockPixels(pm);
}

void DocWindow::Draw() {
    SetPortWindowPort(window);
    Rect area = CanvasArea(), canvas = CanvasRect(), visible;
    SectRect(&area, &canvas, &visible);

    // The desk around the canvas, drawn in bands so the canvas itself never flickers.
    RGBColor desk = {0xB8B8, 0xB8B8, 0xB8B8}, black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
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

    if (!EmptyRect(&visible)) {
        Compose(visible, canvas);
        // CopyBits colorizes with the pen colors unless they're black on white.
        RGBForeColor(&black);
        RGBBackColor(&white);
        PixMapHandle pm = view ? GetGWorldPixMap(view) : NULL;
        if (pm && LockPixels(pm)) {
            Rect source = (**pm).bounds;
            CopyBits(GetPortBitMapForCopyBits((CGrafPtr)view), GetPortBitMapForCopyBits(GetWindowPort(window)), &source, &visible, srcCopy, NULL);
            UnlockPixels(pm);
        }
    }
    RGBForeColor(&black);
    RGBBackColor(&white);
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

    Str255 text;
    SetPString(text, "");
    AppendNumber(text, doc.width);
    AppendPString(text, " x ");
    AppendNumber(text, doc.height);
    AppendPString(text, "    ");
    AppendNumber(text, zoom * 100);
    AppendPString(text, "%    frame ");
    AppendNumber(text, frame + 1);
    AppendPString(text, " of ");
    AppendNumber(text, (long)doc.frames.size());
    if (playing) AppendPString(text, ", playing");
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

bool DocWindow::Save(bool choosing) {
    FSSpec target = file;
    if (choosing && !ChooseFileToSave(file.name, &target)) return false;
    Bytes bytes = WriteIMJ(doc);
    OSErr err = SaveWholeFile(target, bytes);
    if (err) {
        ShowError("The sprite couldn't be saved.", err == dskFulErr ? "The disk is full." : err == wPrErr || err == vLckdErr ? "The disk is locked." : "Try saving it somewhere else.");
        return false;
    }
    if (choosing) {
        file = target;
        SetWTitle(window, file.name);
    }
    return true;
}
