# Testing on Mac OS 9 in QEMU

These scripts run the classic builds on Mac OS 9.2.2 in `qemu-system-ppc` and drive them with the
keyboard and mouse, checking results from screenshots. Disk images, screenshots and the monitor
socket live in `build/vm/` (or `$IMMIJ_VM`), outside the repository. Never commit a Mac OS
installer or a disk with Mac OS on it.

## Setting up, once

1. `brew install qemu`
2. `install.sh <your Mac OS 9.2.2 installer .iso>` installs Mac OS into `build/vm/macos9.qcow2`.
   Initialize the empty disk with Drive Setup and run the installer.

`run.sh` boots that install from a throwaway overlay, so it stays clean, with
`build/vm/immij.dsk` as a CD. Put the disk `classic/build.sh` makes there.

## Mac OS X Tiger

The Carbon build also runs on Mac OS X 10.4 for PowerPC.

1. `install-osx.sh <your Tiger installer .iso>` boots the installer with an empty 20 GB disk in
   `build/vm/tiger.qcow2`. A DVD image that's just the HFS+ volume (no partition map) won't boot
   in QEMU's firmware, so the script first wraps it in an Apple Partition Map with `apm_wrap.py`.
   Erase the disk in Disk Utility, install, and finish the Setup Assistant once by booting the
   disk directly, so the account is saved in the base image.
2. `run-osx.sh [disk]` boots that install from a throwaway overlay with `immij.dsk` as a CD.

Tiger gets a USB tablet, so the pointer goes exactly where it's sent through QMP: `vm.tablet`,
`vm.tap` and `vm.slide`. `osx.py` boots Tiger and waits for the desktop, launches Immij Carbon,
and opens samples.

## Scripts

- `run.sh [disk]`: boots Mac OS with a disk image as a CD.
- `keys.sh <key>...`: types QEMU key names (`meta_l-o` is Command-O, `pause` waits).
- `shot.sh <name>`: saves the screen as `<name>.png`.
- `more.sh <word|:key|@shot>...`: types words, keys and screenshots into the running Mac.
- `common.sh`: sourced by the others. `boot` starts a clean Mac and waits for the Setup Assistant
  by watching the screen; `launch <name>` opens an app on the Immij CD.
- `session.sh <app> <prefix> <sample>...` opens samples and screenshots each.
- `save.sh <app> <prefix>` tests saving on a locked disk and to the Desktop.
- `vm.py` drives the mouse. It finds the pointer in screenshots (the arrow by its Inside
  Macintosh shape, the crosshair by the colors it inverts) and moves by a measured table, since
  Mac OS accelerates the mouse.
  `open_sample` opens a sample by watching the screen at each step; under Carbon, Navigation
  Services starts on the Desktop, so pass `('imm', 'sam')` as the path.
- `drawtest.py` draws with every tool in an open Sprout window and checks each result.
- `all.sh <app> [carbon]` boots once and runs every test below against one build.
- `scrolltest.py` scrolls the canvas, palette, layer list and frame strip of a sprite that
  overflows them all, and edits the palette: adding, removing, reordering, the Color Picker and
  index 0's transparency.
- `shapetest.py` draws lines, rectangles and ellipses (with Shift held through QMP), and selects,
  moves, nudges and clears.
- `menutest.py` uses a command from each menu through the menu bar: Layer, Frame, Palette, Edit
  and Sprite.
- `palettetest.py` replaces the palette with a built-in one, loads `:Palettes:Sunset.gpl` from
  the Immij disk, exports it to the Desktop and loads the export back, then undoes it all.
- `viewtest.py` turns grids and onion skins on and off from the View menu, including its
  submenus, and checks where lines and tinted ghosts fall on the canvas.
- `previewtest.py` opens the floating Preview window and checks it follows drawing behind it, plays
  while the canvas stays put (even while drawing), scales, and closes; and Actual Size and Zoom to
  Fit.
- `cliptest.py` copies, pastes, cuts, flips and clears through the Edit and Sprite menus.
- `librarytest.py` saves a palette to the library, replaces with it, starts a new sprite with it
  from File > New's pop-up, and removes it.
- `export.sh <app> [carbon]` exports Sprout five ways through File > Export (`exporttest.py`: PNG,
  a GIF at 200%, TIFF, a PNG sequence and a grid spritesheet), copies the files off the
  emulator's disk to a new `build/vm/exported-*` folder, and checks with `exportcheck.cpp` that
  each is byte for byte what the core exports on the host, with its Mac file type and creator.
- `bench-run.sh` boots with `build/vm/Bench.dsk` as the CD (`classic/Bench/bench.sh` makes it),
  runs each build of the benchmark in turn, and prints their timings side by side.
- `roundtrip.sh` makes a sprite in Immij on Mac OS 9 (`roundtrip.py`: New, draw, Canvas Size,
  Save As), then copies it out of the emulator's disk, which macOS mounts read-only, to
  `build/vm/Roundtrip.imj` for the Swift core to check.
- `paneltest.py` uses the layers panel and the timeline: hiding, choosing, adding, renaming,
  reordering and deleting layers; stepping, adding, duplicating, deleting, timing, reordering
  and playing frames.
