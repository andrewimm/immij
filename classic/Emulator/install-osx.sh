#!/bin/bash
# install-osx.sh <Tiger installer .iso>: boots a Mac OS X 10.4 (PowerPC) installer DVD with an
# empty disk, to install Mac OS X into $VM/tiger.qcow2 once. Use your own installer; never commit
# it or the disk. A USB tablet gives the pointer absolute positions, so tests can click exactly.
[ -f "$1" ] || { echo "usage: install-osx.sh <Mac OS X Tiger installer .iso>"; exit 1; }
ISO="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
E="$(cd "$(dirname "$0")" && pwd)"
VM="${IMMIJ_VM:-$E/../../build/vm}"
mkdir -p "$VM" && cd "$VM"
[ -f tiger.qcow2 ] || qemu-img create -q -f qcow2 tiger.qcow2 20G
# OpenBIOS only reads partitioned discs. An image that's just the HFS+ volume (no "ER" driver
# descriptor at the start) is wrapped in an Apple Partition Map first, once, beside the disk.
if [ "$(head -c 2 "$ISO")" != "ER" ]; then
  [ -f tiger-installer.img ] || python3 -I "$E/apm_wrap.py" "$ISO" tiger-installer.img "Mac OS X Install DVD"
  ISO="$PWD/tiger-installer.img"
fi
exec qemu-system-ppc -M mac99,via=pmu -m 1536 -g 1024x768x32 -boot d \
  -drive file=tiger.qcow2,format=qcow2,media=disk \
  -drive file="$ISO",format=raw,media=cdrom,readonly=on \
  -device usb-tablet \
  -monitor unix:monitor.sock,server,nowait -qmp unix:qmp.sock,server,nowait -name "Tiger installer"
