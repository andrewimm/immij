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
