#!/bin/bash
# bench-run.sh: runs the six builds on build/Bench.dsk (classic/Bench/bench.sh makes it; copy it
# to build/vm/Bench.dsk) on a fresh Mac OS 9, one after another, then copies their results off
# the emulator's disk into a new build/vm/bench-* folder and prints them side by side: each build
# runs twice, and every measurement is already the fastest of five tries.
# A Mac that sleeps mid-run freezes the emulator, and the run fails in odd ways: keep it awake.
[ -z "$IMMIJ_AWAKE" ] && IMMIJ_AWAKE=1 exec caffeinate -ims "$0" "$@"
source "$(dirname "$0")/common.sh"
builds=("68k O3" "68k O2" "68k Os" "PPC O3" "PPC O2" "PPC Os")
boot Bench.dsk
type ben; key pause meta_l-o pause pause pause
# Forwards, then backwards, so no build always runs at the same point in the session. Numbered
# 1 to 6 on the disk, so one key selects each; each quits when it's done.
finder=$(python3 -I "$E/menuapp.py")
for n in 1 2 3 4 5 6 6 5 4 3 2 1; do
  key $n pause meta_l-o
  # Done when the application menu, at the right of the menu bar, says Finder again.
  python3 -I "$E/menuapp.py" --until-not "$finder" 60 > /dev/null
  python3 -I "$E/menuapp.py" --until "$finder" 600 > /dev/null || echo "build $n didn't finish"
done
"$E/shot.sh" bench-done
pkill -f "qemu-system-ppc.*Immij classic"; perl -e 'select(undef,undef,undef,2)'
out="$VM/bench-$$"
mkdir -p "$out"
qemu-img convert -O raw run.qcow2 "$out.raw"
dev=$(hdiutil attach -readonly -nomount -imagekey diskimage-class=CRawDiskImage "$out.raw" | awk '/Apple_HFS/ {print $1}' | head -1)
mkdir -p "$out-mount"
mount -t hfs -r "$dev" "$out-mount" && for b in "${builds[@]}"; do cp "$out-mount/Desktop Folder/Bench $b" "$out/" 2>/dev/null || echo "no results from $b"; done
umount "$out-mount"; hdiutil detach "${dev%s*}" > /dev/null
rm -f "$out.raw"; rmdir "$out-mount"
# Each file holds two passes: the faster of the two for each measurement.
for b in "${builds[@]}"; do
  [ -f "$out/Bench $b" ] || continue
  tr '\r' '\n' < "$out/Bench $b" | awk -v b="$b" '$NF == "ms" { k = $1 (NF == 4 ? "-" $2 : ""); v = $(NF - 1); if (!(k in best) || v < best[k]) best[k] = v; if (!(k in seen)) { seen[k] = 1; order[++n] = k } }
    END { print b; for (i = 1; i <= n; i++) printf "%-12s %6d ms\n", order[i], best[order[i]] }' > "$out/$b.txt"
done
paste "$out"/*.txt 2>/dev/null | column -t -s $'\t'
echo "results in $out"
