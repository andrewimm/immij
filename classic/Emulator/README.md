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
- `paneltest.py` uses the layers panel and the timeline: hiding, choosing, adding, renaming,
  reordering and deleting layers; stepping, adding, duplicating, deleting, timing, reordering
  and playing frames.
