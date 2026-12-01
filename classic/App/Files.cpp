#include "Library.h"
#include "Files.h"
#include <string.h>
#include "../Compat/Accessors.h"
#include "DocWindow.h"

// Multiversal's File Manager takes FSSpecs that aren't const.
#define SPEC(f) const_cast<FSSpec *>(&(f))

enum { kErrorAlert = 129, kReplaceAlert = 135, kReplaceFilesAlert = 138 };

void SetPString(Str255 out, const char *s) {
    out[0] = 0;
    AppendPString(out, s);
}

void AppendPString(Str255 out, const char *s) {
    while (*s && out[0] < 255) out[++out[0]] = (unsigned char)*s++;
}

void AppendPString(Str255 out, ConstStr255Param s) {
    for (int i = 1; i <= s[0] && out[0] < 255; i++) out[++out[0]] = s[i];
}

void AppendNumber(Str255 out, long n) {
    Str255 digits;
    NumToString(n, digits);
    AppendPString(out, digits);
}

static short gCancelItem = 1, gDontSaveItem = 0;

static pascal Boolean FilterAlert(DialogPtr, EventRecord *e, DialogItemIndex *item) {
    // The alert is the front window; any other window being updated is one of the app's.
    if (e->what == updateEvt && (WindowRef)e->message != FrontWindow()) {
        DocWindow::Update((WindowRef)e->message);
        return false;
    }
    if (e->what == keyDown) {
        char c = (char)(e->message & charCodeMask);
        bool command = e->modifiers & cmdKey;
        short hit = c == 0x0D || c == 0x03 ? 1
                    : c == 0x1B || (c == '.' && command) ? gCancelItem
                    : gDontSaveItem && command && (c | 0x20) == 'd' ? gDontSaveItem
                    : 0;
        if (hit) {
            *item = hit;
            return true;
        }
    }
    return false;
}

ModalFilterUPP AlertFilter(short cancel, short dontSave) {
    static ModalFilterUPP filter = NewModalFilterUPP(FilterAlert);
    gCancelItem = cancel;
    gDontSaveItem = dontSave;
    return filter;
}

bool AskText(short id, Str255 text, bool *check) {
    DialogPtr dialog = GetNewDialog(id, NULL, (WindowRef)-1);
    if (!dialog) return false;
    short type;
    Handle item;
    Rect box;
    GetDialogItem(dialog, 4, &type, &item, &box);
    SetDialogItemText(item, text);
    SelectDialogItemText(dialog, 4, 0, 32767);
    InitCursor();
    short hit = 0;
    for (;;) {
        ModalDialog(AlertFilter(2), &hit);
        if (hit == 1 || hit == 2) break;
        if (hit == 6 && check) {
            Handle box6;
            GetDialogItem(dialog, 6, &type, &box6, &box);
            SetControlValue((ControlHandle)box6, !GetControlValue((ControlHandle)box6));
        }
    }
    GetDialogItemText(item, text);
    if (check) {
        Handle box6;
        GetDialogItem(dialog, 6, &type, &box6, &box);
        *check = GetControlValue((ControlHandle)box6);
    }
    DisposeDialog(dialog);
    return hit == 1;
}

void SetItemNumber(DialogPtr dialog, short item, long n) {
    short type;
    Handle h;
    Rect box;
    GetDialogItem(dialog, item, &type, &h, &box);
    Str255 text;
    NumToString(n, text);
    SetDialogItemText(h, text);
}

long ItemNumber(DialogPtr dialog, short item) {
    short type;
    Handle h;
    Rect box;
    GetDialogItem(dialog, item, &type, &h, &box);
    Str255 text;
    GetDialogItemText(h, text);
    if (!text[0] || text[0] > 6) return -1;
    for (int i = 1; i <= text[0]; i++)
        if (text[i] < '0' || text[i] > '9') return -1;
    long n;
    StringToNum(text, &n);
    return n;
}

/// One radio button of a group on, the rest off.
static void ChooseRadio(DialogPtr dialog, short first, short count, short chosen) {
    for (short i = 0; i < count; i++) {
        short type;
        Handle h;
        Rect box;
        GetDialogItem(dialog, first + i, &type, &h, &box);
        SetControlValue((ControlHandle)h, i == chosen);
    }
}

/// Runs a size dialog until it's accepted with a valid size or cancelled.
static bool RunSizeDialog(DialogPtr dialog, int &width, int &height, short radios, short radioCount, int &radio) {
    SetItemNumber(dialog, 4, width);
    SetItemNumber(dialog, 6, height);
    SelectDialogItemText(dialog, 4, 0, 32767);
    ChooseRadio(dialog, radios, radioCount, (short)radio);
    InitCursor();
    for (;;) {
        short hit = 0;
        ModalDialog(AlertFilter(2), &hit);
        if (hit == 2) return false;
        if (hit >= radios && hit < radios + radioCount) {
            radio = hit - radios;
            ChooseRadio(dialog, radios, radioCount, (short)radio);
        }
        if (hit != 1) continue;
        long w = ItemNumber(dialog, 4), h = ItemNumber(dialog, 6);
        if (w >= 1 && w <= 4096 && h >= 1 && h <= 4096) {
            width = (int)w, height = (int)h;
            return true;
        }
        // Not a size: point at the field that's wrong.
        SysBeep(10);
        SelectDialogItemText(dialog, w >= 1 && w <= 4096 ? 6 : 4, 0, 32767);
    }
}

bool AskNewSprite(int &width, int &height, int &palette) {
    // The pop-up's menu, filled before the dialog makes the pop-up. It goes in the menu list,
    // where a pop-up looks first: under Carbon, GetMenu makes a new, empty menu each time, so the
    // pop-up would otherwise read the resource afresh.
    static short items = 0;
    static MenuHandle menu = nullptr;
    if (!menu) menu = GetMenu(138), InsertMenu(menu, -1 /* hierMenu */);
    RefreshLibrary();
    FillPaletteMenu(menu, items, true);
    if (palette >= PaletteChoiceCount()) palette = 0;
    DialogPtr dialog = GetNewDialog(133, NULL, (WindowRef)-1);
    if (!dialog) return false;
    short type;
    Handle popup;
    Rect box;
    GetDialogItem(dialog, 9, &type, &popup, &box);
    SetControlMaximum((ControlHandle)popup, items);
    SetControlValue((ControlHandle)popup, (short)(palette < immij::BuiltInPaletteCount() ? palette + 1 : palette + 2));
    int none = 0;
    bool ok = RunSizeDialog(dialog, width, height, 0, 0, none);
    if (ok) {
        int chosen = ChoiceForItem(GetControlValue((ControlHandle)popup), true);
        palette = chosen < 0 ? 0 : chosen;
    }
    DisposeDialog(dialog);
    return ok;
}

bool AskCanvasSize(int &width, int &height, int &anchor) {
    DialogPtr dialog = GetNewDialog(134, NULL, (WindowRef)-1);
    if (!dialog) return false;
    bool ok = RunSizeDialog(dialog, width, height, 8, 9, anchor);
    DisposeDialog(dialog);
    return ok;
}

void ShowError(const char *problem, const char *advice) {
    Str255 a, b;
    SetPString(a, problem);
    SetPString(b, advice);
    ParamText(a, b, "\p", "\p");
    InitCursor();
    StopAlert(kErrorAlert, AlertFilter());
}

bool AskReplaceFiles(const char *howMany) {
    Str255 n;
    SetPString(n, howMany);
    ParamText(n, "\p", "\p", "\p");
    InitCursor();
    // Cancel is item 1, so Return cancels: replacing is the choice to make deliberately.
    return CautionAlert(kReplaceFilesAlert, AlertFilter(1)) == 2;
}

int AskReplacePalette(ConstStr255Param name, const char *detail) {
    Str255 d;
    SetPString(d, detail);
    ParamText(name, d, "\p", "\p");
    InitCursor();
    short item = CautionAlert(kReplaceAlert, AlertFilter(2));
    return item == 1 ? 1 : item == 3 ? 2 : 0;
}

#if TARGET_API_MAC_CARBON

/// NavGetDefaultDialogOptions, which Multiversal lacks: no flags, the default position.
static void DefaultOptions(NavDialogOptions &options) {
    memset(&options, 0, sizeof options);
    options.version = kNavDialogOptionsVersion;
    options.location.h = options.location.v = -1;
}

/// Room for Apple's NavReplyRecord, which is 256 bytes. Multiversal's declaration stops at
/// fileTranslation, but Navigation Services fills in the rest (a CFString for the saved name, and
/// reserved space), and on Mac OS X NavDisposeReply releases that string: without the room, the
/// reply overwrote the stack and disposing it crashed.
union NavReply {
    NavReplyRecord record;
    char apple[256];
    NavReply() { memset(this, 0, sizeof *this); }
};

static bool SpecFromReply(NavReplyRecord &reply, FSSpec *out) {
    AEKeyword keyword;
    DescType type;
    Size size;
    return AEGetNthPtr(&reply.selection, 1, typeFSS, &keyword, &type, out, sizeof *out, &size) == noErr;
}

bool ChooseFileToOpen(FSSpec *out, bool) {
    NavDialogOptions options;
    DefaultOptions(options);
    NavReply reply;
    if (NavGetFile(NULL, &reply.record, &options, NULL, NULL, NULL, NULL, NULL) != noErr) return false;
    bool ok = reply.record.validRecord && SpecFromReply(reply.record, out);
    NavDisposeReply(&reply.record);
    return ok;
}

bool ChooseFileToSave(ConstStr255Param name, FSSpec *out, const char *prompt, OSType type, OSType creator) {
    NavDialogOptions options;
    DefaultOptions(options);
    memcpy(options.savedFileName, name, name[0] + 1);
    SetPString(options.message, prompt);
    NavReply reply;
    if (!creator) creator = type == kDocumentType ? kCreator : kTextCreator;
    if (NavPutFile(NULL, &reply.record, &options, NULL, type, creator, NULL) != noErr) return false;
    bool ok = reply.record.validRecord && SpecFromReply(reply.record, out);
    if (ok) NavCompleteSave(&reply.record, 0) /* kNavTranslateInPlace */;
    NavDisposeReply(&reply.record);
    return ok;
}

#else

/// Shows folders, Immij documents, and files named .imj that came from other systems.
static pascal Boolean HideOtherFiles(CInfoPBPtr pb) {
    if (pb->hFileInfo.ioFlAttrib & 0x10) return false;  // a folder
    if (pb->hFileInfo.ioFlFndrInfo.fdType == kDocumentType) return false;
    const unsigned char *name = pb->hFileInfo.ioNamePtr;
    if (name && name[0] >= 4) {
        const unsigned char *end = name + name[0] - 3;
        if (end[0] == '.' && (end[1] | 0x20) == 'i' && (end[2] | 0x20) == 'm' && (end[3] | 0x20) == 'j') return false;
    }
    return true;
}

bool ChooseFileToOpen(FSSpec *out, bool anyFile) {
    static FileFilterUPP filter = NewFileFilterUPP(HideOtherFiles);
    StandardFileReply reply;
    StandardGetFile(anyFile ? NULL : filter, -1, NULL, &reply);
    if (reply.sfGood) *out = reply.sfFile;
    return reply.sfGood;
}

bool ChooseFileToSave(ConstStr255Param name, FSSpec *out, const char *prompt, OSType, OSType) {
    StandardFileReply reply;
    Str255 p;
    SetPString(p, prompt);
    StandardPutFile(p, name, &reply);
    if (reply.sfGood) *out = reply.sfFile;
    return reply.sfGood;
}

#endif

OSErr ReadWholeFile(const FSSpec &file, immij::Bytes &out) {
    short ref;
    OSErr err = FSpOpenDF(SPEC(file), fsRdPerm, &ref);
    if (err) return err;
    long length = 0;
    err = GetEOF(ref, &length);
#if !TARGET_API_MAC_CARBON
    // Leave room to unpack it: running out of memory on a classic Mac is not a recoverable error.
    if (!err && length > MaxBlock() / 2) err = memFullErr;
#endif
    if (!err) {
        out.resize(length);
        err = FSRead(ref, &length, out.data());
    }
    FSClose(ref);
    return err;
}

static OSErr WriteData(const FSSpec &file, const immij::Bytes &data) {
    short ref;
    OSErr err = FSpOpenDF(SPEC(file), fsRdWrPerm, &ref);
    if (err) return err;
    long length = (long)data.size();
    err = SetEOF(ref, 0);
    if (!err) err = FSWrite(ref, &length, data.data());
    if (!err) err = SetEOF(ref, length);
    OSErr closed = FSClose(ref);
    if (!err) err = closed;
    if (!err) FlushVol(NULL, file.vRefNum);
    return err;
}

static void MarkAs(const FSSpec &file, OSType type, OSType creator) {
    FInfo info;
    if (FSpGetFInfo(SPEC(file), &info)) return;
    info.fdType = type;
    info.fdCreator = creator;
    FSpSetFInfo(SPEC(file), &info);
}

OSErr SaveWholeFile(const FSSpec &file, const immij::Bytes &data, OSType type, OSType creator) {
    FInfo info;
    if (FSpGetFInfo(SPEC(file), &info) == fnfErr) {
        OSErr err = FSpCreate(SPEC(file), creator, type, smSystemScript);
        if (!err) err = WriteData(file, data);
        if (err) FSpDelete(SPEC(file));
        return err;
    }
    FSSpec temp;
    OSErr err = FSMakeFSSpec(file.vRefNum, file.parID, "\pImmij Save in Progress", &temp);
    if (err == noErr) FSpDelete(&temp);
    else if (err != fnfErr) return err;
    err = FSpCreate(&temp, creator, type, smSystemScript);
    if (!err) err = WriteData(temp, data);
    if (!err) {
        err = FSpExchangeFiles(&temp, SPEC(file));
        // Some file servers can't swap files: write in place instead.
        if (err) err = WriteData(file, data);
    }
    FSpDelete(&temp);
    if (!err) MarkAs(file, type, creator);
    return err;
}
