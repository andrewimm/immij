#!/bin/bash
# run-osx.sh [disk]: boots the Mac OS X Tiger install from a throwaway overlay, so the clean
# install in tiger.qcow2 never changes, with a disk image (default immij.dsk) as a CD.
E="$(cd "$(dirname "$0")" && pwd)"
VM="${IMMIJ_VM:-$E/../../build/vm}"
mkdir -p "$VM" && cd "$VM"
qemu-img create -q -f qcow2 -b tiger.qcow2 -F qcow2 tiger-run.qcow2
exec qemu-system-ppc -M mac99,via=pmu -m 1536 -g 1024x768x32 -boot c \
  -drive file=tiger-run.qcow2,format=qcow2,media=disk \
  -drive file="${1:-immij.dsk}",format=raw,media=cdrom,readonly=on \
  -device usb-tablet \
  -monitor unix:monitor.sock,server,nowait -qmp unix:qmp.sock,server,nowait -name "Immij on Tiger"
