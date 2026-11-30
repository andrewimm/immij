// A document's window: the sprite, enlarged, with a caption below.
#pragma once
#include <Multiverse.h>
#include "../Core/Document.h"

class DocWindow {
public:
    /// Opens a file, or brings its window forward if it's already open. Explains any failure.
    static DocWindow *Open(const FSSpec &file);
    static DocWindow *From(WindowRef w);
    /// Handles an update event for any of the app's windows, including while a dialog is up.
    static void Update(WindowRef w);
    static DocWindow *Front();
    static DocWindow *First() { return windows; }
    DocWindow *Next() const { return next; }

    /// Ticks until any playing window needs its next frame.
    static UInt32 SleepTicks();
    static void Tick();

    void Close();
    void Draw();
    void Resized();
    void Activate(bool active);
    bool Save(bool choosing);

    void SetFrame(int frame);
    void Step(int by) { SetFrame((frame + by + (int)doc.frames.size()) % (int)doc.frames.size()); }
    void TogglePlaying();
    bool IsPlaying() const { return playing; }
    void ZoomBy(int direction);

private:
    DocWindow() {}
    ~DocWindow();
    Rect CanvasArea() const;
    Rect CanvasRect() const;
    void Compose(const Rect &visible, const Rect &canvas);
    void DrawCaption();
    bool MakeColorTable();

    static DocWindow *windows;
    DocWindow *next = nullptr;

    WindowRef window = nullptr;
    immij::Document doc;
    FSSpec file;
    immij::Bytes flat;  // the current frame, flattened
    GWorldPtr view = nullptr;
    CTabHandle colors = nullptr;
    uint8_t checker[2] = {0, 0};
    int frame = 0, zoom = 1;
    bool playing = false;
    UInt32 nextTick = 0;
};
