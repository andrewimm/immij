#!/bin/bash
# all.sh <app> [carbon]: boots a clean Mac, launches the app whose name starts with <app>, and
# runs every test: drawing, the panels, then scrolling and the palette. Pass `carbon` for the
# Carbon build, whose Open dialog starts on the Desktop.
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
