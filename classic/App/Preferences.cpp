#include "Preferences.h"
#include <Multiverse.h>
#include "../Core/View.h"
#include "Files.h"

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

static bool PreferencesFile(FSSpec &file) {
    short vRefNum;
    long dirID;
    if (FindFolder(-32768 /* kOnSystemDisk */, 'pref', true, &vRefNum, &dirID)) return false;
    OSErr err = FSMakeFSSpec(vRefNum, dirID, "\pImmij Preferences", &file);
    return err == noErr || err == fnfErr;
}

uint32_t Grids() {
    if (gLoaded) return gGrids;
    gLoaded = true;
    FSSpec file;
    immij::Bytes data;
    if (PreferencesFile(file) && ReadWholeFile(file, data) == noErr && data.size() >= 4)
        gGrids = (uint32_t)data[0] << 24 | (uint32_t)data[1] << 16 | (uint32_t)data[2] << 8 | data[3];
    return gGrids;
}

void SetGrids(uint32_t grids) {
    Grids();
    if (grids == gGrids) return;
    gGrids = grids;
    FSSpec file;
    if (!PreferencesFile(file)) return;
    immij::Bytes data = {(uint8_t)(grids >> 24), (uint8_t)(grids >> 16), (uint8_t)(grids >> 8), (uint8_t)grids};
    SaveWholeFile(file, data, kPreferencesType, kCreator);
}
