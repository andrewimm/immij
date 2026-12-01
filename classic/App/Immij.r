/* Immij's resources, compiled by Rez into the app's resource fork.
   Text here is Mac OS Roman: Rez copies bytes as they are, so anything beyond ASCII is written as
   an escape, like \0xC9 for the ellipsis. Lines break with \r, the classic Mac's return. */
#include "Processes.r"
#include "Menus.r"
#include "Dialogs.r"
#include "Finder.r"
#include "MacTypes.r"

/* Memory, and which events the app takes: Apple events, so the Finder can open documents. */
resource 'SIZE' (-1) {
    reserved,
    acceptSuspendResumeEvents,
    reserved,
    canBackground,
    doesActivateOnFGSwitch,
    backgroundAndForeground,
    dontGetFrontClicks,
    ignoreChildDiedEvents,
    is32BitCompatible,
    isHighLevelEventAware,
    onlyLocalHLEvents,
    notStationeryAware,
    dontUseTextEditServices,
    reserved,
    reserved,
    reserved,
    8 * 1024 * 1024,
    3 * 1024 * 1024
};

resource 'MBAR' (128) { { 128, 129, 130, 131, 135, 132, 133, 134 } };

resource 'MENU' (128) {
    128, textMenuProc, 0x7FFFFFFD, enabled, apple,
    {
        "About Immij\0xC9", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (129) {
    129, textMenuProc, allEnabled, enabled, "File",
    {
        "New\0xC9", noIcon, "N", noMark, plain;
        "Open\0xC9", noIcon, "O", noMark, plain;
        "Close", noIcon, "W", noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Save", noIcon, "S", noMark, plain;
        "Save As\0xC9", noIcon, noKey, noMark, plain;
        "Export\0xC9", noIcon, "E", noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Quit", noIcon, "Q", noMark, plain
    }
};

/* Undo and Redo name the step; Cut, Copy and Paste are for desk accessories until selections. */
resource 'MENU' (130) {
    130, textMenuProc, 0x7FFFFFFF, enabled, "Edit",
    {
        "Undo", noIcon, "Z", noMark, plain;
        "Redo", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Cut", noIcon, "X", noMark, plain;
        "Copy", noIcon, "C", noMark, plain;
        "Paste", noIcon, "V", noMark, plain;
        "Clear", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Select All", noIcon, "A", noMark, plain;
        "Deselect", noIcon, "D", noMark, plain
    }
};

resource 'MENU' (131) {
    131, textMenuProc, allEnabled, enabled, "View",
    {
        "Zoom In", noIcon, "+", noMark, plain;
        "Zoom Out", noIcon, "-", noMark, plain;
        "Actual Size", noIcon, "1", noMark, plain;
        "Zoom to Fit", noIcon, "0", noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Show Grids", noIcon, "'", noMark, plain;
        "Guide Grid", noIcon, noKey, noMark, plain;  /* Tile Grid on a tile layer */
        "Pixel Grid", noIcon, noKey, noMark, plain;
        "Guide Size", noIcon, "\0x1B", "\0x8B", plain;  /* MENU 139 */
        "-", noIcon, noKey, noMark, plain;
        "Onion Skin", noIcon, noKey, noMark, plain;
        "Onion Before", noIcon, "\0x1B", "\0x8C", plain;  /* MENU 140 */
        "Onion After", noIcon, "\0x1B", "\0x8D", plain;  /* MENU 141 */
        "-", noIcon, noKey, noMark, plain;
        "Show Preview", noIcon, noKey, noMark, plain;  /* or Hide Preview */
        "Preview Scale", noIcon, "\0x1B", "\0x92", plain  /* MENU 146 */
    }
};

resource 'MENU' (146) {
    146, textMenuProc, allEnabled, enabled, "Preview Scale",
    {
        "100%", noIcon, noKey, noMark, plain;
        "200%", noIcon, noKey, noMark, plain;
        "300%", noIcon, noKey, noMark, plain;
        "400%", noIcon, noKey, noMark, plain
    }
};

/* The View menu's submenus: guide spacing, as the modern app offers it, and how many frames
   onion skins reach back and ahead. */
resource 'MENU' (139) {
    139, textMenuProc, allEnabled, enabled, "Guide Size",
    {
        "8", noIcon, noKey, noMark, plain;
        "16", noIcon, noKey, noMark, plain;
        "24", noIcon, noKey, noMark, plain;
        "32", noIcon, noKey, noMark, plain;
        "48", noIcon, noKey, noMark, plain;
        "64", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (140) {
    140, textMenuProc, allEnabled, enabled, "Onion Before",
    {
        "None", noIcon, noKey, noMark, plain;
        "1 Frame", noIcon, noKey, noMark, plain;
        "2 Frames", noIcon, noKey, noMark, plain;
        "3 Frames", noIcon, noKey, noMark, plain;
        "4 Frames", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (141) {
    141, textMenuProc, allEnabled, enabled, "Onion After",
    {
        "None", noIcon, noKey, noMark, plain;
        "1 Frame", noIcon, noKey, noMark, plain;
        "2 Frames", noIcon, noKey, noMark, plain;
        "3 Frames", noIcon, noKey, noMark, plain;
        "4 Frames", noIcon, noKey, noMark, plain
    }
};

/* The commands, then the front window's layers, top first. */
resource 'MENU' (132) {
    132, textMenuProc, allEnabled, enabled, "Layer",
    {
        "Add Layer", noIcon, noKey, noMark, plain;
        "Duplicate Layer", noIcon, "J", noMark, plain;
        "Merge Down", noIcon, noKey, noMark, plain;
        "Delete Layer", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Rename Layer\0xC9", noIcon, noKey, noMark, plain;
        "Hide Layer", noIcon, noKey, noMark, plain;
        "Lock Layer", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (133) {
    133, textMenuProc, allEnabled, enabled, "Frame",
    {
        "Add Frame", noIcon, noKey, noMark, plain;
        "Duplicate Frame", noIcon, noKey, noMark, plain;
        "Delete Frame", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Duration\0xC9", noIcon, noKey, noMark, plain;
        "Move Left", noIcon, noKey, noMark, plain;
        "Move Right", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Play", noIcon, noKey, noMark, plain;
        "Previous Frame", noIcon, noKey, noMark, plain;
        "Next Frame", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (135) {
    135, textMenuProc, allEnabled, enabled, "Sprite",
    {
        "Canvas Size\0xC9", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Flip Horizontal", noIcon, noKey, noMark, plain;
        "Flip Vertical", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (134) {
    134, textMenuProc, allEnabled, enabled, "Palette",
    {
        "Edit Color\0xC9", noIcon, noKey, noMark, plain;
        "Add Color", noIcon, noKey, noMark, plain;
        "Remove Color", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Replace With", noIcon, "\0x1B", "\0x88", plain;  /* the submenu, MENU 136 */
        "Load Palette\0xC9", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Save to Library\0xC9", noIcon, noKey, noMark, plain;
        "Remove From Library", noIcon, "\0x1B", "\0x89", plain;  /* MENU 137 */
        "-", noIcon, noKey, noMark, plain;
        "Export as GPL\0xC9", noIcon, noKey, noMark, plain;
        "Export as Hex\0xC9", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Index 0 Is Transparent", noIcon, noKey, noMark, plain
    }
};

/* Palette > Replace With: the built-in palettes, then the library's; filled in by the app. */
resource 'MENU' (136) {
    136, textMenuProc, allEnabled, enabled, "Replace With",
    {
    }
};

/* Palette > Remove From Library: the library's palettes. */
resource 'MENU' (137) {
    137, textMenuProc, allEnabled, enabled, "Remove From Library",
    {
    }
};

/* New Sprite's palette pop-up: the same choices as Replace With. */
resource 'MENU' (138) {
    138, textMenuProc, allEnabled, enabled, "Palette",
    {
    }
};

/* Apple's CNTL layout, which Retro68's Rez includes leave out. */
type 'CNTL' {
    rect;                     /* bounds */
    integer;                  /* value */
    byte invisible, visible;
    fill byte;
    integer;                  /* maximum */
    integer;                  /* minimum */
    integer;                  /* procID */
    longint;                  /* refCon */
    pstring;                  /* title */
};

/* Export's pop-ups: the format, the scale, a spritesheet's layout and how tile maps are written. */
resource 'CNTL' (134, "Format Pop-up") {
    {12, 76, 32, 290}, 0, visible, 0, 142, 1008, 0, ""
};
resource 'CNTL' (135, "Scale Pop-up") {
    {90, 76, 110, 160}, 0, visible, 0, 143, 1008, 0, ""
};
resource 'CNTL' (136, "Layout Pop-up") {
    {124, 76, 144, 200}, 0, visible, 0, 144, 1008, 0, ""
};
resource 'CNTL' (137, "Maps Pop-up") {
    {124, 76, 144, 200}, 0, visible, 0, 145, 1008, 0, ""
};

resource 'MENU' (142) {
    142, textMenuProc, allEnabled, enabled, "Format",
    {
        "PNG (indexed)", noIcon, noKey, noMark, plain;
        "PNG (RGBA)", noIcon, noKey, noMark, plain;
        "TIFF", noIcon, noKey, noMark, plain;
        "Animated GIF", noIcon, noKey, noMark, plain;
        "Animated PNG", noIcon, noKey, noMark, plain;
        "PNG Sequence", noIcon, noKey, noMark, plain;
        "Spritesheet + JSON", noIcon, noKey, noMark, plain;
        "Tileset + Map", noIcon, noKey, noMark, plain
    }
};

/* The modern app's scales, 1 to 16 times, written as the View caption writes zoom. */
resource 'MENU' (143) {
    143, textMenuProc, allEnabled, enabled, "Scale",
    {
        "100%", noIcon, noKey, noMark, plain;
        "200%", noIcon, noKey, noMark, plain;
        "300%", noIcon, noKey, noMark, plain;
        "400%", noIcon, noKey, noMark, plain;
        "500%", noIcon, noKey, noMark, plain;
        "600%", noIcon, noKey, noMark, plain;
        "800%", noIcon, noKey, noMark, plain;
        "1000%", noIcon, noKey, noMark, plain;
        "1600%", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (144) {
    144, textMenuProc, allEnabled, enabled, "Layout",
    {
        "Horizontal", noIcon, noKey, noMark, plain;
        "Vertical", noIcon, noKey, noMark, plain;
        "Grid", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (145) {
    145, textMenuProc, allEnabled, enabled, "Maps",
    {
        "Tiled JSON", noIcon, noKey, noMark, plain;
        "CSV", noIcon, noKey, noMark, plain
    }
};

/* Export. Items 9 to 16 are a spritesheet's options, 17 to 22 a tileset's; the dialog shows
   the ones for the chosen format. */
resource 'DLOG' (137, "Export") {
    {60, 80, 300, 460}, movableDBoxProc, visible, noGoAway, 0, 137, "Export", alertPositionMainScreen
};

resource 'DITL' (137, "Export") {
    {
        {206, 290, 226, 366}, Button { enabled, "Export\0xC9" },
        {206, 206, 226, 276}, Button { enabled, "Cancel" },
        {14, 14, 30, 74}, StaticText { disabled, "Format:" },
        {12, 76, 32, 290}, Control { enabled, 134 },
        {40, 76, 86, 366}, StaticText { disabled, "" },
        {92, 14, 108, 74}, StaticText { disabled, "Scale:" },
        {90, 76, 110, 160}, Control { enabled, 135 },
        {92, 170, 108, 366}, StaticText { disabled, "" },
        {126, 14, 142, 74}, StaticText { disabled, "Layout:" },
        {124, 76, 144, 200}, Control { enabled, 136 },
        {156, 14, 172, 74}, StaticText { disabled, "Columns:" },
        {156, 80, 172, 112}, EditText { enabled, "" },
        {156, 126, 172, 182}, StaticText { disabled, "Spacing:" },
        {156, 186, 172, 218}, EditText { enabled, "" },
        {156, 232, 172, 284}, StaticText { disabled, "Margin:" },
        {156, 288, 172, 320}, EditText { enabled, "" },
        {126, 14, 142, 74}, StaticText { disabled, "Maps:" },
        {124, 76, 144, 200}, Control { enabled, 137 },
        {156, 14, 172, 74}, StaticText { disabled, "Columns:" },
        {156, 80, 172, 112}, EditText { enabled, "" },
        {154, 126, 172, 366}, CheckBox { enabled, "All frames, one map each" },
        {180, 76, 196, 366}, StaticText { disabled, "" }
    }
};

resource 'CNTL' (133, "Palette Pop-up") {
    {70, 72, 90, 290}, 0 /* title at the left */, visible, 0 /* title width */, 138 /* MENU */, 1008 /* popupMenuProc */, 0, ""
};

resource 'DITL' (128, "About") {
    {
        {108, 252, 128, 320}, Button { enabled, "OK" },
        {12, 60, 100, 320}, StaticText { disabled,
            "Immij for classic Mac OS\r\r"
            "A pixel art editor where every pixel is a palette index, "
            "as it might have shipped in 1997." }
    }
};

resource 'ALRT' (128, "About") {
    {60, 60, 200, 392}, 128,
    { OK, visible, silent; OK, visible, silent; OK, visible, silent; OK, visible, silent },
    alertPositionMainScreen
};

/* ^0 is the problem, ^1 what to do about it. */
resource 'DITL' (129, "Error") {
    {
        {100, 252, 120, 320}, Button { enabled, "OK" },
        {12, 60, 44, 320}, StaticText { disabled, "^0" },
        {50, 60, 92, 320}, StaticText { disabled, "^1" }
    }
};

resource 'ALRT' (129, "Error") {
    {60, 60, 190, 392}, 129,
    { OK, visible, sound1; OK, visible, sound1; OK, visible, sound1; OK, visible, sound1 },
    alertPositionMainScreen
};

/* Asked before closing a window with changes. ^0 is the window's name. */
resource 'DITL' (130, "Save Changes") {
    {
        {100, 262, 120, 330}, Button { enabled, "Save" },
        {100, 184, 120, 252}, Button { enabled, "Cancel" },
        {100, 60, 120, 150}, Button { enabled, "Don't Save" },
        {12, 60, 60, 330}, StaticText { disabled, "Save changes to \"^0\" before closing?" }
    }
};

resource 'ALRT' (130, "Save Changes") {
    {60, 60, 190, 402}, 130,
    { OK, visible, silent; OK, visible, silent; OK, visible, silent; OK, visible, silent },
    alertPositionMainScreen
};

/* Replacing the palette. ^0 is the new palette's name, ^1 what replacing will do. */
resource 'DITL' (135, "Replace Palette") {
    {
        {104, 324, 124, 464}, Button { enabled, "Match Closest Colors" },
        {104, 244, 124, 312}, Button { enabled, "Cancel" },
        {104, 60, 124, 200}, Button { enabled, "Keep Index Numbers" },
        {12, 60, 44, 464}, StaticText { disabled, "Replace the palette with \0xD2^0\0xD3?" },
        {50, 60, 96, 464}, StaticText { disabled, "^1" }
    }
};

/* Exporting over files already there: ^0 says how many. Cancel is the default. */
resource 'DITL' (138, "Replace Files") {
    {
        {88, 324, 108, 392}, Button { enabled, "Cancel" },
        {88, 236, 108, 312}, Button { enabled, "Replace" },
        {12, 60, 44, 392}, StaticText { disabled, "^0 Replace them?" },
        {50, 60, 80, 392}, StaticText { disabled, "Exporting writes over files with the same names in that folder." }
    }
};

resource 'ALRT' (138, "Replace Files") {
    {80, 80, 198, 484}, 138,
    { OK, visible, silent; OK, visible, silent; OK, visible, silent; OK, visible, silent },
    alertPositionMainScreen
};

resource 'ALRT' (135, "Replace Palette") {
    {60, 60, 194, 536}, 135,
    { OK, visible, silent; OK, visible, silent; OK, visible, silent; OK, visible, silent },
    alertPositionMainScreen
};

/* Palette > Save to Library: item 4 is the name. */
resource 'DLOG' (136, "Save Palette to Library") {
    {80, 80, 220, 424}, movableDBoxProc, visible, noGoAway, 0, 136, "Save Palette to Library", alertPositionMainScreen
};
resource 'DITL' (136, "Save Palette to Library") {
    {
        {108, 260, 128, 330}, Button { enabled, "Save" },
        {108, 176, 128, 246}, Button { enabled, "Cancel" },
        {16, 14, 32, 64}, StaticText { disabled, "Name:" },
        {16, 70, 32, 330}, EditText { enabled, "" },
        {44, 14, 96, 330}, StaticText { disabled, "Saved palettes are offered when you create a new sprite. Saving with an existing name replaces it." }
    }
};

/* Asking for a layer's name: item 4 is the text. */
resource 'DLOG' (131, "Rename Layer") {
    {80, 80, 176, 400}, movableDBoxProc, visible, noGoAway, 0, 131, "Rename Layer", alertPositionMainScreen
};

resource 'DITL' (131, "Rename Layer") {
    {
        {62, 230, 82, 300}, Button { enabled, "Rename" },
        {62, 146, 82, 216}, Button { enabled, "Cancel" },
        {16, 14, 32, 64}, StaticText { disabled, "Name:" },
        {16, 70, 32, 300}, EditText { enabled, "" }
    }
};

/* A frame's duration: item 4 is the milliseconds, item 6 applies it to every frame. */
resource 'DLOG' (132, "Frame Duration") {
    {80, 80, 196, 360}, movableDBoxProc, visible, noGoAway, 0, 132, "Frame Duration", alertPositionMainScreen
};

resource 'DITL' (132, "Frame Duration") {
    {
        {82, 190, 102, 260}, Button { enabled, "OK" },
        {82, 106, 102, 176}, Button { enabled, "Cancel" },
        {16, 14, 32, 78}, StaticText { disabled, "Duration:" },
        {16, 84, 32, 144}, EditText { enabled, "" },
        {16, 152, 32, 260}, StaticText { disabled, "milliseconds" },
        {46, 84, 64, 260}, CheckBox { enabled, "Apply to all frames" }
    }
};

/* The Finder: which icons are Immij's and its documents', and who owns them. */
type 'IMMJ' as 'STR ';
resource 'IMMJ' (0, "Owner") { "Immij 1.0" };

resource 'BNDL' (128) {
    'IMMJ', 0,
    {
        'ICN#', { 0, 128; 1, 129 },
        'FREF', { 0, 128; 1, 129 }
    }
};

resource 'FREF' (128) { 'APPL', 0, "" };
resource 'FREF' (129) { 'IMJd', 1, "" };

/* The 'vers' resources are in build/Version.r, which build.sh writes from IMMIJ_VERSION. */

/* A new sprite: items 4 and 6 are its size, 9 the palette pop-up. */
resource 'DLOG' (133, "New Sprite") {
    {80, 80, 236, 380}, movableDBoxProc, visible, noGoAway, 0, 133, "New Sprite", alertPositionMainScreen
};

resource 'DITL' (133, "New Sprite") {
    {
        {122, 210, 142, 280}, Button { enabled, "Create" },
        {122, 126, 142, 196}, Button { enabled, "Cancel" },
        {16, 14, 32, 70}, StaticText { disabled, "Width:" },
        {16, 76, 32, 126}, EditText { enabled, "32" },
        {42, 14, 58, 70}, StaticText { disabled, "Height:" },
        {42, 76, 58, 126}, EditText { enabled, "32" },
        {29, 136, 45, 290}, StaticText { disabled, "pixels, 1 to 4096" },
        {72, 14, 88, 70}, StaticText { disabled, "Palette:" },
        {70, 72, 90, 290}, Control { enabled, 133 }
    }
};

/* Canvas Size: items 4 and 6 are the size, 8 to 16 the anchor, left to right, top to bottom. */
resource 'DLOG' (134, "Canvas Size") {
    {80, 80, 260, 380}, movableDBoxProc, visible, noGoAway, 0, 134, "Canvas Size", alertPositionMainScreen
};

resource 'DITL' (134, "Canvas Size") {
    {
        {146, 210, 166, 280}, Button { enabled, "Resize" },
        {146, 126, 166, 196}, Button { enabled, "Cancel" },
        {16, 14, 32, 70}, StaticText { disabled, "Width:" },
        {16, 76, 32, 126}, EditText { enabled, "" },
        {42, 14, 58, 70}, StaticText { disabled, "Height:" },
        {42, 76, 58, 126}, EditText { enabled, "" },
        {16, 150, 32, 210}, StaticText { disabled, "Anchor:" },
        {16, 214, 34, 232}, RadioButton { enabled, "" },
        {16, 236, 34, 254}, RadioButton { enabled, "" },
        {16, 258, 34, 276}, RadioButton { enabled, "" },
        {38, 214, 56, 232}, RadioButton { enabled, "" },
        {38, 236, 56, 254}, RadioButton { enabled, "" },
        {38, 258, 56, 276}, RadioButton { enabled, "" },
        {60, 214, 78, 232}, RadioButton { enabled, "" },
        {60, 236, 78, 254}, RadioButton { enabled, "" },
        {60, 258, 78, 276}, RadioButton { enabled, "" },
        {90, 14, 134, 286}, StaticText { disabled, "Art outside the new size is cropped, on every layer and frame." }
    }
};
