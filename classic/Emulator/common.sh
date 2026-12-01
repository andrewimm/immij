# common.sh: sourced by the test scripts. Boots a clean Mac OS 9 with immij.dsk as a CD and
# waits, by watching the screen, until the Setup Assistant is up, then dismisses it.
E="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VM="${IMMIJ_VM:-$E/../../build/vm}"
mkdir -p "$VM" && cd "$VM"
key() { "$E/keys.sh" "$@"; }
type() { local s="$1" k=(); for ((i = 0; i < ${#s}; i++)); do c=${s:i:1}; [ "$c" = " " ] && k+=(spc) || k+=("$c"); done; "$E/keys.sh" "${k[@]}"; }
probe() { "$E/shot.sh" probe; python3 -I "$E/pixel.py" probe.png "$1" "$2"; }
# wait_for <x> <y> <r g b> <seconds>: until that pixel has that color.
wait_for() {
  local end=$((SECONDS + $4))
  while ((SECONDS < end)); do [ "$(probe "$1" "$2")" = "$3" ] && return 0; perl -e 'select(undef,undef,undef,2)'; done
  echo "timed out waiting for $3 at $1,$2"; return 1
}
# boot [disk]: the CD is immij.dsk unless another is given.
boot() {
  # Only one Mac at a time: they'd share the monitor socket.
  pkill -f "qemu-system-ppc.*Immij classic" && perl -e 'select(undef,undef,undef,2)'
  "$E/run.sh" "${1:-immij.dsk}" > qemu-run.log 2>&1 &
  for i in $(seq 1 60); do [ -S monitor.sock ] && break; perl -e 'select(undef,undef,undef,0.5)'; done
  wait_for 200 74 "204 204 255" 240 || exit 1
  perl -e 'select(undef,undef,undef,3)'
  key meta_l-q pause ret pause pause pause
}
# launch <name>: opens the Immij CD from the desktop, then the app whose name starts with <name>.
launch() {
  type imm; key pause meta_l-o pause pause pause
  type "$1"; key pause meta_l-o pause pause pause pause pause pause
}
