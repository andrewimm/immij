// Immij Preferences, in the system's Preferences folder: settings that hold for every window and
// between launches. Which grids are drawn, and the last export's choices.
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
