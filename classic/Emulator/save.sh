#!/bin/bash
# save.sh <app> <prefix>: opens Sprout, tries saving onto the CD (locked), saves a copy to the
# Desktop, closes it, opens the copy again; screenshots along the way.
source "$(dirname "$0")/common.sh"
boot; launch "$1"; p=$2
key meta_l-o pause pause; type sam; key ret pause pause; type spr; key ret pause pause pause
key meta_l-s pause pause pause; "$E/shot.sh" "$p-locked"; key ret pause
key meta_l-shift-s pause pause pause meta_l-d pause pause; "$E/shot.sh" "$p-put"; key ret pause pause pause
key meta_l-w pause pause meta_l-o pause pause; type spr; key pause; "$E/shot.sh" "$p-get"; key ret pause pause pause pause
"$E/shot.sh" "$p-reopened"
