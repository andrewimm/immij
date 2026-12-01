// Carbon's accessor functions, for classic builds.
//
// Carbon hid the Toolbox's data structures behind functions. Classic apps that wanted to run
// on both linked Apple's CarbonAccessors.o, which defined those functions over the old
// structures; this is the same idea, for the handful Immij uses. Code calls the Carbon names
// everywhere, and only Carbon builds get the real ones.
#pragma once
#include <Multiverse.h>

#if !TARGET_API_MAC_CARBON

inline CGrafPtr GetWindowPort(WindowRef w) { return (CGrafPtr)w; }

// Multiversal already makes this a macro for SetPort on classic. Defining it again here once
// turned, through that macro, into a SetPort that called itself and froze the Mac.
#ifndef SetPortWindowPort
inline void SetPortWindowPort(WindowRef w) { SetPort((GrafPtr)w); }
#endif

// Also a macro on classic in Multiversal.
#ifndef GetWindowPortBounds
inline Rect *GetWindowPortBounds(WindowRef w, Rect *out) {
    *out = ((GrafPtr)w)->portRect;
    return out;
}
#endif

inline void InvalWindowRect(WindowRef w, const Rect *r) {
    GrafPtr old;
    GetPort(&old);
    SetPort((GrafPtr)w);
    InvalRect(r);
    SetPort(old);
}

/// For a color port this is really the PixMap handle, flagged; CopyBits knows the difference.
inline BitMap *GetPortBitMapForCopyBits(CGrafPtr port) { return &((GrafPtr)port)->portBits; }

inline BitMap *GetQDGlobalsScreenBits(BitMap *out) {
    *out = qd.screenBits;
    return out;
}

#endif

// Missing from Multiversal: a document window with a zoom box (documentProc + 8).
#ifndef zoomDocProc
enum { zoomDocProc = 8 };
#endif

/// The double-click interval in ticks. GetDblTime is a function under Carbon; on classic it
/// was always a read of a low-memory global, which Multiversal provides.
#if TARGET_API_MAC_CARBON
inline UInt32 DoubleClickTicks() { return GetDblTime(); }
#else
inline UInt32 DoubleClickTicks() { return LMGetDoubleTime(); }
#endif

/// Shows drawing done outside the event loop, as while tracking the mouse. Mac OS X buffers
/// window drawing and only flushes it when the app asks for events; classic Mac OS draws on the
/// screen directly.
#if TARGET_API_MAC_CARBON
inline void FlushWindow(WindowRef w) { QDFlushPortBuffer(GetWindowPort(w), NULL); }
#else
inline void FlushWindow(WindowRef) {}
#endif

/// Whether the menus follow Aqua's layout, with Quit in the application menu (Mac OS X).
inline bool HasAquaMenus() {
#if TARGET_API_MAC_CARBON
    long attributes = 0;
    return Gestalt('menu', &attributes) == noErr && (attributes & 0x2);  // gestaltMenuMgrAquaLayoutMask
#else
    return false;
#endif
}

/// The menu bar's height. Multiversal makes GetMBarHeight a read of the low-memory global at
/// 0x0BAA on every target, but Mac OS X has no low memory: reading it crashed the Carbon build
/// there. Carbon has a real GetMBarHeight to call instead.
#if TARGET_API_MAC_CARBON
#undef GetMBarHeight
extern "C" pascal short GetMBarHeight(void);
#endif
inline short MenuBarHeight() { return GetMBarHeight(); }

/// The part of the main screen windows should use: below the menu bar, and on Mac OS X clear of
/// the Dock. Carbon has a call for it, which Multiversal doesn't declare.
#if TARGET_API_MAC_CARBON
extern "C" pascal OSStatus GetAvailableWindowPositioningBounds(GDHandle device, Rect *available);
#endif
inline Rect WindowArea() {
    Rect r;
#if TARGET_API_MAC_CARBON
    if (GetAvailableWindowPositioningBounds(GetMainDevice(), &r) == noErr) return r;
#endif
    BitMap screen;
    GetQDGlobalsScreenBits(&screen);
    r = screen.bounds;
    r.top += MenuBarHeight();
    return r;
}

/// Whether Shift is held right now, for drags that change with it mid-way. The key map has a bit
/// per key code; Shift is key code 56.
inline bool ShiftHeld() {
    uint8_t keys[16];  // a KeyMap, as Multiversal declares GetKeys
    GetKeys(keys);
    return keys[56 / 8] & (1 << (56 % 8));
}

/// The window behind this one, and a window's outline and visibility: the WindowRecord's fields on
/// classic, calls under Carbon, which Multiversal doesn't declare.
#if TARGET_API_MAC_CARBON
extern "C" pascal WindowRef GetNextWindow(WindowRef w);
extern "C" pascal OSStatus GetWindowRegion(WindowRef w, UInt16 which, RgnHandle out);
extern "C" pascal Boolean IsWindowVisible(WindowRef w);
inline WindowRef NextWindow(WindowRef w) { return GetNextWindow(w); }
inline void WindowOutline(WindowRef w, RgnHandle out) { GetWindowRegion(w, 32 /* kWindowStructureRgn */, out); }
inline bool WindowVisible(WindowRef w) { return IsWindowVisible(w); }
#else
inline WindowRef NextWindow(WindowRef w) { return (WindowRef)((WindowPeek)w)->nextWindow; }
inline void WindowOutline(WindowRef w, RgnHandle out) { CopyRgn(((WindowPeek)w)->strucRgn, out); }
inline bool WindowVisible(WindowRef w) { return ((WindowPeek)w)->visible; }
#endif
