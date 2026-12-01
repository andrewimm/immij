#!/bin/bash
# all.sh <app> [carbon]: boots a clean Mac, launches the app whose name starts with <app>, and
# runs every test: drawing, the panels, scrolling and the palette, shapes, menus, grids and onion
# skins, the preview, the clipboard, palettes and the library. Pass `carbon` for the Carbon build,
# whose Open dialog starts on the Desktop.
# A Mac that sleeps mid-run freezes the emulator, and the run fails in odd ways: keep it awake.
[ -z "$IMMIJ_AWAKE" ] && IMMIJ_AWAKE=1 exec caffeinate -ims "$0" "$@"
source "$(dirname "$0")/common.sh"
boot; launch "$1"
first="('sam',)"; [ "$2" = carbon ] && first="('imm', 'sam')"
run() { python3 -I -c "import sys; sys.path.insert(0, '$E'); import vm; vm.open_sample('spr', path=$1)"; }
run "$first"; python3 -I "$E/drawtest.py" | grep -E "FAIL|passed" | sed 's/^/drawing: /'
run "()"; python3 -I "$E/paneltest.py" | grep -E "FAIL|passed" | sed 's/^/panels: /'
key meta_l-w pause meta_l-d pause pause
IMMIJ_IN_SAMPLES=1 python3 -I "$E/scrolltest.py" | grep -E "FAIL|passed" | sed 's/^/scrolling and palette: /'
key meta_l-w pause meta_l-d pause pause
run "()"; python3 -I "$E/shapetest.py" | grep -E "FAIL|passed" | sed 's/^/shapes and selection: /'
key meta_l-w pause meta_l-d pause pause
run "()"; python3 -I "$E/menutest.py" | grep -E "FAIL|passed" | sed 's/^/menus: /'
key meta_l-w pause meta_l-d pause pause
[[ $1 == *6* ]] && export IMMIJ_68K=1
run "()"; python3 -I "$E/viewtest.py" | grep -E "FAIL|passed" | sed 's/^/grids and onion skins: /'
key meta_l-w pause meta_l-d pause pause
run "()"; python3 -I "$E/previewtest.py" | grep -E "FAIL|passed" | sed 's/^/preview and zoom: /'
key meta_l-w pause meta_l-d pause pause
run "()"; python3 -I "$E/cliptest.py" | grep -E "FAIL|passed" | sed 's/^/clipboard and flips: /'
key meta_l-w pause meta_l-d pause pause
run "()"; python3 -I "$E/palettetest.py" | grep -E "FAIL|passed" | sed 's/^/palettes: /'
key meta_l-w pause meta_l-d pause pause
# The palette test left Open on the Desktop.
run "('imm', 'sam')"; python3 -I "$E/librarytest.py" | grep -E "FAIL|passed" | sed 's/^/library: /'
