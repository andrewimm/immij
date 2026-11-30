#!/bin/bash
# shot.sh <name>: saves the guest screen as <name>.png
E="$(cd "$(dirname "$0")" && pwd)"
# Disks, screenshots and the monitor socket live outside the repository.
VM="${IMMIJ_VM:-$E/../../build/vm}"
mkdir -p "$VM" && cd "$VM"
printf 'screendump %s/%s.ppm\n' "$PWD" "$1" | nc -U -w 2 monitor.sock > /dev/null; perl -e 'select(undef,undef,undef,0.8)'
sips -s format png "$1.ppm" --out "$1.png" >/dev/null 2>&1 && rm "$1.ppm"
