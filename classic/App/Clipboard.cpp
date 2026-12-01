#include "Clipboard.h"
#include "../Compat/Accessors.h"
#include <string.h>

using immij::Clip;

static const ResType kClipType = 'IMJc', kPictType = 'PICT';

// Carbon replaced the Scrap Manager's calls with these, and Multiversal doesn't declare them.
#if TARGET_API_MAC_CARBON
typedef struct OpaqueScrapRef *ScrapRef;
extern "C" {
OSStatus GetCurrentScrap(ScrapRef *scrap);
OSStatus ClearCurrentScrap(void);
OSStatus PutScrapFlavor(ScrapRef scrap, OSType flavor, UInt32 flags, Size size, const void *data);
OSStatus GetScrapFlavorSize(ScrapRef scrap, OSType flavor, Size *size);
OSStatus GetScrapFlavorData(ScrapRef scrap, OSType flavor, Size *size, void *data);
}
#endif

static OSErr ClearScrapForWriting() {
#if TARGET_API_MAC_CARBON
    return ClearCurrentScrap();
#else
    return (OSErr)ZeroScrap();
#endif
}

static OSErr Put(ResType type, const void *data, long size) {
#if TARGET_API_MAC_CARBON
    ScrapRef scrap;
    OSStatus err = GetCurrentScrap(&scrap);
    if (err == noErr) err = PutScrapFlavor(scrap, type, 0, size, data);
    return (OSErr)err;
#else
    return (OSErr)PutScrap(size, type, (Ptr)data);
#endif
}

/// The flavor's size, or 0 if the clipboard doesn't have it.
static long SizeOf(ResType type) {
#if TARGET_API_MAC_CARBON
    ScrapRef scrap;
    Size size = 0;
    if (GetCurrentScrap(&scrap) != noErr || GetScrapFlavorSize(scrap, type, &size) != noErr) return 0;
    return size;
#else
    long offset;
    long size = GetScrap(NULL, type, &offset);
    return size > 0 ? size : 0;
#endif
}

/// The flavor in a new handle, or null.
static Handle Get(ResType type) {
    long size = SizeOf(type);
    if (size <= 0) return NULL;
    Handle h = NewHandle(size);
    if (!h) return NULL;
#if TARGET_API_MAC_CARBON
    ScrapRef scrap;
    Size got = size;
    HLock(h);
    OSStatus err = GetCurrentScrap(&scrap);
    if (err == noErr) err = GetScrapFlavorData(scrap, type, &got, *h);
    HUnlock(h);
    if (err != noErr || got != size) {
        DisposeHandle(h);
        return NULL;
    }
#else
    long offset;
    if (GetScrap(h, type, &offset) != size) {
        DisposeHandle(h);
        return NULL;
    }
#endif
    return h;
}

/// An 8-bit offscreen with the clip's colors and pixels.
static GWorldPtr ClipWorld(const Clip &c, bool seeThrough) {
    CTabHandle table = (CTabHandle)NewHandleClear(sizeof(ColorTable) + 255 * sizeof(ColorSpec));
    if (!table) return NULL;
    (**table).ctSeed = GetCTSeed();
    (**table).ctFlags = 0;
    (**table).ctSize = 255;
    for (int i = 0; i < 256; i++) {
        ColorSpec &s = (**table).ctTable[i];
        s.value = i;
        if (i < (int)c.colors.size() && !(i == 0 && seeThrough)) {
            s.rgb.red = c.colors[i].r * 257, s.rgb.green = c.colors[i].g * 257, s.rgb.blue = c.colors[i].b * 257;
        } else {
            s.rgb.red = s.rgb.green = s.rgb.blue = 0xFFFF;
        }
    }
    Rect bounds;
    SetRect(&bounds, 0, 0, c.width, c.height);
    GWorldPtr world = NULL;
    OSErr err = NewGWorld(&world, 8, &bounds, table, NULL, 0);
    if (err != noErr) err = NewGWorld(&world, 8, &bounds, table, NULL, useTempMem);
    DisposeHandle((Handle)table);
    if (err != noErr) return NULL;
    PixMapHandle pm = GetGWorldPixMap(world);
    LockPixels(pm);
    uint8_t *base = (uint8_t *)GetPixBaseAddr(pm);
    long rowBytes = (**pm).rowBytes & 0x3FFF;
    for (int y = 0; y < c.height; y++) memcpy(base + y * rowBytes, &c.pixels[(size_t)y * c.width], c.width);
    return world;
}

/// The clip as a picture, for other apps; null if there isn't the memory.
static PicHandle MakePicture(const Clip &c, bool seeThrough) {
    GWorldPtr world = ClipWorld(c, seeThrough);
    if (!world) return NULL;
    CGrafPtr savedPort;
    GDHandle savedDevice;
    GetGWorld(&savedPort, &savedDevice);
    SetGWorld((CGrafPtr)world, NULL);
    Rect r;
    SetRect(&r, 0, 0, c.width, c.height);
    ClipRect(&r);
    ForeColor(blackColor);
    BackColor(whiteColor);
    PicHandle pic = OpenPicture(&r);
    if (pic) {
        CopyBits(GetPortBitMapForCopyBits((CGrafPtr)world), GetPortBitMapForCopyBits((CGrafPtr)world), &r, &r, srcCopy, NULL);
        ClosePicture();
        if (QDError() != noErr || GetHandleSize((Handle)pic) <= (long)sizeof(Picture)) {
            KillPicture(pic);
            pic = NULL;
        }
    }
    SetGWorld(savedPort, savedDevice);
    UnlockPixels(GetGWorldPixMap(world));
    DisposeGWorld(world);
    return pic;
}

OSErr PutClip(const Clip &c, bool seeThrough) {
    immij::Bytes data = immij::ClipData(c);
    OSErr err = ClearScrapForWriting();
    if (err == noErr) err = Put(kClipType, data.data(), (long)data.size());
    if (err != noErr) return err;
    // Without the memory for a picture, Immij can still paste it.
    if (PicHandle pic = MakePicture(c, seeThrough)) {
        HLock((Handle)pic);
        Put(kPictType, *pic, GetHandleSize((Handle)pic));
        KillPicture(pic);
    }
    return noErr;
}

bool CanPaste() { return SizeOf(kClipType) > 0 || SizeOf(kPictType) > 0; }

/// A picture, drawn at its own size and indexed as the modern app imports an image.
static bool ClipFromPicture(PicHandle pic, Clip &out, const char **problem) {
    Rect frame = (**pic).picFrame;
    int width = frame.right - frame.left, height = frame.bottom - frame.top;
    if (width < 1 || height < 1) {
        *problem = "The image couldn't be read.";
        return false;
    }
    if (width > 4096 || height > 4096) {
        *problem = "The image is larger than 4096 pixels on a side.";
        return false;
    }
    Rect bounds;
    SetRect(&bounds, 0, 0, width, height);
    GWorldPtr world = NULL;
    if (NewGWorld(&world, 32, &bounds, NULL, NULL, 0) != noErr && NewGWorld(&world, 32, &bounds, NULL, NULL, useTempMem) != noErr) {
        *problem = "There isn't enough memory to paste the image.";
        return false;
    }
    PixMapHandle pm = GetGWorldPixMap(world);
    LockPixels(pm);
    CGrafPtr savedPort;
    GDHandle savedDevice;
    GetGWorld(&savedPort, &savedDevice);
    SetGWorld((CGrafPtr)world, NULL);
    ForeColor(blackColor);
    BackColor(whiteColor);
    ClipRect(&bounds);
    EraseRect(&bounds);
    DrawPicture(pic, &bounds);
    SetGWorld(savedPort, savedDevice);
    immij::ImageResult r = immij::ClipFromRGB((const uint8_t *)GetPixBaseAddr(pm), width, height, (**pm).rowBytes & 0x3FFF, out);
    UnlockPixels(pm);
    DisposeGWorld(world);
    if (r == immij::kImageTooManyColors) *problem = "The image has more than 255 colors, so it can't be indexed without loss.";
    else if (r == immij::kImageTooLarge) *problem = "The image is larger than 4096 pixels on a side.";
    return r == immij::kImageOK;
}

bool GetClip(Clip &out, const char **problem) {
    *problem = nullptr;
    if (Handle h = Get(kClipType)) {
        HLock(h);
        bool ok = immij::ReadClip((const uint8_t *)*h, GetHandleSize(h), out);
        DisposeHandle(h);
        if (ok) return true;
    }
    Handle h = Get(kPictType);
    if (!h) {
        if (SizeOf(kPictType) > 0) *problem = "There isn't enough memory to paste the image.";
        return false;
    }
    HLock(h);
    bool ok = ClipFromPicture((PicHandle)h, out, problem);
    DisposeHandle(h);
    return ok;
}
