// File > Export: the dialog, and writing what it chose.
#pragma once
#include <Multiverse.h>
#include "../Core/Export.h"

/// The format and its options, starting from the last choices, with only the options that
/// format has showing. False if cancelled; otherwise `o` holds the choices, which are remembered.
bool AskExport(const immij::Document &doc, immij::ExportOptions &o);

/// Writes the files: one through the Save dialog, several named from the first, next to it.
/// `name` is the sprite's, in Mac OS Roman. Returns a sentence for the caption, or null if
/// cancelled; explains any failure itself.
const char *ExportFiles(const immij::Document &doc, const immij::ExportOptions &o, ConstStr255Param name);
