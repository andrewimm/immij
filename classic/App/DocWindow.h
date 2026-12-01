// A document's window: a sidebar of tools and colors, the sprite enlarged, and a caption.
#pragma once
#include "../Core/Palette.h"
#include <Multiverse.h>
#include "../Core/Editor.h"
#include "../Core/View.h"

class DocWindow {
public:
    /// Opens a file, or brings its window forward if it's already open. Explains any failure.
    static DocWindow *Open(const FSSpec &file);
    /// File > New: asks for a size and palette, and opens an untitled window.
    static DocWindow *New();
    static DocWindow *From(WindowRef w);
    /// Handles an update event for any of the app's windows, including while a dialog is up.
    static void Update(WindowRef w);
    /// The front document window: the first in the window list, past the Preview.
    static DocWindow *Front();
    static DocWindow *First() { return windows; }
    /// The smallest a window can be and still show every control.
    static void MinimumSize(short *width, short *height);

    /// Ticks until any playing window needs its next frame.
    static UInt32 SleepTicks();
    static void Tick();

    /// Asks about unsaved changes first; false if the person cancels.
    bool Close();
    void Draw();
    void Resized();
    void Activate(bool on);
    bool Save(bool choosing);
    bool HasChanges() const { return editor->changeCount != savedCount; }

    void Click(Point where, short modifiers, UInt32 when);
    /// A key without Command; true if the window used it.
    bool Key(char c, short modifiers);
    void SelectAll();
    void Deselect();
    void ClearSelection();
    void Cut();
    void Copy();
    void Paste();
    /// Sprite > Flip Horizontal and Flip Vertical.
    void Flip(bool horizontally);
    /// The cursor for a point in the window: a crosshair over the canvas.
    bool IsOverCanvas(Point where);

    void SetFrame(int frame);
    void Step(int by) { SetFrame((editor->frame + by + (int)editor->doc.frames.size()) % (int)editor->doc.frames.size()); }
    void TogglePlaying();
    bool IsPlaying() const { return playing; }
    void ZoomBy(int direction);
    /// View > Actual Size is SetZoom(1).
    void SetZoom(int zoom);
    void ZoomToFit();
    void SetTool(immij::Tool t);
    void SetLayer(int layer);
    void Undo(bool redo);
    /// Redraws everything after a command changed the document.
    void Changed();
    void RenameLayer(int layer);
    void EditDuration();
    /// Sprite > Canvas Size.
    void CanvasSize();
    /// The system Color Picker, for one palette color.
    void EditColor(int index);
    /// Asks whether to keep index numbers or match colors, then replaces the palette.
    void ReplacePalette(const immij::Palette &palette);
    /// Reads a palette from a file and offers to replace this one with it.
    void LoadPalette();
    /// Saves the palette as GIMP's .gpl, or as a list of hex colors.
    void ExportPalette(bool gpl);
    /// Asks for a name and saves the palette to the library, naming this one to match.
    void SaveToLibrary();
    /// File > Export.
    void Export();

    immij::Editor &Edits() { return *editor; }
    const immij::Editor &Edits() const { return *editor; }

    // For the Preview window.
    const immij::Document &Doc() const { return editor->doc; }
    /// The palette as QuickDraw has it, with two more entries for the checkerboard.
    CTabHandle Colors() const { return colors; }
    const uint8_t *CheckerIndices() const { return checker; }
    /// The canvas's frame, flattened.
    const immij::Bytes &Flat() const { return flat; }
    /// The frame the preview shows: the canvas's, or while it plays there, its own.
    int PreviewFrame() const;
    /// The preview opened or closed: playing moves between it and the canvas.
    void PreviewToggled();
    /// Makes the front document the active one, and the rest inactive: with a floating window in
    /// front, the Window Manager can't tell which that is. None is active in the background.
    static void SyncActivation(bool appActive);
    /// Different for every window ever opened, unlike its address.
    unsigned long Serial() const { return serial; }

    // The View menu, as the modern app's. Which grids are drawn holds for every window and is
    // remembered (Preferences.h); hiding them all, the guide size and onion skins are each window's.
    bool ShowsGrids() const { return !hidesGrids; }
    void SetShowsGrids(bool on);
    /// The stage grid for the chosen layer: tile edges on a tile layer, guides otherwise.
    bool IsTileLayer() const;
    bool ShowsStageGrid() const;
    void SetShowsStageGrid(bool on);
    bool ShowsPixelGrid() const;
    void SetShowsPixelGrid(bool on);
    int GuideSize() const { return guideSize; }
    void SetGuideSize(int size);
    bool ShowsOnionSkin() const { return onion; }
    void SetShowsOnionSkin(bool on);
    int OnionBefore() const { return onionBefore; }
    int OnionAfter() const { return onionAfter; }
    void SetOnionReach(int before, int after);
    /// After the grids change in one window: every window redraws.
    static void GridsChanged();

    /// While a scroll bar tracks: the window it's in, and what each step does. (A free function
    /// calls this: GCC's 68k back end can't make a member function `pascal`.)
    static DocWindow *tracking;
    void ScrollAction(ControlHandle control, short part);

private:
    DocWindow() {}
    /// A window for a document, from a file or (with no `spec`) new and untitled.
    static DocWindow *Show(immij::Document doc, const FSSpec *spec, ConstStr255Param title, const char *problem);
    ~DocWindow();
    Rect CanvasArea() const;
    Rect CanvasRect() const;
    void Compose(const Rect &screen, const Rect &visible, const Rect &canvas);
    void DrawCanvas(const immij::PixelRect *only);
    void DrawSidebar();
    void DrawCaption();
    /// Puts a message in the caption; a problem beeps too.
    void Say(const char *message, bool problem = true);
    bool MakeColorTable();
    immij::PixelPoint PixelAt(Point p) const;
    void Stroke(Point where, short modifiers);
    void SidebarClick(Point where, short modifiers);
    Rect LayersPanel() const;
    Rect Timeline() const;
    void DrawLayers();
    void DrawTimeline();
    /// Draws a thumbnail. With `shown`, the pixels it last drew there: the screen is touched only
    /// if they've changed, so playback leaves still layers alone.
    void DrawThumbnail(const Rect &r, int layer, int frame, immij::Bytes *shown = nullptr);
    /// What a new frame changes in the panels: the layer thumbnails, the timeline's outline,
    /// numbers, counter and duration. Nothing is erased that isn't redrawn at once.
    void UpdateLayerThumbnails();
    void UpdateTimeline(int from, int to);
    void DrawCellFrame(int frame);
    /// Redraws after an edit: its pixels, the marquee, the thumbnails and the caption.
    void AfterEdit(const immij::PixelRect &changed);
    /// The selection's marching ants, from Tick; and redrawing what's needed when it changes.
    void DrawMarquee();
    void SelectionChanged();
    immij::PixelRect shownSelection;
    int antsPhase = 0;
    UInt32 antsTick = 0;
    void DrawTimelineStatus();
    void LayersClick(Point where, UInt32 when);
    void TimelineClick(Point where);
    int LayerRowAt(Point where) const;
    int FrameCellAt(Point where) const;
    int SwatchAt(Point where) const;
    void SwatchClick(int index, Point where, short modifiers, UInt32 when);
    void DrawPalette();

    // Scroll bars, made with the window.
    enum Bar { kCanvasH, kCanvasV, kLayersBar, kFramesBar, kPaletteBar, kBarCount };
    ControlHandle bars[kBarCount] = {};
    int scrollUnit = 1;  // canvas pixels per scroll bar step, since controls count to 32767
    void MakeBars();
    /// Places the scroll bars and sets their ranges for the window and the document.
    void Layout();
    /// Scrolls the chosen layer and frame into view.
    void Reveal();
    bool BarClick(Point where);
    void Scrolled(int bar);

    int Fit(int bar) const;
    Rect CanvasFrame() const;

    static DocWindow *windows;
    DocWindow *next = nullptr;

    WindowRef window = nullptr;
    immij::Editor *editor = nullptr;
    unsigned long savedCount = 0;
    FSSpec file;          // for an untitled window, only its name is used
    bool hasFile = true;  // false until an untitled sprite is first saved
    immij::Bytes flat;  // the current frame, flattened
    GWorldPtr view = nullptr;  // 8-bit with `colors`, or 32-bit while onion skins or grids show
    CTabHandle colors = nullptr;
    uint8_t checker[2] = {0, 0};
    int zoom = 1;
    bool playing = false;
    UInt32 nextTick = 0;
    const char *message = nullptr;
    GWorldPtr thumb = nullptr;  // one thumbnail, drawn then copied to the window
    int firstFrame = 0, firstRow = 0, firstSwatchRow = 0;  // the first frame, layer row and palette row shown
    int scrollX = 0, scrollY = 0;  // the canvas's scroll, in screen pixels
    int lastSwatch = -1;
    int revealed[3] = {-1, -1, -1};
    std::vector<immij::Bytes> rowThumbs;  // what each visible layer row's thumbnail shows  // the layer row, frame and color last scrolled to
    UInt32 clickWhen = 0;  // when the click being handled happened
    UInt32 lastClick = 0;
    int lastRow = -1;
    bool active = false;
    int playFrame = 0;  // while playing in the preview
    unsigned long serial = 0;
    bool hidesGrids = false, onion = false;
    int guideSize = 8, onionBefore = 1, onionAfter = 1;
    // The onion skins showing, and their frames flattened, as of `onionKey`.
    std::vector<immij::OnionSkin> skins;
    std::vector<immij::Bytes> skinPixels;
    unsigned long onionKey[4] = {~0UL, 0, 0, 0};
    void UpdateOnionSkins();
    /// Spacing of the stage grid's lines, 0 if it isn't showing.
    void StageGridSize(int &width, int &height) const;
    bool HasOverlays() const;
    void ComposeRGB(const Rect &screen, const Rect &visible, const Rect &canvas);
};
