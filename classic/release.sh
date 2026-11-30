#!/bin/bash
# release.sh <version>: builds classic Immij as <version> and makes its downloads in classic/dist.
# Runs where Retro68 does: `r68 classic/release.sh 0.4` in the sandbox, or the Retro68 container
# in .github/workflows/release.yml. release-tiger.sh then makes the Mac OS X disk image on a Mac.
#
#   Immij-<version>-Classic.dsk   all three apps, for Mac OS 7.5 to 9 in emulators, on BlueSCSI,
#                                 or burned to a CD
#   Immij-<version>-Floppy.dsk    Immij and Immij 68k on a 1.44 MB floppy, for FloppyEmu,
#                                 Mini vMac and real floppies
#   Immij-<version>-<app>.hqx     each app alone, in BinHex for StuffIt Expander
#
# Each disk also has a Read Me, the samples and a palette. A Mac only sees an app's resource fork
# and Finder type if something carries them, and these formats do; a bare file wouldn't.
set -e
cd "$(dirname "$0")"
version=${1:?usage: release.sh <version>, such as 0.4}
IMMIJ_VERSION=$version ./build.sh

H=/Retro68-build/toolchain/bin
rm -rf dist
mkdir dist

# disk <file> <kilobytes> <build>...: an HFS disk named for the version, with those apps.
disk() {
    local file=$1 kb=$2
    shift 2
    dd if=/dev/zero of="$file" bs=1k count="$kb" 2> /dev/null
    $H/hformat -l "Immij $version" "$file" > /dev/null
    $H/hmount "$file" > /dev/null
    for build in "$@"; do
        case $build in
            ppc) name="Immij" ;;
            m68k) name="Immij 68k" ;;
            carbon) name="Immij Carbon" ;;
        esac
        $H/hcopy -m "build/app-$build/Immij.bin" ":$name"
    done
    # Text mode turns line feeds into returns and makes it a SimpleText document.
    $H/hcopy -t ReadMe.txt ":Read Me"
    $H/hattrib -c ttxt ":Read Me"
    $H/hmkdir ":Samples"
    for sample in Sprout Bouncer; do
        $H/hcopy -r "Samples/$sample.imj" ":Samples:$sample"
        $H/hattrib -t IMJd -c IMMJ ":Samples:$sample"
    done
    $H/hmkdir ":Palettes"
    $H/hcopy -r Samples/Palettes/Sunset.gpl ":Palettes:Sunset.gpl"
    $H/hattrib -t TEXT -c ttxt ":Palettes:Sunset.gpl"
    $H/humount > /dev/null
}

disk "dist/Immij-$version-Classic.dsk" 3072 ppc m68k carbon
disk "dist/Immij-$version-Floppy.dsk" 1440 ppc m68k

# BinHex, from the disk, so each file carries its type, creator and icons.
$H/hmount "dist/Immij-$version-Classic.dsk" > /dev/null
$H/hcopy -b ":Immij" "dist/Immij-$version-PowerPC.hqx"
$H/hcopy -b ":Immij 68k" "dist/Immij-$version-68k.hqx"
$H/hcopy -b ":Immij Carbon" "dist/Immij-$version-Carbon.hqx"
$H/humount > /dev/null

ls -l dist
