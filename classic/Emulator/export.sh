#!/bin/bash
# export.sh <app> [carbon]: on a fresh Mac OS 9, exports Sprout five ways with exporttest.py, then
# copies the files off the emulator's disk (HFS+, which macOS mounts read-only) and checks them
# byte for byte against the core's own exports, with exportcheck.
# A Mac that sleeps mid-run freezes the emulator, and the run fails in odd ways: keep it awake.
[ -z "$IMMIJ_AWAKE" ] && IMMIJ_AWAKE=1 exec caffeinate -ims "$0" "$@"
source "$(dirname "$0")/common.sh"
first="('sam',)"; [ "$2" = carbon ] && first="('imm', 'sam')"
clang++ -std=c++17 -O1 "$E"/../Core/*.cpp "$E/exportcheck.cpp" -o exportcheck || exit 1
boot; launch "$1"
python3 -I -c "import sys; sys.path.insert(0, '$E'); import vm; vm.open_sample('spr', path=$first)"
python3 -I "$E/exporttest.py"
pkill -f "qemu-system-ppc.*Immij classic"; perl -e 'select(undef,undef,undef,2)'
# A fresh folder each run: nothing is deleted from it.
out="$VM/exported-$$"
mkdir -p "$out"
qemu-img convert -O raw run.qcow2 "$out.raw"
dev=$(hdiutil attach -readonly -nomount -imagekey diskimage-class=CRawDiskImage "$out.raw" | awk '/Apple_HFS/ {print $1}' | head -1)
mnt="$out-mount"
mkdir -p "$mnt"
mount -t hfs -r "$dev" "$mnt" && for f in Sprout.png Sprout.gif Sprout.tiff Sprout_0{1,2,3,4}.png Sheet.png Sheet.json; do
  cp -p "$mnt/Desktop Folder/$f" "$out/" 2>/dev/null
  xattr -wx com.apple.FinderInfo "$(xattr -px com.apple.FinderInfo "$mnt/Desktop Folder/$f" 2>/dev/null)" "$out/$f" 2>/dev/null
done
umount "$mnt"; hdiutil detach "${dev%s*}" > /dev/null
rm -f "$out.raw"; rmdir "$mnt"
./exportcheck "$E/../Samples/Sprout.imj" "$out"
echo "files in $out"
