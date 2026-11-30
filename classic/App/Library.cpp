#include "Library.h"
#include <string.h>
#include <algorithm>
#include "../Core/MacRoman.h"
#include "Files.h"

using immij::Bytes;

namespace {

std::vector<SavedPalette> gSaved;
unsigned long gSeen = 0;  // the folder's modification date when last read; 0 for never
bool gFound = false;
bool gStale = true;  // reread whatever the date says: this app just changed the folder
unsigned gGeneration = 0;

enum : OSType { kApplicationSupport = 'asup', kPreferences = 'pref', kTrash = 'trsh' };
const short kSystemDisk = -32768;  // kOnSystemDisk, which Multiversal lacks

/// The directory ID of folder `name` in `parent`, creating it if asked.
OSErr Subfolder(short vRefNum, long parent, ConstStr255Param name, bool create, long &out, unsigned long *modified = nullptr) {
    CInfoPBRec pb;
    memset(&pb, 0, sizeof pb);
    Str255 n;
    memcpy(n, name, name[0] + 1);
    pb.dirInfo.ioNamePtr = n;
    pb.dirInfo.ioVRefNum = vRefNum;
    pb.dirInfo.ioDrDirID = parent;
    OSErr err = PBGetCatInfoSync(&pb);
    if (err == fnfErr && create) {
        FSSpec spec;
        err = FSMakeFSSpec(vRefNum, parent, name, &spec);
        if (err == fnfErr) err = FSpDirCreate(&spec, smSystemScript, &out);
        if (modified) *modified = 1;
        return err;
    }
    if (err) return err;
    if (!(pb.dirInfo.ioFlAttrib & 0x10)) return dirNFErr;
    out = pb.dirInfo.ioDrDirID;
    if (modified) *modified = pb.dirInfo.ioDrMdDat;
    return noErr;
}

/// The library folder; `modified` is its modification date.
OSErr Folder(bool create, short &vRefNum, long &dirID, unsigned long *modified = nullptr) {
    long top;
    OSErr err = FindFolder(kSystemDisk, kApplicationSupport, create, &vRefNum, &top);
    if (err) err = FindFolder(kSystemDisk, kPreferences, create, &vRefNum, &top);
    if (err) return err;
    long immij;
    err = Subfolder(vRefNum, top, "\pImmij", create, immij);
    if (!err) err = Subfolder(vRefNum, immij, "\pPalettes", create, dirID, modified);
    return err;
}

bool IsJSONName(const unsigned char *name) {
    static const char suffix[] = ".json";
    if (name[0] < 6) return false;
    for (int i = 0; i < 5; i++)
        if ((name[name[0] - 4 + i] | 0x20) != suffix[i]) return false;
    return true;
}

/// Finder order, as the modern app's localizedStandardCompare sorts: case aside, and numbers
/// by value, so "Palette 9" comes before "Palette 10".
bool Before(const Bytes &a, const Bytes &b) {
    size_t i = 0, j = 0;
    while (i < a.size() && j < b.size()) {
        bool da = a[i] >= '0' && a[i] <= '9', db = b[j] >= '0' && b[j] <= '9';
        if (da && db) {
            size_t ei = i, ej = j;
            while (ei < a.size() && a[ei] == '0') ei++;
            while (ej < b.size() && b[ej] == '0') ej++;
            size_t si = ei, sj = ej;
            while (ei < a.size() && a[ei] >= '0' && a[ei] <= '9') ei++;
            while (ej < b.size() && b[ej] >= '0' && b[ej] <= '9') ej++;
            if (ei - si != ej - sj) return ei - si < ej - sj;
            int c = memcmp(&a[si], &b[sj], ei - si);
            if (c) return c < 0;
            i = ei, j = ej;
            continue;
        }
        int x = a[i] >= 'A' && a[i] <= 'Z' ? a[i] | 0x20 : a[i], y = b[j] >= 'A' && b[j] <= 'Z' ? b[j] | 0x20 : b[j];
        if (x != y) return x < y;
        i++, j++;
    }
    return a.size() - i < b.size() - j;
}

}  // namespace

bool RefreshLibrary() {
    short vRefNum;
    long dirID;
    unsigned long modified = 0;
    bool found = Folder(false, vRefNum, dirID, &modified) == noErr;
    if (!gStale && found == gFound && (!found || modified == gSeen)) return false;
    gFound = found, gSeen = modified, gStale = false;
    gGeneration++;
    gSaved.clear();
    for (short index = 1; found; index++) {
        CInfoPBRec pb;
        memset(&pb, 0, sizeof pb);
        Str255 name;
        pb.hFileInfo.ioNamePtr = name;
        pb.hFileInfo.ioVRefNum = vRefNum;
        pb.hFileInfo.ioDirID = dirID;
        pb.hFileInfo.ioFDirIndex = index;
        if (PBGetCatInfoSync(&pb)) break;
        if ((pb.hFileInfo.ioFlAttrib & 0x10) || !IsJSONName(name)) continue;
        SavedPalette s;
        Bytes bytes;
        if (FSMakeFSSpec(vRefNum, dirID, name, &s.file) || ReadWholeFile(s.file, bytes)) continue;
        if (immij::ReadPaletteJSON(bytes.data(), bytes.size(), s.palette)) gSaved.push_back(s);
    }
    std::stable_sort(gSaved.begin(), gSaved.end(), [](const SavedPalette &a, const SavedPalette &b) { return Before(a.palette.name, b.palette.name); });
    return true;
}

const std::vector<SavedPalette> &Library() { return gSaved; }

unsigned LibraryGeneration() { return gGeneration; }

int PaletteChoiceCount() { return immij::BuiltInPaletteCount() + (int)gSaved.size(); }

immij::Palette PaletteChoice(int choice) {
    int builtIns = immij::BuiltInPaletteCount();
    return choice < builtIns ? immij::BuiltInPalette(choice) : gSaved[choice - builtIns].palette;
}

void FillPaletteMenu(MenuHandle menu, short &items, bool builtIns) {
    for (; items > 0; items--) DeleteMenuItem(menu, 1);
    for (int i = builtIns ? 0 : immij::BuiltInPaletteCount(); i < PaletteChoiceCount(); i++) {
        if (builtIns && i == immij::BuiltInPaletteCount()) AppendMenu(menu, "\p(-"), items++;
        // Appended as a placeholder and then named, so no character in a name is read as a menu
        // command, and a name that is just "-" isn't taken for a divider.
        AppendMenu(menu, "\px");
        Bytes roman = immij::MacRomanFromUTF8(PaletteChoice(i).name);
        Str255 name;
        name[0] = (unsigned char)roman.size();
        memcpy(name + 1, roman.data(), roman.size());
        if (!name[0]) SetPString(name, "Untitled palette");
        else if (name[0] == 1 && name[1] == '-') SetPString(name, "- ");
        SetMenuItemText(menu, ++items, name);
    }
}

int ChoiceForItem(short item, bool builtIns) {
    int b = immij::BuiltInPaletteCount();
    if (!builtIns) return b + item - 1;
    if (item <= b) return item - 1;
    return item == b + 1 ? -1 : item - 2;
}

OSErr SaveToLibrary(const immij::Palette &p) {
    RefreshLibrary();
    Bytes json = immij::PaletteJSON(p);
    for (const SavedPalette &s : gSaved)
        if (s.palette.name == p.name) {
            OSErr err = SaveWholeFile(s.file, json, kTextType, kTextCreator);
            gStale = true;
            RefreshLibrary();
            return err;
        }
    short vRefNum;
    long dirID;
    OSErr err = Folder(true, vRefNum, dirID);
    if (err) return err;
    // Named after the palette, as the modern app names them, within 31 characters; a number
    // keeps it from replacing a different palette whose name came out the same.
    Bytes roman = immij::MacRomanFromUTF8(p.name);
    if (roman.size() > 22) roman.resize(22);
    for (uint8_t &c : roman)
        if (c == '/' || c == ':' || c == '\\') c = '-';
    if (roman.empty()) roman = {'P', 'a', 'l', 'e', 't', 't', 'e'};
    FSSpec file;
    for (int n = 1;; n++) {
        Str255 name;
        name[0] = (unsigned char)roman.size();
        memcpy(name + 1, roman.data(), roman.size());
        if (n > 1) AppendPString(name, " "), AppendNumber(name, n);
        AppendPString(name, ".json");
        err = FSMakeFSSpec(vRefNum, dirID, name, &file);
        if (err == fnfErr) break;
        if (err) return err;
        if (n == 99) return dupFNErr;
    }
    err = SaveWholeFile(file, json, kTextType, kTextCreator);
    gStale = true;
    RefreshLibrary();
    return err;
}

OSErr RemoveFromLibrary(int index) {
    if (index < 0 || index >= (int)gSaved.size()) return paramErr;
    FSSpec file = gSaved[index].file, trash;
    short vRefNum;
    long dirID;
    OSErr err = FindFolder(file.vRefNum, kTrash, true, &vRefNum, &dirID);
    if (!err) err = FSMakeFSSpec(vRefNum, dirID, "\p", &trash);
    if (err) return err;
    // The Trash may hold a file of the same name already: number this one until it fits.
    Str255 base;
    memcpy(base, file.name, file.name[0] + 1);
    base[0] -= 5;  // without ".json"
    if (base[0] > 22) base[0] = 22;
    for (int n = 2; (err = FSpCatMove(&file, &trash)) == dupFNErr && n < 100; n++) {
        Str255 name;
        memcpy(name, base, base[0] + 1);
        AppendPString(name, " ");
        AppendNumber(name, n);
        AppendPString(name, ".json");
        if ((err = FSpRename(&file, name))) return err;
        memcpy(file.name, name, name[0] + 1);
    }
    gStale = true;
    RefreshLibrary();
    return err;
}
