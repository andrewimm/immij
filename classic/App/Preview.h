// The Preview window: the front sprite at 1x to 4x, floating over the documents, as the modern
// app's sidebar preview. While it's open, Play animates it and leaves the canvas where it is,
// so you can draw while you watch.
//
// System 7 has no floating windows, so this keeps it in front by hand, as palettes did then:
// it goes back in front after every event, is dragged without being selected, and the documents
// behind it keep their own activation (DocWindow::SyncActivation).
#pragma once
#include <Multiverse.h>
#include "../Core/Drawing.h"

class DocWindow;

namespace Preview {

/// At launch: opens it if it was open when the app last quit.
void Start();
/// Whether the person wants it open. It still hides with no sprites, and in the background.
bool IsOpen();
void SetOpen(bool open);
/// 1 to 4.
int Scale();
void SetScale(int scale);

bool Is(WindowRef w);
/// Whether it's showing `d` now: open, and `d` the front document.
bool Shows(const DocWindow *d);
/// `d` changed, in `changed` (sprite pixels) or everywhere; redraws if it's the one shown.
void Changed(const DocWindow *d, const immij::PixelRect *changed = nullptr);
/// The front document changed: shows the new one, resizing to fit.
void FrontChanged();

void Update();
/// A mouse down in it: dragging by the title bar, or the close box.
void Click(Point where, short part);
/// After each event: back in front, and shown or hidden as it should be.
void KeepInFront();
/// The app went to the background, or came back.
void Suspend(bool suspended);

}  // namespace Preview
