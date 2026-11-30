#!/bin/bash
# Boots the installed Mac OS 9 from a throwaway overlay, so the clean install in macos9.qcow2
# never changes. The disk image given (default spike.dsk) appears as a CD.
E="$(cd "$(dirname "$0")" && pwd)"
# Disks, screenshots and the monitor socket live outside the repository.
VM="${IMMIJ_VM:-$E/../../build/vm}"
mkdir -p "$VM" && cd "$VM"
qemu-img create -q -f qcow2 -b macos9.qcow2 -F qcow2 run.qcow2
exec qemu-system-ppc -M mac99,via=pmu -m 512 -g 1024x768x32 -boot c \
  -drive file=run.qcow2,format=qcow2,media=disk \
  -drive file="${1:-spike.dsk}",format=raw,media=cdrom,readonly=on \
  -monitor unix:monitor.sock,server,nowait -qmp unix:qmp.sock,server,nowait -name "Immij classic"
