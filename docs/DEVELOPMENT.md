# Developing Immij

How Immij is built, tested and laid out. For what it does, see the [README](../README.md).

## Build

    brew install xcodegen          # once
    xcodegen generate              # makes Immij.xcodeproj from project.yml
    open Immij.xcodeproj

## Install and upgrade

    scripts/install.sh

Tests, builds, checks and installs to `/Applications`, or upgrades what's there. Quit Immij
first. The previous version goes to the Trash, so putting it back undoes an upgrade.

For a release, bump `MARKETING_VERSION` in `project.yml`; the build number is stamped for you.
The classic apps take their version from it too (see Releases, below).
When the file format changes, bump `SpriteFile.currentVersion` and keep reading older versions:
an older app refuses a newer document rather than damaging it.

## Tests

`swift test --package-path Core` for the model and codecs, and the Immij scheme's
Test action for the editor and GPU renderer.

## Layout

- `Core/` is a UI-free Swift package: sprite model, rasterisation, codecs, file format.
- `App/Render/` is the Metal renderer. Layers are 8-bit index textures; the fragment shader
  composites them and looks up the palette, so recolouring never rewrites pixels.
- `App/Editor/` is document and editing state. All edits go through `Editor.commit`.
- `App/Views/` is the interface.
- `Extensions/` holds the Finder thumbnail and Quick Look extensions: thin wrappers over
  `FinderPreview` and `SpriteReader` in Core, which never decode more than they show.

Test builds register themselves as `.immij` handlers. Build them with `IMMIJ_BUNDLE_ID=...` and
run `lsregister -u` on the copy afterwards, or Finder may open documents with one.

## Model

- Every pixel is a palette index (up to 256 colors). Colors are opaque.
- Index 0 is see-through in layers. Per sprite, it exports as transparent or as palette entry 0.
- No layer opacity or blending, so flattened art is always losslessly indexed.

## Tiles

A tile is to the stage what a color is to a sprite. A tile layer holds a map of cells, each a
tile number plus flips; one tileset per document is shared by every tile layer; tile 0 is empty.
Where you draw decides what you do: pixels in the tile pane, whole tiles on the stage. With Draw
on Stage, pixels drawn on the stage are written back through the map into the tiles.

Convert to Tiles cuts a pixel layer along the grid, reusing identical and mirrored pieces; it
reproduces the layer exactly or is refused. Tileset + Map exports an indexed PNG (tile N is
square N, the empty tile first) with Tiled JSON (`.tmj`) or CSV maps. Pixel layers aren't in it.

Every stroke targets an `Editor.Surface`. Map strokes run the pixel tools on a grid-sized mask.
Tile layers are expanded to pixels on the CPU for frames on screen; looking tiles up in the
shader instead is the next step if big stages need it (2048² redraws in 9 ms, 4096² in about 30).

## `.immij` format

A package folder:

    manifest.json   version, size, layers (bottom to top), frames with durations, cel list
    palette.json    { "name", "colors": ["#RRGGBB", ...] }
    cels/*.png      8-bit indexed PNG per non-blank layer/frame pair, full canvas size
    tileset.png     every tile in one 8-bit indexed PNG (version 3)
    maps/*.csv      tile numbers for a layer and frame; `h` and `v` mark flips (version 3)
    tracing/*       the picture being traced, original bytes (version 2)

Files are stamped with the oldest version that can hold them: 1, 2 with a tracing, 3 with tiles.

The single-file `.imj` format, shared with the classic Mac OS version, is specified in
[IMJ.md](IMJ.md) and implemented in `Core/Sources/ImmijCore/IMJ.swift`.

## Classic Mac OS

`classic/` is Immij for Mac OS 7.5 to 9 and Carbon, in C++ with the Toolbox, built with
[Retro68](https://github.com/autc04/Retro68):

- `classic/Core/` is portable C++17 with no Toolbox calls, so it's tested on this Mac: the
  document model, `.imj` reading and writing, the drawing rules (`Drawing`), and editing with
  tools and undo (`Editor`).
- `classic/App/` is the app. One source builds for 68k, PowerPC and Carbon.
- `classic/build.sh` builds all three inside a Retro68 toolchain and makes `build/Immij.dsk`, an
  HFS disk with the apps and the samples.
- `classic/Tests/run.sh` runs the core's tests with the address and undefined-behavior sanitizers.
- `classic/Icons/make_icons.py` draws the Finder icons, pixel by pixel in the Mac's 16- and
  256-color palettes and in black and white, and writes them to `classic/App/FinderIcons.r`. It
  also writes `App/Resources/ClassicDocument.icns`, the same document icon enlarged by whole
  pixels, which the modern app gives `.imj` files in Finder. Run it on a Mac: it uses `iconutil`.
- `classic/Emulator/` runs the builds on Mac OS 9 in QEMU and tests them through the real mouse;
  see its README.
- `classic/Bench/` times what Immij spends its time on (composing the canvas, flattening, strokes,
  fill, export, saving and opening) at -O3, -O2 and -Os. `r68 classic/Bench/bench.sh` builds
  them onto `build/Bench.dsk`; `classic/Emulator/bench-run.sh` runs them on Mac OS 9 and lists
  the results. The apps are built at -Os, a third smaller than at -O3, with the canvas loops
  and drawing tools marked in `classic/Core/Hot.h` to be built for speed: measured that way,
  those run as fast as at -O3 and the rest a little slower. Mac OS 9's 68k emulator isn't a
  68040, and QEMU's speed wanders between runs, so each figure is the fastest of ten tries; a
  real 68k Mac may yet change the choice.

### Releases

Push a tag matching `MARKETING_VERSION`, such as `v0.4`, and `.github/workflows/release.yml`
builds the classic downloads and makes a draft release with them. Write its "What's new", then
publish. The notes come from `classic/RELEASE.md`.

- `classic/release.sh <version>` builds with Retro68 and makes `classic/dist/`: a disk with all
  three apps, a 1.44 MB floppy with the 68k and PowerPC apps, and each app as BinHex. Each disk
  has a SimpleText Read Me (`classic/ReadMe.txt`), the samples and a palette.
- `classic/release-tiger.sh <version>` runs on a Mac afterwards and makes the Mac OS X disk image:
  HFS+, an Apple partition map and zlib, since Tiger reads nothing newer.

A classic Mac can't reach GitHub over today's TLS, and a bare app would lose its resource fork
on the way, so every download is a disk or an archive that carries forks and Finder types.

The tests read files the Swift core wrote, in `classic/Tests/fixtures/`, and must read each the
way Swift does: the same art, the same verdict on every broken file, the same bytes when saved.
`drawing.txt` holds Swift's results for lines, pixel-perfect paths, brushes, shapes and fills,
which the C++ must reproduce pixel for pixel. `palettetext.txt` holds Swift's reading of
thousands of palette files, good, bad and strange (JSONDecoder's quirks included), plus its
exports and its Mac OS Roman for every code point.
After changing the format or the Swift encoder, rewrite them with
`IMMIJ_WRITE_FIXTURES=1 swift test --package-path Core --filter Fixtures`; the Swift tests
fail while they're out of date.

## Memory rules

- Undo stores compressed XOR deltas (`SpriteDelta`), never sprite copies; 500 levels.
- Pixels exist once on the CPU and once on the GPU. Canvas and preview share a `TextureStack`.
- Metal views are the size of what's on screen, never the size of the art.
- Thumbnails are at most 88 px and sampled directly from cels.
- Blank cels aren't stored or uploaded.
- Profile with the display awake: SwiftUI defers releasing windows that can't be seen.

## Roadmap

1. Ruler guides: positions in the manifest, drawn as another shader overlay.
2. Animation tags (named frame ranges), carried into the spritesheet JSON.
3. Game Boy / GBC export: 2bpp tiles, deduplicated tilemaps, RGB555 palettes, with per-tile
   4-color checks. The tile grid and indexed model are already what this needs.
