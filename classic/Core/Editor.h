// Editing a document: tools, strokes, layers, frames and undo. No Toolbox calls, so it's tested
// on the host; the app turns mouse events into Down, Drag and Up and redraws what they return.
// Behaves as the modern app's Editor does, command for command.
#pragma once
#include "Document.h"
#include "Drawing.h"
#include "Palette.h"

namespace immij {

/// Pixels on the clipboard, with the palette they index and where they were copied from, so
/// pasting lands them in the same spot and into another document with matching colors.
struct Clip {
    int x = 0, y = 0, width = 0, height = 0;
    Bytes pixels;
    std::vector<Color> colors;
};

/// Immij's own clipboard flavor: x, y, width, height and the color count as big-endian 16-bit
/// numbers (x and y signed), then the colors as RGB, then the pixels.
Bytes ClipData(const Clip &c);
bool ReadClip(const uint8_t *data, size_t length, Clip &out);

enum ImageResult { kImageOK, kImageTooLarge, kImageTooManyColors };
/// A picture from another app, as the modern app imports one: index 0 is left for
/// transparency, and each other color gets an index in the order it first appears. `pixels`
/// are 32-bit, xRGB, `rowBytes` apart.
ImageResult ClipFromRGB(const uint8_t *pixels, int width, int height, long rowBytes, Clip &out);

enum Tool { kPencil, kEraser, kFill, kEyedropper, kLine, kRectangle, kEllipse, kSelect, kMove, kToolCount };

/// One reversible piece of a step.
struct Op {
    enum Kind { kPixels, kInsertLayer, kRemoveLayer, kMoveLayer, kLayerInfo, kInsertFrame, kRemoveFrame, kMoveFrame, kDuration, kColors, kTiles, kDocument } kind;
    int a = 0, b = 0;      // layer or frame indices; for moves, from and to
    PixelRect rect;        // kPixels, in cel `a` of frame `b`
    Bytes before, after;   // kPixels
    Layer layer;           // kInsertLayer, kRemoveLayer: the layer and its cels
    Layer info[2];         // kLayerInfo: flags and names, before and after
    Frame frame[2];        // kDuration before and after; kInsertFrame, kRemoveFrame: the frame
    std::vector<Cel> column;  // kInsertFrame, kRemoveFrame: each layer's cel
    std::vector<Color> colors[2];  // kColors before and after, with index 0's transparency
    bool transparent[2] = {true, true};
    Bytes paletteName[2], paletteUnicodeName[2];  // kColors before and after
    std::vector<immij::Bytes> tiles[2];  // kTiles before and after
    std::vector<Document> other;  // kDocument: the whole other document, swapped in and out
    size_t Size() const;
};

/// One undoable step, with the layer and frame chosen before and after it.
struct Step {
    const char *name;
    std::vector<Op> ops;
    int layer[2], frame[2];
};

class Editor {
public:
    explicit Editor(Document d);

    Document doc;
    Tool tool = kPencil;
    int brush = 1;  // 1 to 32
    bool pixelPerfect = true, contiguous = true, filled = false;
    /// The stage's selection, in sprite pixels: empty for none. It limits every tool, may hang
    /// over the canvas's edge while moved pixels are held, and isn't part of undo.
    PixelRect selection;
    bool HasSelection() const { return !selection.isEmpty(); }
    int foreground = 1, background = 0;
    int layer = 0, frame = 0;

    // A stroke. Each returns the sprite pixels it changed, to redraw; an empty rect if none.
    // Shift constrains shapes and selections; with the pencil or eraser it draws a line from
    // where the last stroke ended.
    PixelRect Down(PixelPoint p, bool secondary, bool shift, bool option);
    PixelRect Drag(PixelPoint p, bool shift = false);
    PixelRect Up();
    bool IsStroking() const { return stroking; }

    /// Why the last command did nothing, for the app to show; null if it did something.
    const char *refusal = nullptr;

    // The selection. Each command returns the pixels it changed.
    void SelectAll() { selection = PixelRect(0, 0, doc.width, doc.height); }
    void Deselect() { selection = PixelRect(); }
    /// Moves the selection's pixels, or the whole layer's, by whole pixels.
    PixelRect Nudge(int dx, int dy);
    /// Clears the selected pixels, or the whole layer's, to index 0.
    PixelRect ClearSelection();

    // The clipboard, as the modern app's: the selection, or the whole layer.
    /// False if there's nothing to copy; `refusal` says why.
    bool Copy(Clip &out);
    PixelRect Cut(Clip &out);
    /// Pastes over the layer where the pixels were copied from, or the top left if that's off
    /// the canvas, ready to move: they're selected and the tool is Move. Colors from another
    /// palette become this one's nearest.
    PixelRect Paste(const Clip &clip);
    /// Mirrors the selection, or the whole layer.
    PixelRect Flip(bool horizontally);

    // Layers. Indices count from the bottom.
    void AddLayer();
    void DuplicateLayer();
    bool CanDeleteLayer() const { return doc.layers.size() > 1; }
    void DeleteLayer();
    bool CanMergeDown() const;
    void MergeDown();
    /// `to` is the layer's final index.
    void MoveLayer(int from, int to);
    void SetLayerFlags(int layer, uint16_t flags);
    /// A Mac OS Roman name, at most 255 bytes.
    void RenameLayer(int layer, const Bytes &name);

    /// Canvas Size: the art stays at the anchor (0, 0.5 or 1 each way). Sizes are 1 to 4096.
    void ResizeCanvas(int width, int height, double anchorX, double anchorY);

    // Frames.
    void AddFrame(bool duplicating);
    bool CanDeleteFrame() const { return doc.frames.size() > 1; }
    void DeleteFrame();
    void MoveFrame(int from, int to);
    /// Milliseconds, kept to 10 to 10000.
    void SetDuration(int frame, int ms);
    void SetDurationForAll(int ms);

    // The palette. Removing and reordering colors renumber pixels so the art looks the same.
    void SetColor(int index, Color c);
    /// Adds a copy of the drawing color and makes it the drawing color.
    void AddColor();
    bool CanRemoveColor(int index) const { return index > 0 && index < (int)doc.colors.size() && doc.colors.size() > 2; }
    /// Its pixels take the nearest remaining color.
    void RemoveColor(int index);
    /// Colors 1 and up; `to` is the color's final index.
    void MoveColor(int from, int to);
    void SetIndexZeroTransparent(bool on);
    /// Takes on another palette, colors and name. Pixels keep their index numbers, or move to the
    /// new color nearest their old one; either way index 0 stays 0.
    void ReplacePalette(const Palette &palette, bool matchColors);
    /// Names the palette, in UTF-8, as saving it to the library does.
    void RenamePalette(const Bytes &name);

    bool CanUndo() const { return undone < history.size(); }
    bool CanRedo() const { return undone > 0; }
    const char *UndoName() const { return CanUndo() ? history[history.size() - 1 - undone].name : ""; }
    const char *RedoName() const { return CanRedo() ? history[history.size() - undone].name : ""; }
    /// Each switches to the layer and frame the step left chosen, and returns the pixels it
    /// changed in that frame; the whole canvas when it changed more than pixels.
    PixelRect Undo();
    PixelRect Redo();

    /// The memory undo holds now.
    size_t HistoryBytes() const;

    /// Counts edits, undone or not, so the app knows whether there's something to save.
    unsigned long changeCount = 0;
    /// Undo keeps this many bytes at most, dropping the oldest steps first.
    size_t historyLimit = 512 * 1024;

    void SetBrush(int size) { brush = size < 1 ? 1 : size > 32 ? 32 : size; }
    void SwapColors();
    /// Whether the chosen layer can be drawn on now; if not, `refusal` says why.
    bool CanDraw();

private:
    Bitmap Cel(int layer, int frame);
    void Normalize(int layer, int frame);
    PixelRect Paint(const PixelPoint *points, size_t count);
    PixelRect Pick(PixelPoint p, bool secondary);
    /// The pixels of a cel that differ from `base`, as an op; false if none do.
    bool PixelOp(int layer, int frame, const Bytes &base, PixelRect within, Op &op);
    void Commit(const char *name);
    /// The area tools may change: the selection, if there is one, within the canvas.
    const PixelRect *ClipArea(PixelRect &scratch) const;
    PixelRect DrawShape(PixelPoint p, bool constrained);
    PixelRect DragSelection(PixelPoint p, bool constrained);
    /// Pixels lifted for moving: the layer without them, and them, at `rect`.
    struct Lifted {
        bool valid = false;
        int layer = 0, frame = 0;
        Bytes ground, content;
        PixelRect rect;
    };
    bool Lift(Lifted &out);
    PixelRect Place(const Lifted &l, const PixelRect &was);
    void DropInvisibleSelection();
    /// Ops that renumber every pixel through `table`, then set the palette to `colors`.
    std::vector<Op> Remap(const uint8_t table[256], const std::vector<Color> &colors);
    /// Does the step's ops and records it, choosing `layerAfter` and `frameAfter`.
    void Do(const char *name, std::vector<Op> ops, int layerAfter, int frameAfter);
    void Record(Step step);
    void Apply(Op &op, bool forward);
    PixelRect Replay(Step &step, bool forward);

    std::vector<Step> history;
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
    PixelPoint start = {0, 0};
    PixelRect shape;  // what the shape being dragged covers now
    bool hadSelection = false;
    Lifted lifted, moving;  // the pixels last moved, kept for the next move; those moving now
};

}  // namespace immij
