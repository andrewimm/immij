<p align="center">
  <img src=".github/logo.png" alt="" width="128" height="128">
</p>

<h1 align="center">Immij</h1>

<p align="center">
  A pixel art editor for the Mac where every pixel is a palette index,<br>
  for sprites, animation and tilemaps.
</p>

<p align="center">
  <a href="#what-it-does">Features</a> &nbsp;&middot;&nbsp;
  <a href="#tiles">Tiles</a> &nbsp;&middot;&nbsp;
  <a href="#exporting">Export</a> &nbsp;&middot;&nbsp;
  <a href="#installing">Install</a> &nbsp;&middot;&nbsp;
  <a href="#keys">Keys</a> &nbsp;&middot;&nbsp;
  <a href="#design-notes">Design notes</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26-black" alt="macOS 26">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT licence"></a>
</p>

<img width="1600" height="954" src=".github/screenshot.png"
  alt="Immij editing a small meadow built from 16-pixel tiles: grass, a dirt path, a pond and three
  trees, with a seedling character standing on the path. The tile being edited, the top-left
  quarter of a tree, is open beside the stage with its real neighbours dimmed around it, and every
  place it's used on the stage is outlined in orange. The tileset is on the left, under a
  true-size preview.">

---

## Why indexed

Most editors store colors. Immij stores a number per pixel, and a palette that says what each
number looks like. That's how the art was made for the machines pixel art comes from, and it's
still what you want:

- **Recolor everything at once.** Change a palette entry and every pixel using it changes, on
  every layer and frame. Night versions, team colors and palette swaps are free.
- **Nothing drifts.** There's no blending and no layer opacity, so nothing can sneak in a color
  that isn't in your palette. What you export is exactly what you drew.
- **Ready for constrained hardware.** Indices and tiles are what old consoles and modern engines
  both expect. Exports keep the palette and index numbers instead of flattening to RGB.

## What it does

<img align="right" width="256" height="256" src=".github/sprout.gif"
  alt="A small orange seedling with two leaves bouncing on a patch of grass, four frames.">

**Drawing.** Pencil with pixel-perfect lines, eraser, fill, eyedropper, line, rectangle,
ellipse, selection and move. Right-click paints with a second color. Brushes up to 32 pixels.
Canvases up to 4096 × 4096, with as many layers as you like, each lockable and hideable.

**Animation.** Frames with their own durations, onion skinning of up to four frames either way,
and a preview that plays the animation at true size while you keep drawing.
The sprout here was drawn and exported by Immij.

**Palettes.** Up to 256 colors. Reorder them without changing how the art looks, swap in another
palette by matching colors or keeping index numbers, and keep favorites in a library for new
sprites. Reads GIMP, JASC and hex palettes, and palettes from other images and documents.

**Tracing.** Drop in any image, such as a photo, a sketch or output from an image model, and draw
over it at your sprite's real resolution. Scale it to the exact number of source pixels per
sprite pixel to line up generated "pixel art" with a real grid. It stays out of every export.

**At home on the Mac.** Autosave, version history, Duplicate and Rename come from macOS. Finder
shows sprites as thumbnails, and Quick Look plays animations with hard pixel edges. Dark mode,
Liquid Glass, and a window that works down to 870 points wide.

<br clear="right">

<p align="center">
  <img width="1600" height="954" src=".github/animation.png"
    alt="The seedling at the top of its bounce, with the frames before and after it showing
    through as tinted ghosts, the four frames along the bottom, and its two layers on the right.">
</p>

## Tiles

A tile is to a stage what a color is to a sprite: you paint with it, and changing it changes it
everywhere. A document has one tileset, shared by any number of tile layers, which sit alongside
ordinary pixel layers.

Where you click decides what happens, so there are no modes to keep track of:

- **The tile pane** is for drawing pixels. Around the tile it shows the tile repeated, or its real
  neighbours on the stage, so seams can be matched.
- **The stage** is for placing tiles. Every tool works in whole tiles: pencil, fill, shapes,
  selection, move, copy and paste. Option-click picks up a tile and its flips.
- **Draw on Stage** paints pixels straight across tile edges and writes them back into the tiles,
  outlining every copy that will change first.

**Convert to Tiles** cuts an existing drawing along the grid and keeps each distinct piece once,
including mirror images, and tells you the result before anything changes: *280 cells → 9 new
tiles*. It reproduces the drawing exactly or refuses.

## Exporting

| Format | What you get |
| --- | --- |
| PNG | One frame, still indexed, with the palette and index numbers intact |
| PNG (RGBA), TIFF | One frame in full color, for tools that don't read indexed images |
| GIF, APNG | The whole animation, looping. APNG keeps exact frame times |
| PNG sequence | One indexed PNG per frame |
| Spritesheet + JSON | Every frame in one image, in a row, column or grid, with positions and durations in Aseprite-style JSON |
| Tileset + Map | The tiles in one indexed PNG, and the tile layers as [Tiled](https://www.mapeditor.org) maps or CSV |

Everything scales by whole numbers, so pixels stay square.

## Installing

There are no downloadable releases yet, so Immij is built from source. You need macOS 26,
Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```
brew install xcodegen
git clone https://github.com/andrewimm/immij.git
cd immij
scripts/install.sh
```

The script runs the tests, builds, checks the result and installs it in `/Applications`. Run it
again to upgrade: it won't replace a running copy, and it moves the old one to the Trash, so
putting that back undoes the upgrade. Documents, palettes and settings live outside the app and
are never touched.

Immij has been used on Apple silicon. Builds made this way are signed for the Mac they're built
on, not for distribution.

## Keys

| Key | Does |
| --- | --- |
| `B` `E` `G` `I` | Pencil, eraser, fill, eyedropper |
| `L` `U` `O` | Line, rectangle, ellipse |
| `M` `V` | Select, move |
| `R` `T` | Adjust the tracing, show or hide it |
| `X` | Swap the two colors |
| `[` `]` | Smaller or larger brush |
| `,` `.` | Previous or next frame |
| `Return` | Play or stop the preview |
| `H` `J` | Mirror or flip the tile being placed |
| `Space` | Hold and drag to pan |
| Option | Hold to pick a color, or a tile on the stage |
| Shift | Constrain shapes, or draw a line from the last point |
| Arrow keys | Nudge the selection, or the tracing |
| `⌘'` | Hide every grid, and show them again |

## Design notes

**Drawn on the GPU, as indices.** Layers are uploaded as 8-bit index textures and a Metal shader
does the compositing, palette lookup, onion skin, tracing and grids in a single pass. Changing a
color never touches pixel data. The canvas and the preview share one copy of each layer on the
GPU, and their buffers are the size of the window, not of the art.

**Frugal with memory.** Undo stores compressed differences, not copies, so a stroke on a
2048 × 2048 canvas costs kilobytes rather than megabytes. That image, five layers and 200 strokes
in, uses about 160 MB; before this was measured and fixed it used 1.5 GB. Blank layers cost
nothing, and thumbnails are sampled straight from the art at the size they're shown.

**A file format you can read without Immij.** An `.immij` document is a folder. Each cel is an
ordinary indexed PNG, the palette is a small JSON file, and tile maps are CSV, so the art survives
without the app and changes show up sensibly in version control. A document is only marked with a
newer format version when it uses a newer feature, and an older Immij refuses a newer document
rather than opening it and losing what it doesn't understand.

**Tested for breaking, not just for working.** Alongside ordinary tests, a fuzzer drives the
editor through tens of thousands of random actions, checking after each that the document is
valid, undo and redo are exact, and the GPU draws exactly what the CPU computes. Codecs are
checked against Apple's own image decoders, damaged and hostile files are fuzzed, and documents
survive the app being killed in the middle of saving. To check the tests, bugs were deliberately
planted to see whether they'd be caught.

**What it isn't yet.** There are no animation tags, ruler guides or Game Boy export yet; they're
next. There's one tracing per document and one tileset. Large tile stages are drawn on the CPU,
which is quick up to 2048 × 2048 and noticeable beyond it.

How the code is organised, and how to work on it: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## License

MIT. See [LICENSE](LICENSE).
