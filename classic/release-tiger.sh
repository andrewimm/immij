#!/bin/bash
# release-tiger.sh <version> [Immij Carbon as MacBinary]: on a Mac, after release.sh, makes
# dist/Immij-<version>-Tiger.dmg: Immij Carbon with its resource fork, the Read Me, samples and a
# palette, on a disk image Mac OS X 10.4 mounts. That means HFS+, an Apple partition map, and zlib
# compression: today's hdiutil defaults (APFS, GUID partitions, LZFSE) are all too new for Tiger.
set -e
cd "$(dirname "$0")"
version=${1:?usage: release-tiger.sh <version> [app.bin]}
app=${2:-build/app-carbon/Immij.bin}
work=$(mktemp -d)
stage="$work/Immij $version"
mkdir -p "$stage/Samples" "$stage/Palettes" dist

python3 Icons/macbinary.py "$app" "$stage/Immij Carbon"
cp ReadMe.txt "$stage/Read Me.txt"
for sample in Sprout Bouncer; do cp "Samples/$sample.imj" "$stage/Samples/$sample.imj"; done
cp Samples/Palettes/Sunset.gpl "$stage/Palettes/Sunset.gpl"
# Tiger still opens documents by creator, so the samples open in Immij Carbon.
python3 Icons/finderinfo.py IMJd IMMJ "$stage/Samples/Sprout.imj" "$stage/Samples/Bouncer.imj"
python3 Icons/finderinfo.py TEXT ttxt "$stage/Read Me.txt" "$stage/Palettes/Sunset.gpl"

dmg="dist/Immij-$version-Tiger.dmg"
rm -f "$dmg"
hdiutil create -quiet -volname "Immij $version" -srcfolder "$stage" -fs HFS+ -layout SPUD -format UDZO -o "$dmg"
rm -rf "$work"
ls -l "$dmg"
