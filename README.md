<p align="center">
  <img src=".github/logo.png" alt="" width="128" height="128">
</p>

<h1 align="center">Immij</h1>

<p align="center">
  A small pixel art editor for the Mac.<br>
  Sprites, animation and tilemaps, where every pixel is a palette index.
</p>

<p align="center">
  <a href="#what-its-good-at">Features</a> &nbsp;&middot;&nbsp;
  <a href="#exporting">Export</a> &nbsp;&middot;&nbsp;
  <a href="#installing">Install</a> &nbsp;&middot;&nbsp;
  <a href="#keys">Keys</a> &nbsp;&middot;&nbsp;
  <a href="#is-swift-too-new-for-your-mac">Classic Mac OS</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26-black" alt="macOS 26">
  <img src="https://img.shields.io/badge/Mac%20OS-7.5%E2%80%939-6B6579" alt="Mac OS 7.5 to 9">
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

There are plenty of pixel art editors. I made this one because I wanted the handful of things I
actually use, done well, in an app that feels like it belongs on a Mac. It's deliberately small.

The one big idea: a pixel isn't a color, it's a number, and the palette says what each number
looks like. That's how the machines pixel art comes from worked, and it turns out to be what you
want anyway.

## What it's good at

<img align="right" width="256" height="256" src=".github/sprout.gif"
  alt="A small orange seedling with two leaves bouncing on a patch of grass, four frames.">

**Recoloring in one go.** Change a palette entry and every pixel using it changes, on every layer
and frame. Night versions, team colors and palette swaps take seconds.

**Colors that stay put.** No blending, no layer opacity, no anti-aliasing. Nothing can sneak an
off-palette color into your art, so what you export is exactly what you drew.

**Clean lines by hand.** The pencil drops the extra corner pixels a freehand stroke leaves
behind, so curves come out as if you'd placed every pixel yourself. Shift draws a straight line
from where you last stopped.

**Animation you can see while you draw.** Every frame has its own duration. Onion skin shows the
frames either side so motion lines up, and a preview plays the animation at real size while you
keep working. The sprout here was drawn and exported with Immij.

**Tiles that work like colors.** Paint a stage with tiles, change a tile and every copy changes.
Click the tile pane to edit pixels, click the stage to place tiles: no modes to remember.
*Convert to Tiles* cuts an existing drawing into its distinct pieces, mirror images included,
and tells you what it found before it changes anything.

**Tracing.** Drop a photo, a sketch or some AI "pixel art" behind your sprite and draw over it at
real resolution. You can scale it to land exactly on your grid, and it never ends up in an export.

**Palettes you can rearrange.** Up to 256 colors. Reorder them without the art changing, swap in
a different palette by nearest color or by index, and keep favorites for new sprites. It reads
GIMP, JASC and hex palettes.

**Files that outlive the app.** A document is a folder of ordinary indexed PNGs, a little JSON and
some CSV, so your art is readable without Immij and diffs sensibly in git. It also opens and
saves `.imj`, the single-file format the classic Mac version below uses, so a sprite can travel
between the two. It also autosaves,
keeps versions, and Finder and Quick Look show sprites with hard pixel edges.

<br clear="right">

<p align="center">
  <img width="1600" height="954" src=".github/animation.png"
    alt="The seedling at the top of its bounce, with the frames before and after it showing
    through as tinted ghosts, the four frames along the bottom, and its two layers on the right.">
</p>

## Exporting

| Format | What you get |
| --- | --- |
| PNG | One frame, still indexed, palette and index numbers intact |
| PNG (RGBA), TIFF | One frame in full color, for tools that don't do indexed |
| GIF, APNG | The whole animation, looping. APNG keeps exact frame times |
| PNG sequence | One indexed PNG per frame |
| Spritesheet + JSON | Every frame in one image, with Aseprite-style JSON for positions and timing |
| Tileset + map | The tiles as one indexed PNG, the tile layers as [Tiled](https://www.mapeditor.org) maps or CSV |

Everything scales by whole numbers, so pixels stay square.

## Installing

No downloads yet, so you build it. You need macOS 26, Xcode 26 and
[XcodeGen](https://github.com/yonaskolb/XcodeGen):

```
brew install xcodegen
git clone https://github.com/andrewimm/immij.git
cd immij
scripts/install.sh
```

That runs the tests, builds, and puts Immij in `/Applications`. Run it again to upgrade; the old
copy goes to the Trash, so you can always put it back. Your documents and palettes live outside
the app and are never touched.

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

## Is Swift too new for your Mac?

Is your Mac beige? Does it have a programmer's switch on the side, a floppy drive that spits disks
back out by itself, or a 14-inch Trinitron you carried up three flights of stairs? Great news.
Immij goes all the way back.

<p align="center">
  <img width="640" height="480" src=".github/classic-editor.png"
    alt="Immij on Mac OS 9: the bouncing seedling at 800%, a sidebar of tools and the palette on
    the left, layers on the right, and a timeline of four frames along the bottom.">
</p>

There's a whole second Immij written the way Mac apps were written in 1997: C++, the Toolbox,
QuickDraw, menus and dialogs as resources, and a hand-rolled event loop that politely gives the
processor back to everyone else. It comes in three flavors:

| App | Runs on |
| --- | --- |
| **Immij 68k** | 68k Macs with color and System 7.5 or later. Quadras, Centrises, LCs, your Mac II if it's feeling up to it |
| **Immij** | PowerPC Macs, Mac OS 7.5 through 9. Native, no emulator, maximum Bondi Blue |
| **Immij Carbon** | Mac OS 9 with CarbonLib, and Mac OS X, natively, in all its glossy, pinstriped Aqua glory |

It draws (pencil, eraser, fill, eyedropper, with undo), cuts, copies, pastes and flips, trading
pictures with the Scrapbook and every other app through the clipboard, edits the palette in Apple's
own Color Picker, swaps in GIMP and JASC palettes from the web of today, keeps a library of
favorites for new sprites, has layers, a timeline, onion skins, grids and a floating preview that
plays while you draw, and exports everything the modern app does: PNGs, animated GIFs and PNGs,
TIFFs, spritesheets and tile maps. Documents are `.imj` files, a format designed as if Immij had
shipped on a floppy in 1997 and has been quietly growing ever since. The tests make the classic app
save files byte for byte the same as the modern Swift code does. The 68k build fits on a floppy with
room left over for your screensaver. Get them from
[Releases](https://github.com/andrewimm/immij/releases): disk images for emulators, BlueSCSI and
CDs, a floppy, BinHex for StuffIt Expander, and a disk image for Tiger.

<p align="center">
  <img width="640" height="480" src=".github/classic-finder.png"
    alt="The Mac OS 9 Finder showing the Immij disk with its three apps, each with a little green
    computer icon whose screen shows a sprout, and a Samples folder full of sprite documents with
    dog-eared page icons.">
</p>

Yes, it has proper Finder icons, drawn a pixel at a time in the 16- and 256-color system
palettes, and in black and white for the purists. Double-click a sprite and it opens.

<p align="center">
  <img width="640" height="480" src=".github/classic-68k.png"
    alt="Immij 68k's About box on Mac OS 9, over a sprite window: Immij for classic Mac OS, a pixel
    art editor where every pixel is a palette index, as it might have shipped in 1997.">
</p>

<p align="center">
  <img width="1024" height="768" src=".github/classic-tiger.png"
    alt="Immij Carbon running natively on Mac OS X Tiger: the seedling at 1200% in an Aqua window,
    with the Dock below showing Immij's little green computer icon.">
</p>

And there it is on Tiger: the same C++, the same .imj files, now with pinstripes and a Dock icon.
Mac OS X 10.4 found two places where 1997-style code was quietly getting away with things, and
we fixed them, which is the most 2005 sentence in this README.

All of the Mac OS 9 screenshots are real, taken in QEMU running Mac OS 9.2.2. That last one is the 68k
build, running under Mac OS 9's 68k emulator, inside an emulated PowerPC, on an Apple silicon
Mac. It's emulators all the way down. If you try it on actual period hardware, please tell me how
it went, and what it smelled like.

To build it yourself you'll want [Retro68](https://github.com/autc04/Retro68).
`classic/build.sh` makes all three apps and a disk image with some sample sprites on it, and
[`classic/Emulator`](classic/Emulator) has the scripts that boot Mac OS 9 in QEMU and click
around to test it. Bring your own Mac OS install disc.

## More

How the code is put together, and how to work on it: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
The `.imj` format: [docs/IMJ.md](docs/IMJ.md).

## License

MIT. See [LICENSE](LICENSE).
