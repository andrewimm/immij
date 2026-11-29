#!/bin/bash
# Builds every classic target inside the Retro68 sandbox: run there as `r68 classic/build.sh`.
set -e
cd "$(dirname "$0")"
T=/Retro68-build/toolchain
for target in m68k:m68k-apple-macos/cmake/retro68 ppc:powerpc-apple-macos/cmake/retroppc carbon:powerpc-apple-macos/cmake/retrocarbon; do
    name=${target%%:*}
    cmake -S Spike -B build/$name -DCMAKE_TOOLCHAIN_FILE=$T/${target#*:}.toolchain.cmake -DCMAKE_BUILD_TYPE=Release > build/$name.log 2>&1 || { tail -20 build/$name.log; exit 1; }
    cmake --build build/$name -j4 >> build/$name.log 2>&1 || { grep -E "error|warning" build/$name.log | head -30; exit 1; }
    echo "$name: $(ls build/$name/*.dsk build/$name/*.bin 2>/dev/null | xargs -n1 basename | tr '\n' ' ')"
done
