#include "ExportDialog.h"
#include "../Compat/Accessors.h"
#include "../Core/MacRoman.h"
#include "Files.h"
#include "Preferences.h"
#include <algorithm>
#include <stdio.h>
#include <string.h>

using namespace immij;

enum {
    kExportItem = 1, kCancelItem, kFormatItem = 4, kSummaryItem, kScaleItem = 7, kOutputItem,
    kSheetFirst = 9, kLayoutItem = 10, kSheetColumnsLabel, kSheetColumnsItem, kSpacingLabel, kSpacingItem, kMarginLabel, kMarginItem,
    kTilesFirst = 17, kMapsItem = 18, kTileColumnsLabel, kTileColumnsItem, kAllFramesItem, kTileCountItem
};
enum { kFormatMenu = 142, kScaleMenu, kLayoutMenu, kMapsMenu };

static const int kScales[] = {1, 2, 3, 4, 5, 6, 8, 10, 16};
static const int kScaleCount = 9;

/// What each format does, as the modern app says it.
static const char *const kSummaries[kExportFormatCount] = {
    "Current frame. Keeps the palette and index numbers.",
    "Current frame in full color, for tools that don't read indexed PNGs.",
    "Current frame in full color, LZW compressed.",
    "All frames, looping. Frame times round to 10 ms.",
    "All frames, looping, with exact frame times.",
    "One indexed PNG per frame.",
    "All frames in one indexed PNG, plus Aseprite-style JSON with positions and durations.",
    "Every tile in one indexed PNG, and maps of the tile layers. Pixel layers aren't included.",
};

static ControlHandle Control(DialogPtr d, short item) {
    short type;
    Handle h;
    Rect box;
    GetDialogItem(d, item, &type, &h, &box);
    return (ControlHandle)h;
}

static void SetText(DialogPtr d, short item, const char *text) {
    short type;
    Handle h;
    Rect box;
    GetDialogItem(d, item, &type, &h, &box);
    Str255 s;
    SetPString(s, text);
    SetDialogItemText(h, s);
}

static void Show(DialogPtr d, short first, short last, bool on) {
    for (short i = first; i <= last; i++) {
        if (on) ShowDialogItem(d, i);
        else HideDialogItem(d, i);
    }
}

static void EnableMenuItemIf(MenuHandle m, short item, bool on) {
#if TARGET_API_MAC_CARBON
    if (on) EnableMenuItem(m, item);
    else DisableMenuItem(m, item);
#else
    if (on) EnableItem(m, item);
    else DisableItem(m, item);
#endif
}

/// A number from a field, kept within the range the modern app's steppers allow; `ok` false
/// if it isn't a number in range.
static int Field(DialogPtr d, short item, int lo, int hi, bool &ok) {
    long n = ItemNumber(d, item);
    if (n < lo || n > hi) {
        ok = false;
        return n < lo ? lo : hi;
    }
    return (int)n;
}

/// The dialog's choices, and which field is wrong if any.
static ExportOptions Read(DialogPtr d, const Document &doc, short &bad) {
    ExportOptions o;
    o.format = (ExportFormat)(GetControlValue(Control(d, kFormatItem)) - 1);
    if (!CanExport(doc, o.format)) o.format = kExportPNG;
    o.scale = kScales[GetControlValue(Control(d, kScaleItem)) - 1];
    o.sheet.layout = (SheetLayout)(GetControlValue(Control(d, kLayoutItem)) - 1);
    o.maps = (MapFormat)(GetControlValue(Control(d, kMapsItem)) - 1);
    o.allFrames = GetControlValue(Control(d, kAllFramesItem));
    bad = 0;
    bool ok = true;
    auto field = [&](short item, int lo, int hi) {
        bool fine = true;
        int v = Field(d, item, lo, hi, fine);
        if (!fine && !bad) bad = item;
        ok = ok && fine;
        return v;
    };
    if (o.format == kExportSheet) {
        bool ignored = true;
        if (o.sheet.layout == kSheetGrid) o.sheet.columns = field(kSheetColumnsItem, 1, 64);
        else o.sheet.columns = Field(d, kSheetColumnsItem, 1, 64, ignored);
        o.sheet.spacing = field(kSpacingItem, 0, 32);
        o.sheet.margin = field(kMarginItem, 0, 32);
    } else {
        bool ignored = true;
        o.sheet.columns = Field(d, kSheetColumnsItem, 1, 64, ignored);
        o.sheet.spacing = Field(d, kSpacingItem, 0, 32, ignored);
        o.sheet.margin = Field(d, kMarginItem, 0, 32, ignored);
    }
    if (o.format == kExportTiles) {
        o.tileColumns = field(kTileColumnsItem, 1, 64);
    } else {
        bool ignored = true;
        o.tileColumns = Field(d, kTileColumnsItem, 1, 64, ignored);
    }
    return o;
}

/// Shows the options the format has, what it does and how big it comes out.
static void Refresh(DialogPtr d, const Document &doc, ExportFormat &shown) {
    short bad;
    ExportOptions o = Read(d, doc, bad);
    bool sheet = o.format == kExportSheet, tiles = o.format == kExportTiles;
    if (o.format != shown) {
        // Hidden first, so the two groups never overlap on screen.
        Show(d, kSheetFirst, kMarginItem, false);
        Show(d, kTilesFirst, kTileCountItem, false);
        if (sheet) {
            Show(d, kSheetFirst, kMarginItem, true);
            SelectDialogItemText(d, kSpacingItem, 0, 32767);
        }
        if (tiles) {
            Show(d, kTilesFirst, kTileCountItem, true);
            SelectDialogItemText(d, kTileColumnsItem, 0, 32767);
        }
        SetText(d, kSummaryItem, kSummaries[o.format]);
        shown = o.format;
    }
    // A sheet's columns only matter in a grid; one frame can't be split across maps.
    if (sheet) Show(d, kSheetColumnsLabel, kSheetColumnsItem, o.sheet.layout == kSheetGrid);
    if (tiles) {
        Show(d, kAllFramesItem, kAllFramesItem, doc.frames.size() > 1);
        char count[64];
        snprintf(count, sizeof count, "%d tiles, counting the empty one", (int)doc.tileset.tiles.size());
        SetText(d, kTileCountItem, count);
    }
    int w, h;
    ExportSize(doc, o, w, h);
    bool fits = w >= 1 && w <= 4096 && h >= 1 && h <= 4096;
    char text[96];
    if (w == 0) snprintf(text, sizeof text, "Output: too large");
    else snprintf(text, sizeof text, fits ? "Output: %d x %d pixels" : "Output: %d x %d pixels is too large", w, h);
    SetText(d, kOutputItem, text);
    HiliteControl(Control(d, kExportItem), fits ? 0 : 255);
}

bool AskExport(const Document &doc, ExportOptions &chosen) {
    // In the menu list, where a pop-up looks first: under Carbon, GetMenu makes a new menu each
    // time, which the pop-up would otherwise read afresh.
    static bool inserted;
    if (!inserted) {
        for (short id = kFormatMenu; id <= kMapsMenu; id++) InsertMenu(GetMenu(id), -1 /* hierMenu */);
        inserted = true;
    }
    EnableMenuItemIf(GetMenuHandle(kFormatMenu), kExportTiles + 1, doc.hasTiles());

    ExportOptions o = ExportChoices();
    o.frame = chosen.frame;
    if (!CanExport(doc, o.format)) o.format = kExportPNG;
    DialogPtr d = GetNewDialog(137, NULL, (WindowRef)-1);
    if (!d) return false;
    SetControlValue(Control(d, kFormatItem), (short)(o.format + 1));
    short scale = 1;
    for (short i = 0; i < kScaleCount; i++)
        if (kScales[i] == o.scale) scale = i + 1;
    SetControlValue(Control(d, kScaleItem), scale);
    SetControlValue(Control(d, kLayoutItem), (short)(o.sheet.layout + 1));
    SetControlValue(Control(d, kMapsItem), (short)(o.maps + 1));
    SetControlValue(Control(d, kAllFramesItem), o.allFrames);
    SetItemNumber(d, kSheetColumnsItem, o.sheet.columns);
    SetItemNumber(d, kSpacingItem, o.sheet.spacing);
    SetItemNumber(d, kMarginItem, o.sheet.margin);
    SetItemNumber(d, kTileColumnsItem, o.tileColumns);
    ExportFormat shown = (ExportFormat)-1;
    Refresh(d, doc, shown);
    InitCursor();
    bool ok = false;
    for (;;) {
        short hit = 0;
        ModalDialog(AlertFilter(kCancelItem), &hit);
        if (hit == kCancelItem) break;
        if (hit == kAllFramesItem) SetControlValue(Control(d, kAllFramesItem), !GetControlValue(Control(d, kAllFramesItem)));
        if (hit == kExportItem) {
            short bad;
            ExportOptions now = Read(d, doc, bad);
            int w, h;
            ExportSize(doc, now, w, h);
            if (bad || w < 1 || w > 4096 || h < 1 || h > 4096) {
                // A number out of range, or a picture too big to make: point at what's wrong.
                SysBeep(10);
                if (bad) SelectDialogItemText(d, bad, 0, 32767);
                continue;
            }
            now.frame = o.frame;
            chosen = now;
            ok = true;
            break;
        }
        Refresh(d, doc, shown);
        // Choosing Grid shows Columns, ready to type in.
        if (hit == kLayoutItem && GetControlValue(Control(d, kLayoutItem)) - 1 == kSheetGrid) SelectDialogItemText(d, kSheetColumnsItem, 0, 32767);
    }
    DisposeDialog(d);
    if (ok) SetExportChoices(chosen);
    return ok;
}

// MARK: Writing

/// Mac file types, so a double-click opens each in something that reads it: PictureViewer for
/// pictures, SimpleText for text.
static void TypeOf(FileKind k, OSType &type, OSType &creator) {
    switch (k) {
    case kFilePNG: type = 'PNGf', creator = 'ogle'; break;
    case kFileGIF: type = 'GIFf', creator = 'ogle'; break;
    case kFileTIFF: type = 'TIFF', creator = 'ogle'; break;
    default: type = kTextType, creator = kTextCreator; break;
    }
}

static Bytes PascalBytes(ConstStr255Param s) { return Bytes(s + 1, s + 1 + s[0]); }

static void ToPascal(const Bytes &b, Str255 out) {
    size_t n = b.size() < 255 ? b.size() : 255;
    out[0] = (unsigned char)n;
    memcpy(out + 1, b.data(), n);
}

static bool EndsWith(const Bytes &b, const Bytes &end) {
    return b.size() >= end.size() && std::equal(end.begin(), end.end(), b.end() - end.size());
}

/// The sprite's name without its .imj, as the base for exported names.
static Bytes BaseName(ConstStr255Param name) {
    Bytes b = PascalBytes(name);
    if (b.size() > 4) {
        Bytes tail(b.end() - 4, b.end());
        for (uint8_t &c : tail) c = (uint8_t)(c >= 'A' && c <= 'Z' ? c + 32 : c);
        if (tail == Bytes({'.', 'i', 'm', 'j'})) b.resize(b.size() - 4);
    }
    if (b.empty()) b = {'s', 'p', 'r', 'i', 't', 'e'};
    return b;
}

static std::vector<ExportFile> Files(const Document &doc, const ExportOptions &o, const Bytes &macRomanBase) {
    return Export(doc, o, UTF8FromMacRoman(macRomanBase));
}

/// A Mac OS volume holds names of 31 bytes at most: the base shortens until every name fits.
static Bytes Fitted(const Document &doc, const ExportOptions &o, Bytes base) {
    for (;;) {
        size_t longest = 0;
        for (const ExportFile &f : Files(doc, o, base)) {
            size_t n = MacRomanFromUTF8(f.name).size();
            longest = n > longest ? n : longest;
        }
        if (longest <= 31 || base.size() <= 1) return base;
        base.resize(base.size() - (longest - 31 < base.size() - 1 ? longest - 31 : base.size() - 1));
    }
}

static const char *Problem(OSErr err) {
    return err == dskFulErr ? "The disk is full." : err == wPrErr || err == vLckdErr ? "The disk is locked." : err == memFullErr ? "There isn't enough memory."
                                                                                                                                : "Try saving it somewhere else.";
}

const char *ExportFiles(const Document &doc, const ExportOptions &o, ConstStr255Param spriteName) {
    static char said[64];
    Bytes base = Fitted(doc, o, BaseName(spriteName));
    std::vector<ExportFile> files = Files(doc, o, base);
    if (files.empty()) {
        ShowError("The export couldn't be made.", "The picture would be larger than 4096 pixels on a side.");
        return nullptr;
    }
    Str255 first;
    ToPascal(MacRomanFromUTF8(files[0].name), first);
    OSType type, creator;
    TypeOf(files[0].kind, type, creator);
    FSSpec spec;
    if (files.size() == 1) {
        if (!ChooseFileToSave(first, &spec, "Export as:", type, creator)) return nullptr;
        OSErr err = SaveWholeFile(spec, files[0].data, type, creator);
        if (err) {
            ShowError("The export couldn't be saved.", Problem(err));
            return nullptr;
        }
        snprintf(said, sizeof said, "Exported %.*s", spec.name[0], (const char *)spec.name + 1);
        return said;
    }

    // Several: the first's name, as chosen, names the rest. Choosing "hero_01.png" for a
    // sequence makes hero_02.png and so on; any other name is taken as the base.
    char prompt[64];
    snprintf(prompt, sizeof prompt, "Export %d files, starting with:", (int)files.size());
    if (!ChooseFileToSave(first, &spec, prompt, type, creator)) return nullptr;
    Bytes chosen = PascalBytes(spec.name), suffix(files[0].name.begin() + base.size(), files[0].name.end());
    Bytes newBase = chosen;
    if (EndsWith(chosen, suffix)) newBase.resize(chosen.size() - suffix.size());
    else if (EndsWith(chosen, Bytes({'.', 'p', 'n', 'g'}))) newBase.resize(chosen.size() - 4);
    if (newBase.empty()) newBase = base;
    if (newBase != base) {
        base = Fitted(doc, o, newBase);
        files = Files(doc, o, base);
    }
    // The Save dialog asked about the first; ask once about any others already there.
    std::vector<FSSpec> specs(files.size());
    int existing = 0;
    for (size_t i = 0; i < files.size(); i++) {
        Str255 n;
        ToPascal(MacRomanFromUTF8(files[i].name), n);
        OSErr err = FSMakeFSSpec(spec.vRefNum, spec.parID, n, &specs[i]);
        if (err == noErr && i > 0) existing++;
        else if (err != noErr && err != fnfErr) {
            ShowError("The export couldn't be saved.", Problem(err));
            return nullptr;
        }
    }
    if (existing) {
        char howMany[64];
        snprintf(howMany, sizeof howMany, existing == 1 ? "Another file already exists." : "%d other files already exist.", existing);
        if (!AskReplaceFiles(howMany)) return nullptr;
    }
    for (size_t i = 0; i < files.size(); i++) {
        TypeOf(files[i].kind, type, creator);
        OSErr err = SaveWholeFile(specs[i], files[i].data, type, creator);
        if (err) {
            ShowError("The export couldn't be saved.", Problem(err));
            return nullptr;
        }
    }
    snprintf(said, sizeof said, "Exported %d files", (int)files.size());
    return said;
}
