#!/bin/bash
# session.sh <app> <prefix> <sample>...: opens several samples in one boot, screenshotting each
# as <prefix>-<n>.png. Alerts are dismissed with Return after their shot.
source "$(dirname "$0")/common.sh"
app=$1 prefix=$2; shift 2
boot; launch "$app"
n=0; first=1
for s in "$@"; do
  key meta_l-o pause pause
  [ $first = 1 ] && { type sam; key ret pause pause; first=0; }
  type "$s"; key ret pause pause pause pause
  n=$((n + 1)); "$E/shot.sh" "$prefix-$n"
  key ret pause
done
