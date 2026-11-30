// The palette library: palettes saved for reuse, one Immij palette JSON file each, in
// Application Support:Immij:Palettes, or Preferences:Immij:Palettes on systems before Mac OS 9
// that have no Application Support folder. The files are the modern app's PaletteLibrary format.
#pragma once
#include <Multiverse.h>
#include <vector>
#include "../Core/Palette.h"

struct SavedPalette {
    immij::Palette palette;
    FSSpec file;
};

/// Rereads the folder if it changed since the last look; true if the palettes may have changed.
bool RefreshLibrary();
/// The saved palettes, sorted by name.
const std::vector<SavedPalette> &Library();
/// Goes up each time the library is reread, for menus to know when to refill.
unsigned LibraryGeneration();

/// What a new sprite or Replace With can use: the built-in palettes, then the library's.
int PaletteChoiceCount();
immij::Palette PaletteChoice(int choice);

/// Fills a menu with the choices, the library after a divider; menu items map back to choices
/// with ChoiceForItem, -1 for the divider. `items` counts what the menu holds, since Carbon's
/// CountMenuItems isn't in Retro68's import library.
void FillPaletteMenu(MenuHandle menu, short &items, bool builtIns);
int ChoiceForItem(short item, bool builtIns);

/// Saves a palette, replacing a saved palette with the same name.
OSErr SaveToLibrary(const immij::Palette &p);
/// Moves a saved palette's file to the Trash, so it can be put back.
OSErr RemoveFromLibrary(int index);
