#!/bin/bash
# roundtrip.sh: runs roundtrip.py on a fresh Mac OS 9, then copies Desktop Folder:Roundtrip out of
# the emulator's disk (HFS+, which macOS still mounts read-only) to $VM/Roundtrip.imj.
# A Mac that sleeps mid-run freezes the emulator, and the run fails in odd ways: keep it awake.
[ -z "$IMMIJ_AWAKE" ] && IMMIJ_AWAKE=1 exec caffeinate -ims "$0" "$@"
source "$(dirname "$0")/common.sh"
boot; launch imm
python3 -I "$E/roundtrip.py"
pkill -f "qemu-system-ppc.*Immij classic"; perl -e 'select(undef,undef,undef,2)'
rm -f roundtrip.raw
qemu-img convert -O raw run.qcow2 roundtrip.raw
dev=$(hdiutil attach -readonly -nomount -imagekey diskimage-class=CRawDiskImage roundtrip.raw | awk '/Apple_HFS/ {print $1}' | head -1)
mnt="$VM/roundtrip-mount"
mkdir -p "$mnt"
mount -t hfs -r "$dev" "$mnt" && cp "$mnt/Desktop Folder/Roundtrip" Roundtrip.imj
umount "$mnt"; hdiutil detach "${dev%s*}" > /dev/null
rm -f roundtrip.raw
ls -la Roundtrip.imj
