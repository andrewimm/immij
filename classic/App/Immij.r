/* Immij's resources, compiled by Rez into the app's resource fork. */
#include "Processes.r"
#include "Menus.r"
#include "Dialogs.r"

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

resource 'MBAR' (128) { { 128, 129, 130, 131, 132 } };

resource 'MENU' (128) {
    128, textMenuProc, 0x7FFFFFFD, enabled, apple,
    {
        "About Immij…", noIcon, noKey, noMark, plain;
        "-", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (129) {
    129, textMenuProc, allEnabled, enabled, "File",
    {
        "Open…", noIcon, "O", noMark, plain;
        "Close", noIcon, "W", noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Save", noIcon, "S", noMark, plain;
        "Save As…", noIcon, noKey, noMark, plain;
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
        "Clear", noIcon, noKey, noMark, plain
    }
};

resource 'MENU' (131) {
    131, textMenuProc, allEnabled, enabled, "View",
    {
        "Zoom In", noIcon, "+", noMark, plain;
        "Zoom Out", noIcon, "-", noMark, plain;
        "-", noIcon, noKey, noMark, plain;
        "Play", noIcon, noKey, noMark, plain;
        "Previous Frame", noIcon, noKey, noMark, plain;
        "Next Frame", noIcon, noKey, noMark, plain
    }
};

/* Filled in with the front window's layers, top first. */
resource 'MENU' (132) {
    132, textMenuProc, allEnabled, enabled, "Layer",
    {
    }
};

resource 'DITL' (128, "About") {
    {
        {108, 252, 128, 320}, Button { enabled, "OK" },
        {12, 60, 100, 320}, StaticText { disabled,
            "Immij for classic Mac OS\n\n"
            "A palette-indexed pixel art editor, as it might have been in 1997. "
            "Opens and saves the .imj files modern Immij reads and writes." }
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
