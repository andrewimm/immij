#!/bin/bash
# Builds Immij for 68k, PowerPC and Carbon inside the Retro68 sandbox (run there as
# `r68 classic/build.sh`), then makes build/Immij.dsk: one disk with all three and the samples.
set -e
cd "$(dirname "$0")"
T=/Retro68-build/toolchain
for target in m68k:m68k-apple-macos/cmake/retro68 ppc:powerpc-apple-macos/cmake/retroppc carbon:powerpc-apple-macos/cmake/retrocarbon; do
    name=${target%%:*}
    cmake -S App -B build/app-$name -DCMAKE_TOOLCHAIN_FILE=$T/${target#*:}.toolchain.cmake -DCMAKE_BUILD_TYPE=Release > build/app-$name.log 2>&1 || { tail -20 build/app-$name.log; exit 1; }
    cmake --build build/app-$name -j4 >> build/app-$name.log 2>&1 || { grep -E "error|warning" build/app-$name.log | head -30; exit 1; }
    echo "$name: $(wc -c < build/app-$name/Immij.bin) bytes"
done

# The Finder reads an app's icons only if its "has bundle" flag is set.
python3 Icons/bundle_bit.py build/app-*/Immij.bin

# hfsutils, which Retro68 brings, writes an HFS disk the way a Mac would.
H=$T/bin
disk=build/Immij.dsk
rm -f "$disk"
dd if=/dev/zero of="$disk" bs=1k count=8192 2> /dev/null
$H/hformat -l "Immij" "$disk" > /dev/null
$H/hmount "$disk" > /dev/null
$H/hcopy -m build/app-ppc/Immij.bin ":Immij"
$H/hcopy -m build/app-m68k/Immij.bin ":Immij 68k"
$H/hcopy -m build/app-carbon/Immij.bin ":Immij Carbon"
$H/hmkdir ":Samples"
sample() { $H/hcopy -r "$1" ":Samples:$2" && $H/hattrib -t IMJd -c IMMJ ":Samples:$2"; }
sample Samples/Sprout.imj "Sprout"
sample Samples/Bouncer.imj "Bouncer"
sample Tests/fixtures/tiles.imj "Tiles"
sample Tests/fixtures/picture.imj "Picture"
sample Tests/fixtures/unicode.imj "Tracing and Unicode"
sample Tests/fixtures/many.imj "Many"
sample Tests/fixtures/case-version-2.imj "From the Future"
sample Tests/fixtures/case-cel-row-too-long.imj "Damaged"
# A palette as it arrives from the web: a .gpl text file, with Unix line endings.
$H/hmkdir ":Palettes"
$H/hcopy -r Samples/Palettes/Sunset.gpl ":Palettes:Sunset.gpl" && $H/hattrib -t TEXT -c ttxt ":Palettes:Sunset.gpl"
$H/humount > /dev/null
echo "disk: $disk"
