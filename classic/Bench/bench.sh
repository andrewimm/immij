#!/bin/bash
# bench.sh: builds Bench for 68k and PowerPC at -O3, -O2 and -Os, inside the Retro68 sandbox
# (`r68 classic/Bench/bench.sh`), and puts all six on build/Bench.dsk. Emulator/bench-run.sh
# runs them on Mac OS 9 and collects the results.
set -e
cd "$(dirname "$0")/.."
T=/Retro68-build/toolchain
H=$T/bin
mkdir -p build
disk=build/Bench.dsk
rm -f "$disk"
dd if=/dev/zero of="$disk" bs=1k count=4096 2> /dev/null
$H/hformat -l "Bench" "$disk" > /dev/null
# Numbered, so the Finder's type-to-select picks each with one key.
n=0
for target in 68k:m68k-apple-macos/cmake/retro68 PPC:powerpc-apple-macos/cmake/retroppc; do
    for opt in O3 O2 Os; do
        n=$((n + 1))
        name=${target%%:*}
        d=build/bench-$opt-$name
        cmake -S Bench -B $d -DCMAKE_TOOLCHAIN_FILE=$T/${target#*:}.toolchain.cmake -DCMAKE_BUILD_TYPE=Release \
            "-DCMAKE_CXX_FLAGS_RELEASE=-$opt -DNDEBUG" "-DBENCH_NAME=$name $opt" > $d.log 2>&1 || { tail -20 $d.log; exit 1; }
        cmake --build $d -j4 >> $d.log 2>&1 || { grep -E "error|warning" $d.log | head -20; exit 1; }
        $H/hmount "$disk" > /dev/null
        $H/hcopy -m $d/Bench.bin ":$n $name $opt"
        $H/humount > /dev/null
        echo "$name $opt: $(wc -c < $d/Bench.bin) bytes"
    done
done
