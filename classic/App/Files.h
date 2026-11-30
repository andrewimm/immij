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

/// For alerts: redraws the app's windows while the alert is up, and takes Return, Enter,
/// Escape and Command-period for the one button.
ModalFilterUPP AlertFilter();

/// A stop alert with a problem and what to do about it.
void ShowError(const char *problem, const char *advice);

/// C strings into Pascal strings, cut to 255 bytes.
void SetPString(Str255 out, const char *s);
void AppendPString(Str255 out, const char *s);
void AppendPString(Str255 out, ConstStr255Param s);
void AppendNumber(Str255 out, long n);
