// The clipboard: Immij's own flavor, which keeps indices and the palette, and a PICT beside it
// for other apps. Pasting takes Immij's flavor first, then any picture.
#pragma once
#include <Multiverse.h>
#include "../Core/Editor.h"

/// Replaces the clipboard with the clip. With `seeThrough`, index 0 is white in the picture, as
/// a transparent background would look pasted into most apps.
OSErr PutClip(const immij::Clip &clip, bool seeThrough);

/// Whether there's something on the clipboard Immij can paste.
bool CanPaste();

/// Reads the clipboard. False if there's nothing to paste, with `problem` saying why when it's
/// worth saying.
bool GetClip(immij::Clip &out, const char **problem);
