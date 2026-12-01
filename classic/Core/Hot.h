// The apps are built for size (build.sh), a third smaller than at -O3, which keeps both the 68k
// and PowerPC apps on one floppy with room to grow. What runs for every pixel or every mouse
// move is marked to be built for speed instead: the canvas loops and the drawing tools. In Mac OS
// 9's 68k emulator (classic/Bench) those run as fast as at -O3, and the rest a little slower.
#pragma once
#if defined(__GNUC__) && !defined(__clang__)
#define IMMIJ_HOT __attribute__((optimize("O3")))
#else
#define IMMIJ_HOT
#endif
