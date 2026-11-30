// A document's window: a sidebar of tools and colors, the sprite enlarged, and a caption.
#pragma once
#include <Multiverse.h>
#include "../Core/Editor.h"

class DocWindow {
public:
    /// Opens a file, or brings its window forward if it's already open. Explains any failure.
    static DocWindow *Open(const FSSpec &file);
    static DocWindow *From(WindowRef w);
    /// Handles an update event for any of the app's windows, including while a dialog is up.
    static void Update(WindowRef w);
    static DocWindow *Front();
    static DocWindow *First() { return windows; }

    /// Ticks until any playing window needs its next frame.
    static UInt32 SleepTicks();
    static void Tick();

    /// Asks about unsaved changes first; false if the person cancels.
    bool Close();
    void Draw();
    void Resized();
    void Activate(bool active);
    bool Save(bool choosing);
    bool HasChanges() const { return editor->changeCount != savedCount; }

    void Click(Point where, short modifiers, UInt32 when);
    /// A key without Command; true if the window used it.
    bool Key(char c);
    /// The cursor for a point in the window: a crosshair over the canvas.
    bool IsOverCanvas(Point where);

    void SetFrame(int frame);
    void Step(int by) { SetFrame((editor->frame + by + (int)editor->doc.frames.size()) % (int)editor->doc.frames.size()); }
    void TogglePlaying();
    bool IsPlaying() const { return playing; }
    void ZoomBy(int direction);
    void SetTool(immij::Tool t);
    void SetLayer(int layer);
    void Undo(bool redo);
    /// Redraws everything after a command changed the document.
    void Changed();
    void RenameLayer(int layer);
    void EditDuration();

    immij::Editor &Edits() { return *editor; }

private:
    DocWindow() {}
    ~DocWindow();
    Rect CanvasArea() const;
    Rect CanvasRect() const;
    void Compose(const Rect &screen, const Rect &visible, const Rect &canvas);
    void DrawCanvas(const immij::PixelRect *only);
    void DrawSidebar();
    void DrawCaption();
    void Say(const char *message);
    bool MakeColorTable();
    immij::PixelPoint PixelAt(Point p) const;
    void Stroke(Point where, short modifiers);
    void SidebarClick(Point where, short modifiers);
    Rect LayersPanel() const;
    Rect Timeline() const;
    void DrawLayers();
    void DrawTimeline();
    void DrawThumbnail(const Rect &r, int layer, int frame);
    void LayersClick(Point where, UInt32 when);
    void TimelineClick(Point where);
    int LayerRowAt(Point where) const;
    int FrameCellAt(Point where) const;

    static DocWindow *windows;
    DocWindow *next = nullptr;

    WindowRef window = nullptr;
    immij::Editor *editor = nullptr;
    unsigned long savedCount = 0;
    FSSpec file;
    immij::Bytes flat;  // the current frame, flattened
    GWorldPtr view = nullptr;
    CTabHandle colors = nullptr;
    uint8_t checker[2] = {0, 0};
    int zoom = 1;
    bool playing = false;
    UInt32 nextTick = 0;
    const char *message = nullptr;
    GWorldPtr thumb = nullptr;  // one thumbnail, drawn then copied to the window
    int firstFrame = 0, firstRow = 0;  // the first frame and layer row shown
    UInt32 lastClick = 0;
    int lastRow = -1;
};
