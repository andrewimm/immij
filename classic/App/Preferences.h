// Immij Preferences, in the system's Preferences folder: settings that hold for every window and
// between launches. For now, which grids are drawn.
#pragma once
#include <stdint.h>

/// The modern app's grid bits (kGridStageTiles and the rest), read on first use.
uint32_t Grids();
/// Changes them and saves them, quietly: failing to save only means forgetting.
void SetGrids(uint32_t grids);
