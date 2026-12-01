// Immij Preferences, in the system's Preferences folder: settings that hold for every window and
// between launches. Which grids are drawn, the last export's choices, and the Preview window.
#pragma once
#include <stdint.h>
#include "../Core/Export.h"

/// The modern app's grid bits (kGridStageTiles and the rest), read on first use.
uint32_t Grids();
/// Changes them and saves them, quietly: failing to save only means forgetting.
void SetGrids(uint32_t grids);

/// Export's last choices, everything but the frame, which is the window's.
immij::ExportOptions ExportChoices();
void SetExportChoices(const immij::ExportOptions &o);

/// The Preview window: open, its scale, and where its top left was, in global coordinates.
struct PreviewChoices {
    bool open = false;
    int scale = 2;
    bool placed = false;  // false until it's first been put somewhere
    short left = 0, top = 0;
};
PreviewChoices PreviewPlace();
void SetPreviewPlace(const PreviewChoices &p);
