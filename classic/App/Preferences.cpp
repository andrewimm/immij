#include "Preferences.h"
#include <Multiverse.h>
#include "../Core/View.h"
#include "Files.h"

using immij::ExportOptions;

static const OSType kPreferencesType = 'pref';
static bool gLoaded;
// The modern app's grids, except that 68k Macs start without the pixel grid: grids draw the
// canvas in full color, which costs a 68k Mac on every stroke. One choice in the View menu turns
// it on, and it's remembered from then on.
#if defined(__m68k__)
static uint32_t gGrids = immij::kGridsStandard & ~immij::kGridStagePixels;
#else
static uint32_t gGrids = immij::kGridsStandard;
#endif
static ExportOptions gExport;
static PreviewChoices gPreview;

static bool PreferencesFile(FSSpec &file) {
    short vRefNum;
    long dirID;
    if (FindFolder(-32768 /* kOnSystemDisk */, 'pref', true, &vRefNum, &dirID)) return false;
    OSErr err = FSMakeFSSpec(vRefNum, dirID, "\pImmij Preferences", &file);
    return err == noErr || err == fnfErr;
}

// The file: the grids as a big-endian 32-bit number, then the export choices a byte each:
// format, scale, layout, sheet columns, spacing, margin, tile columns, maps, all frames; then the
// Preview window: open, scale, placed, and its left and top as big-endian 16-bit numbers. Older
// files stop sooner; anything out of range reads as the default.
enum { kExportBytes = 9, kPreviewBytes = 7 };

static int Within(int v, int lo, int hi, int otherwise) { return v >= lo && v <= hi ? v : otherwise; }

static void Load() {
    if (gLoaded) return;
    gLoaded = true;
    FSSpec file;
    immij::Bytes d;
    if (!PreferencesFile(file) || ReadWholeFile(file, d) != noErr || d.size() < 4) return;
    gGrids = (uint32_t)d[0] << 24 | (uint32_t)d[1] << 16 | (uint32_t)d[2] << 8 | d[3];
    if (d.size() < 4 + kExportBytes) return;
    const uint8_t *e = &d[4];
    ExportOptions o;
    o.format = (immij::ExportFormat)Within(e[0], 0, immij::kExportFormatCount - 1, immij::kExportPNG);
    o.scale = Within(e[1], 1, 16, 1);
    o.sheet.layout = (immij::SheetLayout)Within(e[2], 0, 2, immij::kSheetHorizontal);
    o.sheet.columns = Within(e[3], 1, 64, 4);
    o.sheet.spacing = Within(e[4], 0, 32, 0);
    o.sheet.margin = Within(e[5], 0, 32, 0);
    o.tileColumns = Within(e[6], 1, 64, 16);
    o.maps = (immij::MapFormat)Within(e[7], 0, 1, immij::kMapTiled);
    o.allFrames = e[8] == 1;
    gExport = o;
    if (d.size() < 4 + kExportBytes + kPreviewBytes) return;
    const uint8_t *v = &d[4 + kExportBytes];
    gPreview.open = v[0] == 1;
    gPreview.scale = Within(v[1], 1, 4, 2);
    gPreview.placed = v[2] == 1;
    gPreview.left = (short)(v[3] << 8 | v[4]);
    gPreview.top = (short)(v[5] << 8 | v[6]);
}

static void Save() {
    FSSpec file;
    if (!PreferencesFile(file)) return;
    const ExportOptions &o = gExport;
    immij::Bytes d = {(uint8_t)(gGrids >> 24), (uint8_t)(gGrids >> 16), (uint8_t)(gGrids >> 8), (uint8_t)gGrids,
                      (uint8_t)o.format, (uint8_t)o.scale, (uint8_t)o.sheet.layout, (uint8_t)o.sheet.columns, (uint8_t)o.sheet.spacing,
                      (uint8_t)o.sheet.margin, (uint8_t)o.tileColumns, (uint8_t)o.maps, (uint8_t)o.allFrames,
                      (uint8_t)gPreview.open, (uint8_t)gPreview.scale, (uint8_t)gPreview.placed, (uint8_t)(gPreview.left >> 8),
                      (uint8_t)gPreview.left, (uint8_t)(gPreview.top >> 8), (uint8_t)gPreview.top};
    SaveWholeFile(file, d, kPreferencesType, kCreator);
}

uint32_t Grids() {
    Load();
    return gGrids;
}

void SetGrids(uint32_t grids) {
    Load();
    if (grids == gGrids) return;
    gGrids = grids;
    Save();
}

ExportOptions ExportChoices() {
    Load();
    return gExport;
}

void SetExportChoices(const ExportOptions &chosen) {
    Load();
    ExportOptions o = chosen;
    o.frame = 0;
    const ExportOptions &g = gExport;
    if (o.format == g.format && o.scale == g.scale && o.sheet.layout == g.sheet.layout && o.sheet.columns == g.sheet.columns &&
        o.sheet.spacing == g.sheet.spacing && o.sheet.margin == g.sheet.margin && o.tileColumns == g.tileColumns && o.maps == g.maps &&
        o.allFrames == g.allFrames)
        return;
    gExport = o;
    Save();
}

PreviewChoices PreviewPlace() {
    Load();
    return gPreview;
}

void SetPreviewPlace(const PreviewChoices &p) {
    Load();
    const PreviewChoices &g = gPreview;
    if (p.open == g.open && p.scale == g.scale && p.placed == g.placed && p.left == g.left && p.top == g.top) return;
    gPreview = p;
    Save();
}
