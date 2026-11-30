#!/bin/bash
# keys.sh <qemu key>... : types keys into the guest through the monitor, pausing between them.
E="$(cd "$(dirname "$0")" && pwd)"
# Disks, screenshots and the monitor socket live outside the repository.
VM="${IMMIJ_VM:-$E/../../build/vm}"
mkdir -p "$VM" && cd "$VM"
for k in "$@"; do
  case $k in pause) perl -e 'select(undef,undef,undef,1.5)';; *) printf 'sendkey %s\n' "$k" | nc -U -w 1 monitor.sock > /dev/null; perl -e 'select(undef,undef,undef,0.25)';; esac
done
