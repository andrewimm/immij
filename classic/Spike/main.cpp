// Immij classic proof of concept: the sprout from Immij's README, bouncing in a Mac OS window.
// One source for three builds: 68k (System 7), PowerPC (Mac OS 9) and Carbon (Mac OS 9 and X).
// Written against Carbon's accessor functions throughout, which is what makes that possible.

// Retro68's free Multiversal Interfaces declare the whole Toolbox in one header.
#include <Multiverse.h>
#include "../Compat/Accessors.h"

#include "Sprite.h"

constexpr short kScale = 8, kMargin = 16, kCaption = 26;
constexpr short kAppleMenu = 128, kFileMenu = 129;
constexpr short kAboutItem = 1, kQuitItem = 1;

static WindowRef gWindow;
static GWorldPtr gSprite;
static int gFrame;
static UInt32 gNextTick;
static Boolean gQuit;

/// The sprite's palette as a QuickDraw color table, so pixels stay indices all the way to the screen.
static CTabHandle MakeColorTable() {
    CTabHandle table = (CTabHandle)NewHandleClear(sizeof(ColorTable) + (kColorCount - 1) * sizeof(ColorSpec));
    (**table).ctSeed = GetCTSeed();
    (**table).ctFlags = 0;
    (**table).ctSize = kColorCount - 1;
    for (int i = 0; i < kColorCount; i++) {
        ColorSpec *c = &(**table).ctTable[i];
        c->value = i;
        // Index 0 is see-through in Immij; here it shows as the window's white.
        c->rgb.red = i == 0 ? 0xFFFF : kPalette[i][0] * 257;
        c->rgb.green = i == 0 ? 0xFFFF : kPalette[i][1] * 257;
        c->rgb.blue = i == 0 ? 0xFFFF : kPalette[i][2] * 257;
    }
    return table;
}

static void LoadFrame(int frame) {
    PixMapHandle pixels = GetGWorldPixMap(gSprite);
    if (!LockPixels(pixels)) return;
    unsigned char *base = (unsigned char *)GetPixBaseAddr(pixels);
    long rowBytes = (**pixels).rowBytes & 0x3FFF;
    for (int y = 0; y < kSpriteHeight; y++)
        for (int x = 0; x < kSpriteWidth; x++)
            base[y * rowBytes + x] = kFrames[frame][y][x];
    UnlockPixels(pixels);
}

static void Draw() {
    SetPortWindowPort(gWindow);
    // CopyBits colorizes with the pen colors unless they're black on white.
    RGBColor black = {0, 0, 0}, white = {0xFFFF, 0xFFFF, 0xFFFF};
    RGBForeColor(&black);
    RGBBackColor(&white);

    Rect source, dest;
    SetRect(&source, 0, 0, kSpriteWidth, kSpriteHeight);
    SetRect(&dest, kMargin, kMargin, kMargin + kSpriteWidth * kScale, kMargin + kSpriteHeight * kScale);
    PixMapHandle pixels = GetGWorldPixMap(gSprite);
    if (LockPixels(pixels)) {
        // Scaling with srcCopy repeats pixels: hard edges, exactly what pixel art wants.
        CopyBits(GetPortBitMapForCopyBits((CGrafPtr)gSprite), GetPortBitMapForCopyBits(GetWindowPort(gWindow)),
                 &source, &dest, srcCopy, NULL);
        UnlockPixels(pixels);
    }
    PenNormal();
    FrameRect(&dest);

    Rect caption;
    SetRect(&caption, kMargin, dest.bottom + 4, dest.right, dest.bottom + kCaption);
    EraseRect(&caption);
    TextFont(kFontIDGeneva);
    TextSize(9);
    MoveTo(kMargin, dest.bottom + 16);
    Str255 text;
    // Pascal strings: a length byte, then the characters.
    const char *s = "Immij classic  -  32 x 32 at x8  -  frame ";
    int n = 0;
    while (s[n]) { text[1 + n] = s[n]; n++; }
    text[1 + n++] = '1' + gFrame;
    text[1 + n++] = ' ';
    text[1 + n++] = 'o';
    text[1 + n++] = 'f';
    text[1 + n++] = ' ';
    text[1 + n++] = '0' + kFrameCount;
    text[0] = n;
    DrawString(text);
}

static void SetUpMenus() {
    MenuHandle apple = NewMenu(kAppleMenu, "\p\024");
    AppendMenu(apple, "\pAbout Immij…;(-");
#if !TARGET_API_MAC_CARBON
    AppendResMenu(apple, 'DRVR');
#endif
    InsertMenu(apple, 0);
    MenuHandle file = NewMenu(kFileMenu, "\pFile");
    AppendMenu(file, "\pQuit/Q");
    InsertMenu(file, 0);
    DrawMenuBar();
}

/// Defined in Spike.r, as classic apps defined their dialogs: as resources.
enum { kAboutAlert = 128 };

static void About() { NoteAlert(kAboutAlert, NULL); }

static void DoMenu(long choice) {
    // HiWord and LoWord are traps on 68k but don't exist on PowerPC, so do the arithmetic.
    short menu = (short)(choice >> 16), item = (short)(choice & 0xFFFF);
    if (menu == kAppleMenu) {
        if (item == kAboutItem) {
            About();
        } else {
#if !TARGET_API_MAC_CARBON
            Str255 name;
            GetMenuItemText(GetMenuHandle(kAppleMenu), item, name);
            OpenDeskAcc(name);
#endif
        }
    } else if (menu == kFileMenu && item == kQuitItem) {
        gQuit = true;
    }
    HiliteMenu(0);
}

static void HandleMouse(const EventRecord *e) {
    WindowRef window;
    switch (FindWindow(e->where, &window)) {
    case inMenuBar:
        DoMenu(MenuSelect(e->where));
        break;
#if !TARGET_API_MAC_CARBON
    case inSysWindow:
        SystemClick(const_cast<EventRecord *>(e), window);
        break;
#endif
    case inDrag: {
        BitMap screen;
        GetQDGlobalsScreenBits(&screen);
        DragWindow(window, e->where, &screen.bounds);
        break;
    }
    case inGoAway:
        if (TrackGoAway(window, e->where)) gQuit = true;
        break;
    case inContent:
        if (window != FrontWindow()) SelectWindow(window);
        break;
    }
}

int main() {
#if !TARGET_API_MAC_CARBON
    // Classic apps set up the Toolbox themselves; Carbon does it for them.
    InitGraf(&qd.thePort);
    InitFonts();
    InitWindows();
    InitMenus();
    TEInit();
    InitDialogs(NULL);
#endif
    InitCursor();
    FlushEvents(everyEvent, 0);
    SetUpMenus();

    Rect bounds;
    SetRect(&bounds, 60, 60, 60 + kSpriteWidth * kScale + 2 * kMargin, 60 + kSpriteHeight * kScale + 2 * kMargin + kCaption);
    gWindow = NewCWindow(NULL, &bounds, "\pSprout", true, documentProc, (WindowRef)-1, true, 0);

    Rect spriteBounds;
    SetRect(&spriteBounds, 0, 0, kSpriteWidth, kSpriteHeight);
    if (NewGWorld(&gSprite, 8, &spriteBounds, MakeColorTable(), NULL, 0) != noErr) {
        SysBeep(10);
        return 1;
    }
    LoadFrame(0);
    gNextTick = TickCount() + kDurationMS[0] * 60 / 1000;

    while (!gQuit) {
        EventRecord e;
        // Sleep until the next frame is due, so the app idles politely under cooperative multitasking.
        UInt32 now = TickCount();
        UInt32 sleep = gNextTick > now ? gNextTick - now : 0;
        if (WaitNextEvent(everyEvent, &e, sleep, NULL)) {
            switch (e.what) {
            case mouseDown:
                HandleMouse(&e);
                break;
            case keyDown:
            case autoKey:
                if (e.modifiers & cmdKey) DoMenu(MenuKey(e.message & charCodeMask));
                break;
            case updateEvt: {
                WindowRef w = (WindowRef)e.message;
                BeginUpdate(w);
                if (w == gWindow) Draw();
                EndUpdate(w);
                break;
            }
            }
        }
        if (TickCount() >= gNextTick) {
            gFrame = (gFrame + 1) % kFrameCount;
            LoadFrame(gFrame);
            gNextTick = TickCount() + kDurationMS[gFrame] * 60 / 1000;
            Draw();
        }
    }
    DisposeGWorld(gSprite);
    return 0;
}
