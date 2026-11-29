/* Resources, compiled by Rez into the app's resource fork. */
#include "Dialogs.r"

resource 'DITL' (128, "About") {
    {
        {108, 252, 128, 320}, Button { enabled, "OK" },
        {12, 60, 100, 320}, StaticText { disabled,
            "Immij for classic Mac OS\n\n"
            "A proof of concept: the sprout from Immij's README, drawn by QuickDraw "
            "from an 8-bit offscreen image with the sprite's own 24 colors." }
    }
};

resource 'ALRT' (128, "About") {
    {60, 60, 200, 392}, 128,
    { OK, visible, silent; OK, visible, silent; OK, visible, silent; OK, visible, silent },
    alertPositionMainScreen
};
