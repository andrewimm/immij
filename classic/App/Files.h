// Files: choosing them, reading them, and saving them safely.
#pragma once
#include <Multiverse.h>
#include "../Core/Document.h"

enum : OSType { kDocumentType = 'IMJd', kCreator = 'IMMJ' };

/// The Open dialog: Standard File on classic Mac OS, Navigation Services under Carbon.
bool ChooseFileToOpen(FSSpec *out);
/// The Save dialog, starting with `name`.
bool ChooseFileToSave(ConstStr255Param name, FSSpec *out);

OSErr ReadWholeFile(const FSSpec &file, immij::Bytes &out);
/// Writes beside the file and swaps the two, so a failed save never damages the original.
OSErr SaveWholeFile(const FSSpec &file, const immij::Bytes &data);

/// For alerts: redraws the app's windows while the alert is up. Return and Enter press item 1;
/// Escape and Command-period press `cancel` (item 1 if there's no Cancel button); Command-D
/// presses `dontSave` if there is one.
ModalFilterUPP AlertFilter(short cancel = 1, short dontSave = 0);

/// Shows dialog `id`, whose item 4 is text to edit, starting with `text`. Item 1 accepts, item 2
/// cancels; if `check` is given, item 6 is a checkbox for it. False if cancelled.
bool AskText(short id, Str255 text, bool *check = nullptr);

/// File > New's dialog: the size and which built-in palette. False if cancelled.
bool AskNewSprite(int &width, int &height, int &palette);
/// Canvas Size's dialog, starting from the current size; the anchor is 0 to 8, left to right
/// and top to bottom. False if cancelled.
bool AskCanvasSize(int &width, int &height, int &anchor);

/// A stop alert with a problem and what to do about it.
void ShowError(const char *problem, const char *advice);

/// C strings into Pascal strings, cut to 255 bytes.
void SetPString(Str255 out, const char *s);
void AppendPString(Str255 out, const char *s);
void AppendPString(Str255 out, ConstStr255Param s);
void AppendNumber(Str255 out, long n);
