// Editing a document: tools, strokes and undo, in sprite pixels. No Toolbox calls, so it's
// tested on the host; the app turns mouse events into Down, Drag and Up and redraws what they
// return. Behaves as the modern app's Editor does, tool for tool.
#pragma once
#include "Document.h"
#include "Drawing.h"

namespace immij {

enum Tool { kPencil, kEraser, kFill, kEyedropper, kToolCount };

/// One undoable step: a rectangle of one cel, before and after.
struct Change {
    const char *name;
    int layer, frame;
    PixelRect rect;
    Bytes before, after;
};

class Editor {
public:
    explicit Editor(Document d);

    Document doc;
    Tool tool = kPencil;
    int brush = 1;  // 1 to 32
    bool pixelPerfect = true, contiguous = true;
    int foreground = 1, background = 0;
    int layer = 0, frame = 0;

    // A stroke. Each returns the sprite pixels it changed, to redraw; an empty rect if none.
    PixelRect Down(PixelPoint p, bool secondary, bool shift, bool option);
    PixelRect Drag(PixelPoint p);
    PixelRect Up();
    bool IsStroking() const { return stroking; }

    /// Why the last Down did nothing, for the app to show; null if it did something.
    const char *refusal = nullptr;

    bool CanUndo() const { return undone < history.size(); }
    bool CanRedo() const { return undone > 0; }
    const char *UndoName() const { return CanUndo() ? history[history.size() - 1 - undone].name : ""; }
    const char *RedoName() const { return CanRedo() ? history[history.size() - undone].name : ""; }
    /// Each returns the frame and pixels it changed, and switches to that layer and frame.
    PixelRect Undo();
    PixelRect Redo();

    /// The memory undo holds now.
    size_t HistoryBytes() const;

    /// Counts edits, undone or not, so the app knows whether there's something to save.
    unsigned long changeCount = 0;
    /// Undo keeps this many bytes of pixels at most, dropping the oldest steps first.
    size_t historyLimit = 512 * 1024;

    void SetBrush(int size) { brush = size < 1 ? 1 : size > 32 ? 32 : size; }
    void SwapColors();
    /// The layer drawing goes to; refuses (with a reason) if it can't be drawn on now.
    bool CanDraw();

private:
    Bitmap Cel(int layer, int frame);
    void Normalize(int layer, int frame);
    PixelRect Paint(const PixelPoint *points, size_t count);
    PixelRect Pick(PixelPoint p, bool secondary);
    void Commit(const char *name);
    PixelRect Apply(const Change &c, bool forward);

    std::vector<Change> history;
    size_t undone = 0;  // steps at the end of history that have been undone

    bool stroking = false;
    Tool strokeTool = kPencil;
    bool secondary = false;
    uint8_t index = 0;
    Bytes base;  // the cel as it was before the stroke
    PixelRect dirty;
    PixelPoint last = {0, 0};
    Path perfect;  // the pixel-perfect path so far
    bool hasLastPencil = false;
    int lastLayer = 0, lastFrame = 0;
    PixelPoint lastPencil = {0, 0};
};

}  // namespace immij
