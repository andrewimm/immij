#!/bin/bash
# more.sh <keys...>: types into the running Mac without booting; words are typed, :k sends key k.
E="$(cd "$(dirname "$0")" && pwd)"
# Disks, screenshots and the monitor socket live outside the repository.
VM="${IMMIJ_VM:-$E/../../build/vm}"
mkdir -p "$VM" && cd "$VM"
for a in "$@"; do
  case $a in :*) "$E/keys.sh" "${a#:}";; @*) "$E/shot.sh" "${a#@}";; *) k=(); for ((i = 0; i < ${#a}; i++)); do k+=("${a:i:1}"); done; "$E/keys.sh" "${k[@]}";; esac
done
