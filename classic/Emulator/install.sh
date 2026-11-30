#!/bin/bash
# install.sh <installer.iso>: boots a Mac OS 9.2.2 installer CD with an empty hard disk, to
# install Mac OS into $VM/macos9.qcow2 once. Use your own installer; never commit it or the disk.
[ -f "$1" ] || { echo "usage: install.sh <Mac OS 9 installer .iso>"; exit 1; }
ISO="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
E="$(cd "$(dirname "$0")" && pwd)"
# Disks, screenshots and the monitor socket live outside the repository.
VM="${IMMIJ_VM:-$E/../../build/vm}"
mkdir -p "$VM" && cd "$VM"
[ -f macos9.qcow2 ] || qemu-img create -q -f qcow2 macos9.qcow2 2G
exec qemu-system-ppc -M mac99,via=pmu -m 512 -g 1024x768x32 -boot d \
  -drive file=macos9.qcow2,format=qcow2,media=disk \
  -drive file="$ISO",format=raw,media=cdrom,readonly=on \
  -monitor unix:monitor.sock,server,nowait -name "Mac OS 9 installer"
