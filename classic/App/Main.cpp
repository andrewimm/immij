// Immij for classic Mac OS: the event loop, menus and Apple events.
// One source for three builds: 68k (System 7), PowerPC (Mac OS 9) and Carbon (Mac OS 9 and X).
// Written against Carbon's accessor functions throughout, which is what makes that possible.
#include <Multiverse.h>
#include "../Compat/Accessors.h"
#include "DocWindow.h"
#include "Files.h"
#include "Library.h"
#include "Clipboard.h"
#include "Preview.h"
#include <string.h>

enum { kMenuBar = 128, kAppleMenu = 128, kFileMenu = 129, kEditMenu = 130, kViewMenu = 131, kLayerMenu = 132, kFrameMenu = 133, kPaletteMenu = 134,
       kSpriteMenu = 135, kReplaceMenu = 136, kRemoveFromLibraryMenu = 137, kGuideSizeMenu = 139, kOnionBeforeMenu, kOnionAfterMenu,
       kPreviewScaleMenu = 146 };
enum { kAboutItem = 1 };
enum { kNewItem = 1, kOpenItem = 2, kCloseItem = 3, kSaveItem = 5, kSaveAsItem = 6, kExportItem = 7, kQuitItem = 9 };
enum { kCanvasSizeItem = 1, kFlipHorizontalItem = 3, kFlipVerticalItem };
enum { kUndoItem = 1, kRedoItem = 2, kCutItem = 4, kCopyItem, kPasteItem, kClearItem, kSelectAllItem = 9, kDeselectItem = 10 };
enum { kZoomInItem = 1, kZoomOutItem, kActualSizeItem, kZoomToFitItem, kShowGridsItem = 6, kStageGridItem, kPixelGridItem, kGuideSizeItem,
       kOnionSkinItem = 11, kOnionBeforeItem, kOnionAfterItem, kPreviewItem = 15, kPreviewScaleItem };
enum { kAddLayerItem = 1, kDuplicateLayerItem, kMergeDownItem, kDeleteLayerItem, kRenameLayerItem = 6, kHideLayerItem, kLockLayerItem,
       kLayerListStart = 10 };
enum { kEditColorItem = 1, kAddColorItem, kRemoveColorItem, kReplaceItem = 5, kLoadPaletteItem, kSaveToLibraryItem = 8,
       kRemoveFromLibraryItem, kExportGPLItem = 11, kExportHexItem, kTransparentItem = 14 };

/// Replace With and Remove From Library, refilled when the library's folder changes: the
/// modern app, or another copy of this one, may have changed it.
static void RefreshLibraryMenus() {
    static short replaceItems = 0, removeItems = 0;
    static unsigned filled = 0;
    RefreshLibrary();
    if (filled == LibraryGeneration()) return;
    filled = LibraryGeneration();
    FillPaletteMenu(GetMenuHandle(kReplaceMenu), replaceItems, true);
    FillPaletteMenu(GetMenuHandle(kRemoveFromLibraryMenu), removeItems, false);
}
enum { kAddFrameItem = 1, kDuplicateFrameItem, kDeleteFrameItem, kDurationItem = 5, kMoveLeftItem, kMoveRightItem, kPlayItem = 9,
       kPreviousItem, kNextItem };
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

static void SetItemText(short menu, short item, const char *prefix, const char *name) {
    Str255 text;
    SetPString(text, prefix);
    if (*name) AppendPString(text, " "), AppendPString(text, name);
    SetMenuItemText(GetMenuHandle(menu), item, text);
}

/// Menus reflect the front window just before they're shown.
static void UpdateMenus() {
    DocWindow *d = DocWindow::Front();
    RefreshLibraryMenus();
    for (short item : {kCloseItem, kSaveItem, kSaveAsItem, kExportItem}) Enable(kFileMenu, item, d);
    Enable(kViewMenu, 0, d);
    if (d) {
        // Checked as the modern app's toggles are: each shows its own state, under Show Grids.
        MenuHandle view = GetMenuHandle(kViewMenu);
        CheckMenuItem(view, kShowGridsItem, d->ShowsGrids());
        SetMenuItemText(view, kStageGridItem, d->IsTileLayer() ? "\pTile Grid" : "\pGuide Grid");
        CheckMenuItem(view, kStageGridItem, d->ShowsStageGrid());
        CheckMenuItem(view, kPixelGridItem, d->ShowsPixelGrid());
        Enable(kViewMenu, kGuideSizeItem, !d->IsTileLayer() && d->ShowsStageGrid());
        CheckMenuItem(view, kOnionSkinItem, d->ShowsOnionSkin());
        Enable(kViewMenu, kOnionBeforeItem, d->ShowsOnionSkin());
        Enable(kViewMenu, kOnionAfterItem, d->ShowsOnionSkin());
        for (short i = 0; i < immij::kGuideSizeCount; i++)
            CheckMenuItem(GetMenuHandle(kGuideSizeMenu), i + 1, immij::kGuideSizes[i] == d->GuideSize());
        SetMenuItemText(view, kPreviewItem, Preview::IsOpen() ? "\pHide Preview" : "\pShow Preview");
        for (short i = 1; i <= 4; i++) CheckMenuItem(GetMenuHandle(kPreviewScaleMenu), i, i == Preview::Scale());
        for (short i = 0; i <= immij::kOnionReach; i++) {
            CheckMenuItem(GetMenuHandle(kOnionBeforeMenu), i + 1, i == d->OnionBefore());
            CheckMenuItem(GetMenuHandle(kOnionAfterMenu), i + 1, i == d->OnionAfter());
        }
    }
    Enable(kFrameMenu, 0, d);
    Enable(kLayerMenu, 0, d);
    Enable(kPaletteMenu, 0, d);
    Enable(kSpriteMenu, 0, d);
    if (d) {
        immij::Editor &e = d->Edits();
        Enable(kPaletteMenu, kAddColorItem, e.doc.colors.size() < 256);
        Enable(kPaletteMenu, kRemoveColorItem, e.CanRemoveColor(e.foreground));
        CheckMenuItem(GetMenuHandle(kPaletteMenu), kTransparentItem, e.doc.isIndexZeroTransparent);
        Enable(kPaletteMenu, kRemoveFromLibraryItem, !Library().empty());
        Enable(kLayerMenu, kMergeDownItem, e.CanMergeDown());
        Enable(kLayerMenu, kDeleteLayerItem, e.CanDeleteLayer());
        const immij::Layer &l = e.doc.layers[e.layer];
        SetMenuItemText(GetMenuHandle(kLayerMenu), kHideLayerItem, l.isVisible() ? "\pHide Layer" : "\pShow Layer");
        SetMenuItemText(GetMenuHandle(kLayerMenu), kLockLayerItem, l.flags & immij::kLayerLocked ? "\pUnlock Layer" : "\pLock Layer");
        Enable(kFrameMenu, kDeleteFrameItem, e.CanDeleteFrame());
        Enable(kFrameMenu, kMoveLeftItem, e.frame > 0);
        Enable(kFrameMenu, kMoveRightItem, e.frame < (int)e.doc.frames.size() - 1);
        SetMenuItemText(GetMenuHandle(kFrameMenu), kPlayItem, d->IsPlaying() ? "\pStop" : "\pPlay");
    }

    // Undo and Redo name what they'd do. Without a selection, Cut, Copy and Clear take the whole
    // layer, as the modern app's do. A desk accessory in front gets the lot.
    // A desk accessory's window has a negative kind; the Preview isn't one.
    bool desk = !d && FrontWindow() && GetWindowKind(FrontWindow()) < 0;
    Enable(kEditMenu, kUndoItem, (d && d->Edits().CanUndo()) || desk);
    Enable(kEditMenu, kRedoItem, d && d->Edits().CanRedo());
    SetItemText(kEditMenu, kUndoItem, "Undo", d ? d->Edits().UndoName() : "");
    SetItemText(kEditMenu, kRedoItem, "Redo", d ? d->Edits().RedoName() : "");
    for (short item : {kCutItem, kCopyItem, kClearItem}) Enable(kEditMenu, item, desk || d);
    Enable(kEditMenu, kPasteItem, desk || (d && CanPaste()));
    Enable(kEditMenu, kSelectAllItem, d);
    Enable(kEditMenu, kDeselectItem, d && d->Edits().HasSelection());

    // The layers, top first, the one being drawn on checked.
    // Counted here: Carbon's name for CountMItems isn't in Retro68's import library.
    static short layerItems = 0;
    MenuHandle layers = GetMenuHandle(kLayerMenu);
    for (; layerItems > 0; layerItems--) DeleteMenuItem(layers, kLayerListStart);
    if (d) {
        const immij::Document &doc = d->Edits().doc;
        for (int i = (int)doc.layers.size() - 1; i >= 0; i--) {
            const immij::Layer &l = doc.layers[i];
            // Appended as a placeholder and then named, so characters in the name aren't
            // read as menu commands.
            AppendMenu(layers, "\px");
            short item = kLayerListStart + layerItems++;
            Str255 name;
            name[0] = (unsigned char)(l.name.empty() ? 0 : l.name.size());
            memcpy(name + 1, l.name.data(), name[0]);
            if (!name[0]) SetPString(name, "Untitled layer");
            if (!l.isVisible()) AppendPString(name, " (hidden)");
            else if (l.flags & immij::kLayerLocked) AppendPString(name, " (locked)");
            else if (l.isTiles()) AppendPString(name, " (tiles)");
            SetMenuItemText(layers, item, name);
            CheckMenuItem(layers, item, i == d->Edits().layer);
        }
    }
    DrawMenuBar();
}

static void OpenFromDialog() {
    FSSpec file;
    if (ChooseFileToOpen(&file)) DocWindow::Open(file);
    UpdateMenus();
}

/// Closes every window, asking about changes; stops if the person cancels.
static bool Quit() {
    while (DocWindow *d = DocWindow::First())
        if (!d->Close()) return false;
    gQuit = true;
    return true;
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
        if (item == kNewItem) DocWindow::New(), UpdateMenus();
        else if (item == kOpenItem) OpenFromDialog();
        else if (item == kCloseItem && d) d->Close(), UpdateMenus();
        else if (item == kSaveItem && d) d->Save(false);
        else if (item == kSaveAsItem && d) d->Save(true);
        else if (item == kExportItem && d) d->Export(), UpdateMenus();
        else if (item == kQuitItem) Quit();
        break;
    case kEditMenu:
        if (d && item == kUndoItem) d->Undo(false);
        else if (d && item == kRedoItem) d->Undo(true);
        else if (d && item == kCutItem) d->Cut();
        else if (d && item == kCopyItem) d->Copy();
        else if (d && item == kPasteItem) d->Paste();
        else if (d && item == kClearItem) d->ClearSelection();
        else if (d && item == kSelectAllItem) d->SelectAll();
        else if (d && item == kDeselectItem) d->Deselect();
#if !TARGET_API_MAC_CARBON
        // Desk accessories expect Undo, Cut, Copy, Paste and Clear at the classic positions.
        else if (!d) SystemEdit(item == kUndoItem ? 0 : item - 2);
#endif
        break;
    case kViewMenu:
        if (!d) break;
        if (item == kZoomInItem) d->ZoomBy(1);
        else if (item == kZoomOutItem) d->ZoomBy(-1);
        else if (item == kActualSizeItem) d->SetZoom(1);
        else if (item == kZoomToFitItem) d->ZoomToFit();
        else if (item == kShowGridsItem) d->SetShowsGrids(!d->ShowsGrids());
        else if (item == kStageGridItem) d->SetShowsStageGrid(!d->ShowsStageGrid());
        else if (item == kPixelGridItem) d->SetShowsPixelGrid(!d->ShowsPixelGrid());
        else if (item == kOnionSkinItem) d->SetShowsOnionSkin(!d->ShowsOnionSkin());
        else if (item == kPreviewItem) Preview::SetOpen(!Preview::IsOpen());
        break;
    case kPreviewScaleMenu:
        Preview::SetScale(item);
        break;
    case kGuideSizeMenu:
        if (d && item >= 1 && item <= immij::kGuideSizeCount) d->SetGuideSize(immij::kGuideSizes[item - 1]);
        break;
    case kOnionBeforeMenu:
        if (d) d->SetOnionReach(item - 1, d->OnionAfter());
        break;
    case kOnionAfterMenu:
        if (d) d->SetOnionReach(d->OnionBefore(), item - 1);
        break;
    case kReplaceMenu:
        if (d && ChoiceForItem(item, true) >= 0) d->ReplacePalette(PaletteChoice(ChoiceForItem(item, true)));
        break;
    case kRemoveFromLibraryMenu:
        if (OSErr err = RemoveFromLibrary(item - 1))
            ShowError("The palette couldn't be moved to the Trash.", err == wPrErr || err == vLckdErr ? "The disk is locked." : "The library folder may be locked.");
        UpdateMenus();
        break;
    case kSpriteMenu:
        if (d && item == kCanvasSizeItem) d->CanvasSize();
        else if (d && item == kFlipHorizontalItem) d->Flip(true);
        else if (d && item == kFlipVerticalItem) d->Flip(false);
        break;
    case kLayerMenu: {
        if (!d) break;
        immij::Editor &e = d->Edits();
        if (item >= kLayerListStart) d->SetLayer((int)e.doc.layers.size() - 1 - (item - kLayerListStart));
        else if (item == kRenameLayerItem) d->RenameLayer(e.layer);
        else {
            if (item == kAddLayerItem) e.AddLayer();
            else if (item == kDuplicateLayerItem) e.DuplicateLayer();
            else if (item == kMergeDownItem) e.MergeDown();
            else if (item == kDeleteLayerItem) e.DeleteLayer();
            else if (item == kHideLayerItem) e.SetLayerFlags(e.layer, e.doc.layers[e.layer].flags ^ immij::kLayerVisible);
            else if (item == kLockLayerItem) e.SetLayerFlags(e.layer, e.doc.layers[e.layer].flags ^ immij::kLayerLocked);
            d->Changed();
        }
        break;
    }
    case kFrameMenu: {
        if (!d) break;
        immij::Editor &e = d->Edits();
        if (item == kPlayItem) d->TogglePlaying();
        else if (item == kPreviousItem) d->Step(-1);
        else if (item == kNextItem) d->Step(1);
        else if (item == kDurationItem) d->EditDuration();
        else {
            if (item == kAddFrameItem) e.AddFrame(false);
            else if (item == kDuplicateFrameItem) e.AddFrame(true);
            else if (item == kDeleteFrameItem) e.DeleteFrame();
            else if (item == kMoveLeftItem) e.MoveFrame(e.frame, e.frame - 1);
            else if (item == kMoveRightItem) e.MoveFrame(e.frame, e.frame + 1);
            d->Changed();
        }
        break;
    }
    case kPaletteMenu: {
        if (!d) break;
        immij::Editor &e = d->Edits();
        if (item == kEditColorItem) d->EditColor(e.foreground);
        else if (item == kLoadPaletteItem) d->LoadPalette();
        else if (item == kSaveToLibraryItem) d->SaveToLibrary(), UpdateMenus();
        else if (item == kExportGPLItem || item == kExportHexItem) d->ExportPalette(item == kExportGPLItem);
        else {
            if (item == kAddColorItem) e.AddColor();
            else if (item == kRemoveColorItem) e.RemoveColor(e.foreground);
            else if (item == kTransparentItem) e.SetIndexZeroTransparent(!e.doc.isIndexZeroTransparent);
            d->Changed();
        }
        break;
    }
    }
    HiliteMenu(0);
}

static void HandleMouse(const EventRecord &e) {
    WindowRef window;
    short part = FindWindow(e.where, &window);
    DocWindow *d = DocWindow::From(window);
    if (Preview::Is(window)) return Preview::Click(e.where, part);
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
        short minWidth, minHeight;
        DocWindow::MinimumSize(&minWidth, &minHeight);
        SetRect(&limits, minWidth, minHeight, screen.bounds.right, screen.bounds.bottom);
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
        if (TrackGoAway(window, e.where) && d) d->Close(), UpdateMenus();
        break;
    case inContent:
        // The front document, even with the Preview floating over it, takes the click.
        if (!d || d != DocWindow::Front()) SelectWindow(window);
        else d->Click(e.where, e.modifiers, e.when);
        break;
    }
}

static void HandleKey(const EventRecord &e) {
    char c = (char)(e.message & charCodeMask);
    DocWindow *d = DocWindow::Front();
    // Save As and Redo have no menu keys of their own; Command-Shift is what later Mac apps
    // settled on.
    // Command-Option-D and -F duplicate and add frames, as in the modern app. Option changes the
    // character a key types, so these go by key code.
    if ((e.modifiers & cmdKey) && (e.modifiers & optionKey) && d) {
        int code = (int)((e.message & keyCodeMask) >> 8);
        if (code == 0x02 || code == 0x03) {
            d->Edits().AddFrame(code == 0x02);
            d->Changed();
        }
        return;
    }
    if ((e.modifiers & cmdKey) && (e.modifiers & shiftKey)) {
        if (d && (c | 0x20) == 's') d->Save(true);
        else if (d && (c | 0x20) == 'z') d->Undo(true);
        return;
    }
    if (e.modifiers & cmdKey) {
        if (c == '=') c = '+';  // the unshifted + key
        UpdateMenus();
        DoMenu(MenuKey(c));
        return;
    }
    if (d) d->Key(c, e.modifiers);
}

/// A crosshair over a canvas, the arrow everywhere else.
static void AdjustCursor(Point where) {
    WindowRef w;
    DocWindow *d = FindWindow(where, &w) == inContent && DocWindow::From(w) == DocWindow::Front() ? DocWindow::From(w) : nullptr;
    if (d && d->IsOverCanvas(where)) {
        static CursHandle cross = GetCursor(crossCursor);
        if (cross) SetCursor(*cross);
    } else {
        InitCursor();
    }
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
    UpdateMenus();
    AEDisposeDesc(&list);
    return noErr;
}

static pascal OSErr OpenApplication(const AppleEvent *, AppleEvent *, long) { return noErr; }

static pascal OSErr QuitApplication(const AppleEvent *, AppleEvent *, long) {
    return Quit() ? (OSErr)noErr : (OSErr)userCanceledErr;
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
    // Under Aqua, Quit lives in the application menu, which the system provides and which sends
    // the quit Apple event; File > Quit and the line above it go.
    if (HasAquaMenus()) {
        DeleteMenuItem(GetMenuHandle(kFileMenu), kQuitItem);
        DeleteMenuItem(GetMenuHandle(kFileMenu), kQuitItem - 1);
    }
    // Palette's submenus, filled from the library.
    InsertMenu(GetMenu(kReplaceMenu), -1 /* hierMenu */);
    InsertMenu(GetMenu(kRemoveFromLibraryMenu), -1);
    for (short id : {kGuideSizeMenu, kOnionBeforeMenu, kOnionAfterMenu, kPreviewScaleMenu}) InsertMenu(GetMenu(id), -1);
    RefreshLibraryMenus();
#if !TARGET_API_MAC_CARBON
    AppendResMenu(GetMenuHandle(kAppleMenu), 'DRVR');
#endif
    DrawMenuBar();
    InstallAppleEvents();
    Preview::Start();

    while (!gQuit) {
        EventRecord e;
        bool got = WaitNextEvent(everyEvent, &e, DocWindow::SleepTicks(), NULL);
        AdjustCursor(e.where);
        if (got) {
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
            case osEvt:
                // Going to the background, or coming back: the app deactivates its own windows.
                if ((e.message >> 24 & 0xFF) == 1 /* suspendResumeMessage */) Preview::Suspend(!(e.message & 1 /* resumeFlag */));
                break;
            case activateEvt:
                if (DocWindow *d = DocWindow::From((WindowRef)e.message)) d->Activate(e.modifiers & activeFlag);
                // The menu bar follows the front window.
                UpdateMenus();
                break;
            case kHighLevelEvent:
                AEProcessAppleEvent(&e);
                break;
            }
        }
        // Whatever happened, the Preview floats in front, and only the front document is active.
        Preview::KeepInFront();
        DocWindow::Tick();
    }
    return 0;
}
