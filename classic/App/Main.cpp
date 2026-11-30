// Immij for classic Mac OS: the event loop, menus and Apple events.
// One source for three builds: 68k (System 7), PowerPC (Mac OS 9) and Carbon (Mac OS 9 and X).
// Written against Carbon's accessor functions throughout, which is what makes that possible.
#include <Multiverse.h>
#include "../Compat/Accessors.h"
#include "DocWindow.h"
#include "Files.h"

enum { kMenuBar = 128, kAppleMenu = 128, kFileMenu = 129, kEditMenu = 130, kViewMenu = 131 };
enum { kAboutItem = 1 };
enum { kOpenItem = 1, kCloseItem = 2, kSaveItem = 4, kSaveAsItem = 5, kQuitItem = 7 };
enum { kZoomInItem = 1, kZoomOutItem = 2, kPlayItem = 4, kPreviousItem = 5, kNextItem = 6 };
enum { kAboutAlert = 128 };

static bool gQuit;

static void Enable(short menu, short item, bool on) {
    MenuHandle m = GetMenuHandle(menu);
#if TARGET_API_MAC_CARBON
    if (on) EnableMenuItem(m, item);
    else DisableMenuItem(m, item);
#else
    if (on) EnableItem(m, item);
    else DisableItem(m, item);
#endif
}

/// Menus reflect the front window just before they're shown.
static void UpdateMenus() {
    DocWindow *d = DocWindow::Front();
    for (short item : {kCloseItem, kSaveItem, kSaveAsItem}) Enable(kFileMenu, item, d);
    for (short item : {kZoomInItem, kZoomOutItem, kPlayItem, kPreviousItem, kNextItem}) Enable(kViewMenu, item, d);
    SetMenuItemText(GetMenuHandle(kViewMenu), kPlayItem, d && d->IsPlaying() ? "\pStop" : "\pPlay");
}

static void OpenFromDialog() {
    FSSpec file;
    if (ChooseFileToOpen(&file)) DocWindow::Open(file);
}

static void Quit() {
    while (DocWindow *d = DocWindow::First()) d->Close();
    gQuit = true;
}

static void DoMenu(long choice) {
    // HiWord and LoWord are traps on 68k but don't exist on PowerPC, so do the arithmetic.
    short menu = (short)(choice >> 16), item = (short)(choice & 0xFFFF);
    DocWindow *d = DocWindow::Front();
    switch (menu) {
    case kAppleMenu:
        if (item == kAboutItem) {
            NoteAlert(kAboutAlert, AlertFilter());
        } else {
#if !TARGET_API_MAC_CARBON
            Str255 name;
            GetMenuItemText(GetMenuHandle(kAppleMenu), item, name);
            OpenDeskAcc(name);
#endif
        }
        break;
    case kFileMenu:
        if (item == kOpenItem) OpenFromDialog();
        else if (item == kCloseItem && d) d->Close();
        else if (item == kSaveItem && d) d->Save(false);
        else if (item == kSaveAsItem && d) d->Save(true);
        else if (item == kQuitItem) Quit();
        break;
    case kEditMenu:
#if !TARGET_API_MAC_CARBON
        SystemEdit(item - 1);
#endif
        break;
    case kViewMenu:
        if (!d) break;
        if (item == kZoomInItem) d->ZoomBy(1);
        else if (item == kZoomOutItem) d->ZoomBy(-1);
        else if (item == kPlayItem) d->TogglePlaying();
        else if (item == kPreviousItem) d->Step(-1);
        else if (item == kNextItem) d->Step(1);
        break;
    }
    HiliteMenu(0);
}

static void HandleMouse(const EventRecord &e) {
    WindowRef window;
    short part = FindWindow(e.where, &window);
    DocWindow *d = DocWindow::From(window);
    switch (part) {
    case inMenuBar:
        UpdateMenus();
        DoMenu(MenuSelect(e.where));
        break;
#if !TARGET_API_MAC_CARBON
    case inSysWindow:
        SystemClick(const_cast<EventRecord *>(&e), window);
        break;
#endif
    case inDrag: {
        BitMap screen;
        GetQDGlobalsScreenBits(&screen);
        DragWindow(window, e.where, &screen.bounds);
        break;
    }
    case inGrow: {
        BitMap screen;
        GetQDGlobalsScreenBits(&screen);
        Rect limits;
        SetRect(&limits, 200, 100, screen.bounds.right, screen.bounds.bottom);
        long size = GrowWindow(window, e.where, &limits);
        if (size && d) {
            SizeWindow(window, (short)(size & 0xFFFF), (short)(size >> 16), true);
            d->Resized();
        }
        break;
    }
    case inZoomIn:
    case inZoomOut:
        if (TrackBox(window, e.where, part) && d) {
            SetPortWindowPort(window);
            ZoomWindow(window, part, false);
            d->Resized();
        }
        break;
    case inGoAway:
        if (TrackGoAway(window, e.where) && d) d->Close();
        break;
    case inContent:
        if (window != FrontWindow()) SelectWindow(window);
        break;
    }
}

static void HandleKey(const EventRecord &e) {
    char c = (char)(e.message & charCodeMask);
    // Save As has no menu key; Command-Shift-S is what later Mac apps settled on.
    if ((e.modifiers & cmdKey) && (e.modifiers & shiftKey) && (c | 0x20) == 's') {
        if (DocWindow *d = DocWindow::Front()) d->Save(true);
        return;
    }
    if (e.modifiers & cmdKey) {
        if (c == '=') c = '+';  // the unshifted + key
        UpdateMenus();
        DoMenu(MenuKey(c));
        return;
    }
    DocWindow *d = DocWindow::Front();
    if (!d) return;
    if (c == 0x1C) d->Step(-1);  // left arrow
    else if (c == 0x1D) d->Step(1);  // right arrow
    else if (c == ' ') d->TogglePlaying();
}

// Apple events: how the Finder opens documents and asks the app to quit.

static pascal OSErr OpenDocuments(const AppleEvent *event, AppleEvent *, long) {
    AEDescList list;
    OSErr err = AEGetParamDesc(const_cast<AppleEvent *>(event), keyDirectObject, typeAEList, &list);
    if (err) return err;
    long count = 0;
    AECountItems(&list, &count);
    for (long i = 1; i <= count; i++) {
        FSSpec file;
        AEKeyword keyword;
        DescType type;
        Size size;
        if (AEGetNthPtr(&list, i, typeFSS, &keyword, &type, &file, sizeof file, &size) == noErr) DocWindow::Open(file);
    }
    AEDisposeDesc(&list);
    return noErr;
}

static pascal OSErr OpenApplication(const AppleEvent *, AppleEvent *, long) { return noErr; }

static pascal OSErr QuitApplication(const AppleEvent *, AppleEvent *, long) {
    Quit();
    return noErr;
}

static void InstallAppleEvents() {
    AEInstallEventHandler(kCoreEventClass, kAEOpenApplication, NewAEEventHandlerUPP(OpenApplication), 0, false);
    AEInstallEventHandler(kCoreEventClass, kAEOpenDocuments, NewAEEventHandlerUPP(OpenDocuments), 0, false);
    AEInstallEventHandler(kCoreEventClass, kAEQuitApplication, NewAEEventHandlerUPP(QuitApplication), 0, false);
}

int main() {
#if !TARGET_API_MAC_CARBON
    // Classic apps set up the Toolbox themselves; Carbon does it for them.
    MaxApplZone();
    for (int i = 0; i < 8; i++) MoreMasters();
    InitGraf(&qd.thePort);
    InitFonts();
    InitWindows();
    InitMenus();
    TEInit();
    InitDialogs(NULL);
#endif
    InitCursor();
    FlushEvents(everyEvent, 0);

    SetMenuBar(GetNewMBar(kMenuBar));
#if !TARGET_API_MAC_CARBON
    AppendResMenu(GetMenuHandle(kAppleMenu), 'DRVR');
#endif
    DrawMenuBar();
    InstallAppleEvents();

    while (!gQuit) {
        EventRecord e;
        if (WaitNextEvent(everyEvent, &e, DocWindow::SleepTicks(), NULL)) {
            switch (e.what) {
            case mouseDown:
                HandleMouse(e);
                break;
            case keyDown:
            case autoKey:
                HandleKey(e);
                break;
            case updateEvt:
                DocWindow::Update((WindowRef)e.message);
                break;
            case activateEvt:
                if (DocWindow *d = DocWindow::From((WindowRef)e.message)) d->Activate(e.modifiers & activeFlag);
                break;
            case kHighLevelEvent:
                AEProcessAppleEvent(&e);
                break;
            }
        }
        DocWindow::Tick();
    }
    return 0;
}
