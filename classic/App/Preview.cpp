#include "Preview.h"
#include "../Compat/Accessors.h"
#include "../Core/Hot.h"
#include "DocWindow.h"
#include "Preferences.h"
#include <string.h>

using immij::PixelRect;

namespace {

WindowRef gWindow;
PreviewChoices gChoices;
bool gStarted, gSuspended;
GWorldPtr gWorld;
CTabHandle gWorldColors;  // the color table gWorld was made with, and its seed then
long gWorldSeed;
immij::Bytes gPixels;  // a frame other than the canvas's, flattened, while it plays

// No bigger than this: past it, the picture shrinks to fit.
const short kMaxWidth = 320, kMaxHeight = 240, kMinWidth = 112, kMinHeight = 48;
const short kChecker = 8;

void Remember() { SetPreviewPlace(gChoices); }

/// The picture's size in the window: the sprite at the chosen scale, smaller if that's too big.
void PictureSize(const immij::Document &doc, short &w, short &h) {
    int s = gChoices.scale;
    while (s > 1 && (doc.width * s > kMaxWidth || doc.height * s > kMaxHeight)) s--;
    long pw = (long)doc.width * s, ph = (long)doc.height * s;
    if (pw > kMaxWidth || ph > kMaxHeight) {
        // Shrunk, keeping its shape.
        if (pw * kMaxHeight > ph * kMaxWidth) ph = ph * kMaxWidth / pw, pw = kMaxWidth;
        else pw = pw * kMaxHeight / ph, ph = kMaxHeight;
    }
    w = (short)(pw < 1 ? 1 : pw), h = (short)(ph < 1 ? 1 : ph);
}

void WindowSize(const immij::Document &doc, short &w, short &h) {
    PictureSize(doc, w, h);
    if (w < kMinWidth) w = kMinWidth;
    if (h < kMinHeight) h = kMinHeight;
}

/// Where the picture sits in the window: in the middle.
Rect PictureRect(const immij::Document &doc) {
    short pw, ph;
    PictureSize(doc, pw, ph);
    Rect port;
    GetWindowPortBounds(gWindow, &port);
    Rect r;
    r.left = (short)((port.right - port.left - pw) / 2), r.top = (short)((port.bottom - port.top - ph) / 2);
    r.right = r.left + pw, r.bottom = r.top + ph;
    return r;
}

/// Floating windows wear the Appearance Manager's utility title bar where there is one.
bool HasAppearance() {
#if TARGET_API_MAC_CARBON
    return true;
#else
    long response;
    return Gestalt('appr' /* gestaltAppearanceAttr */, &response) == noErr && (response & 1);
#endif
}

void Create() {
    if (gWindow) return;
    Rect area = WindowArea(), bounds;
    short w = 160, h = 120;
    if (!gChoices.placed) {
        // Top right, out of the way of documents, which open at the top left.
        gChoices.left = (short)(area.right - w - 12);
        gChoices.top = (short)(area.top + 24);
    }
    SetRect(&bounds, gChoices.left, gChoices.top, gChoices.left + w, gChoices.top + h);
    short proc = HasAppearance() ? 1985 /* kWindowFloatProc */ : noGrowDocProc;
    gWindow = NewCWindow(NULL, &bounds, "\pPreview", false, proc, (WindowRef)-1, true, 0);
}

/// The window's top left, in global coordinates.
Point TopLeft() {
    SetPortWindowPort(gWindow);
    Rect port;
    GetWindowPortBounds(gWindow, &port);
    Point p = {port.top, port.left};
    LocalToGlobal(&p);
    return p;
}

/// The frame it shows: the canvas's, or while playing, its own.
const uint8_t *FramePixels(const DocWindow *d) {
    const immij::Document &doc = d->Doc();
    int f = d->PreviewFrame();
    if (f == d->Edits().frame) return d->Flat().data();
    gPixels.resize((size_t)doc.width * doc.height);
    doc.Flatten(f, gPixels.data());
    return gPixels.data();
}

/// Draws `into`, part of the picture, through an offscreen with the sprite's colors, as the
/// canvas does: indices all the way to the screen, and a checkerboard where index 0 is see-through.
IMMIJ_HOT void Compose(const DocWindow *d, const Rect &picture, const Rect &into) {
    const immij::Document &doc = d->Doc();
    CTabHandle colors = d->Colors();
    if (!colors) return;
    int w = picture.right - picture.left, h = picture.bottom - picture.top;
    Rect bounds;
    SetRect(&bounds, 0, 0, (short)w, (short)h);
    if (gWorld) {
        Rect old = (**GetGWorldPixMap(gWorld)).bounds;
        if (old.right != w || old.bottom != h || gWorldColors != colors || gWorldSeed != (**colors).ctSeed) DisposeGWorld(gWorld), gWorld = nullptr;
    }
    if (!gWorld && NewGWorld(&gWorld, 8, &bounds, colors, NULL, 0) != noErr) {
        gWorld = nullptr;
        return;
    }
    gWorldColors = colors, gWorldSeed = (**colors).ctSeed;
    PixMapHandle pm = GetGWorldPixMap(gWorld);
    if (!LockPixels(pm)) return;
    uint8_t *base = (uint8_t *)GetPixBaseAddr(pm);
    long rowBytes = (**pm).rowBytes & 0x3FFF;
    const uint8_t *pixels = FramePixels(d), *checker = d->CheckerIndices();
    bool see = doc.isIndexZeroTransparent;
    for (int y = into.top - picture.top; y < into.bottom - picture.top; y++) {
        const uint8_t *src = pixels + (size_t)((long)y * doc.height / h) * doc.width;
        uint8_t *out = base + y * rowBytes;
        for (int x = into.left - picture.left; x < into.right - picture.left; x++) {
            uint8_t v = src[(long)x * doc.width / w];
            out[x] = v || !see ? v : checker[(x / kChecker + y / kChecker) & 1];
        }
    }
    SetPortWindowPort(gWindow);
    RGBColor black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    RGBForeColor(&black);
    RGBBackColor(&white);
    Rect source = into;
    OffsetRect(&source, -picture.left, -picture.top);
    CopyBits(GetPortBitMapForCopyBits((CGrafPtr)gWorld), GetPortBitMapForCopyBits(GetWindowPort(gWindow)), &source, &into, srcCopy, NULL);
    UnlockPixels(pm);
}

/// The whole window: the desk around the picture, then the picture.
void DrawAll() {
    DocWindow *d = DocWindow::Front();
    if (!gWindow || !d) return;
    SetPortWindowPort(gWindow);
    Rect port, picture = PictureRect(d->Doc());
    GetWindowPortBounds(gWindow, &port);
    RGBColor desk = {0xB8B8, 0xB8B8, 0xB8B8};
    RGBBackColor(&desk);
    RgnHandle around = NewRgn(), inside = NewRgn();
    RectRgn(around, &port);
    RectRgn(inside, &picture);
    DiffRgn(around, inside, around);
    EraseRgn(around);
    DisposeRgn(around);
    DisposeRgn(inside);
    Compose(d, picture, picture);
    FlushWindow(gWindow);
}

/// Shown when it's open, there's a sprite to show, and the app is in front.
bool ShouldShow() { return gChoices.open && !gSuspended && DocWindow::Front(); }

void Fit() {
    DocWindow *d = DocWindow::Front();
    if (!gWindow || !d) return;
    short w, h;
    WindowSize(d->Doc(), w, h);
    Rect port;
    GetWindowPortBounds(gWindow, &port);
    if (port.right - port.left != w || port.bottom - port.top != h) {
        SizeWindow(gWindow, w, h, true);
        InvalWindowRect(gWindow, &port);
    }
}

}  // namespace

namespace Preview {

void Start() {
    gChoices = PreviewPlace();
    gStarted = true;
}

bool IsOpen() { return gChoices.open; }

void SetOpen(bool open) {
    gChoices.open = open;
    if (open) Create(), Fit();
    Remember();
    KeepInFront();
    // Play moves between the canvas and the preview.
    if (DocWindow *d = DocWindow::Front()) d->PreviewToggled();
    if (open) DrawAll();
}

int Scale() { return gChoices.scale; }

void SetScale(int scale) {
    gChoices.scale = scale < 1 ? 1 : scale > 4 ? 4 : scale;
    Remember();
    Fit();
    DrawAll();
}

bool Is(WindowRef w) { return w && w == gWindow; }

bool Shows(const DocWindow *d) { return gWindow && WindowVisible(gWindow) && d && d == DocWindow::Front(); }

void Changed(const DocWindow *d, const PixelRect *changed) {
    if (!Shows(d)) return;
    if (!changed) return DrawAll();
    // Only the part of the picture over the changed pixels, rounded outwards.
    const immij::Document &doc = d->Doc();
    Rect picture = PictureRect(doc), into;
    int w = picture.right - picture.left, h = picture.bottom - picture.top;
    into.left = (short)(picture.left + (long)changed->x * w / doc.width);
    into.top = (short)(picture.top + (long)changed->y * h / doc.height);
    into.right = (short)(picture.left + ((long)changed->maxX() * w + doc.width - 1) / doc.width);
    into.bottom = (short)(picture.top + ((long)changed->maxY() * h + doc.height - 1) / doc.height);
    SectRect(&into, &picture, &into);
    if (EmptyRect(&into)) return;
    Compose(d, picture, into);
    FlushWindow(gWindow);
}

void FrontChanged() {
    if (!gWindow || !WindowVisible(gWindow)) return;
    Fit();
    DrawAll();
}

void Update() {
    BeginUpdate(gWindow);
    DrawAll();
    EndUpdate(gWindow);
}

void Click(Point where, short part) {
    if (part == inGoAway) {
        if (TrackGoAway(gWindow, where)) SetOpen(false);
        return;
    }
    if (part != inDrag) return;
    // DragWindow would select it, deactivating the document behind: drag its outline instead.
    RgnHandle outline = NewRgn();
    WindowOutline(gWindow, outline);
    Rect limit = WindowArea(), slop;
    InsetRect(&limit, 4, 4);
    slop = limit;
    InsetRect(&slop, -16, -16);
    long moved = DragGrayRgn(outline, where, &limit, &slop, 0 /* noConstraint */, NULL);
    DisposeRgn(outline);
    if (moved == 0 || moved == (long)0x80008000) return;
    Point p = TopLeft();
    short dh = (short)(moved & 0xFFFF), dv = (short)(moved >> 16);
    MoveWindow(gWindow, p.h + dh, p.v + dv, false);
    p = TopLeft();
    gChoices.left = p.h, gChoices.top = p.v, gChoices.placed = true;
    Remember();
}

void KeepInFront() {
    if (!gStarted) return;
    bool show = ShouldShow();
    if (show && !gWindow) Create(), Fit();
    if (gWindow) {
        if (show && !WindowVisible(gWindow)) {
            Fit();
            ShowHide(gWindow, true);
        } else if (!show && WindowVisible(gWindow)) {
            ShowHide(gWindow, false);
        }
        if (show && FrontWindow() != gWindow) BringToFront(gWindow);
        // A floating window always looks active.
        if (show) HiliteWindow(gWindow, true);
    }
    DocWindow::SyncActivation(!gSuspended);
    // Another sprite in front: show that one.
    static unsigned long shown = 0;
    DocWindow *front = DocWindow::Front();
    unsigned long now = front ? front->Serial() : 0;
    if (now != shown) {
        shown = now;
        FrontChanged();
    }
}

void Suspend(bool suspended) {
    gSuspended = suspended;
    KeepInFront();
}

}  // namespace Preview
