// Files: choosing them, reading them, and saving them safely.
#pragma once
#include <Multiverse.h>
#include "../Core/Document.h"

enum : OSType { kDocumentType = 'IMJd', kCreator = 'IMMJ', kTextType = 'TEXT', kTextCreator = 'ttxt' /* SimpleText */ };

/// The Open dialog: Standard File on classic Mac OS, Navigation Services under Carbon. It shows
/// sprites, or with `anyFile`, every file.
bool ChooseFileToOpen(FSSpec *out, bool anyFile = false);
/// The Save dialog, starting with `name`; under Carbon, the file will be of `type`.
/// A creator of 0 means Immij's for its documents, SimpleText's for anything else.
bool ChooseFileToSave(ConstStr255Param name, FSSpec *out, const char *prompt = "Save sprite as:", OSType type = kDocumentType,
                      OSType creator = 0);

OSErr ReadWholeFile(const FSSpec &file, immij::Bytes &out);
/// Writes beside the file and swaps the two, so a failed save never damages the original.
OSErr SaveWholeFile(const FSSpec &file, const immij::Bytes &data, OSType type = kDocumentType, OSType creator = kCreator);

/// For alerts: redraws the app's windows while the alert is up. Return and Enter press item 1;
/// Escape and Command-period press `cancel` (item 1 if there's no Cancel button); Command-D
/// presses `dontSave` if there is one.
ModalFilterUPP AlertFilter(short cancel = 1, short dontSave = 0);

/// Shows dialog `id`, whose item 4 is text to edit, starting with `text`. Item 1 accepts, item 2
/// cancels; if `check` is given, item 6 is a checkbox for it. False if cancelled.
bool AskText(short id, Str255 text, bool *check = nullptr);
void SetItemNumber(DialogPtr dialog, short item, long n);
/// A whole number from an edit field, or -1 if it isn't one.
long ItemNumber(DialogPtr dialog, short item);
/// Asks before exporting over files: `howMany` says how many are there. True to replace them.
bool AskReplaceFiles(const char *howMany);

/// File > New's dialog: the size, and the palette as a PaletteChoice. False if cancelled.
bool AskNewSprite(int &width, int &height, int &palette);
/// Canvas Size's dialog, starting from the current size; the anchor is 0 to 8, left to right
/// and top to bottom. False if cancelled.
bool AskCanvasSize(int &width, int &height, int &anchor);

/// Replace With's question, about palette `name`: 1 to match closest colors, 2 to keep index
/// numbers, 0 if cancelled.
int AskReplacePalette(ConstStr255Param name, const char *detail);

/// A stop alert with a problem and what to do about it.
void ShowError(const char *problem, const char *advice);

/// C strings into Pascal strings, cut to 255 bytes.
void SetPString(Str255 out, const char *s);
void AppendPString(Str255 out, const char *s);
void AppendPString(Str255 out, ConstStr255Param s);
void AppendNumber(Str255 out, long n);
