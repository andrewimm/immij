## What's new

_Write this before publishing._

## Immij for classic Macs

GitHub won't talk to a browser from 1999, so download on a modern computer and carry it over.

| Download | For |
| --- | --- |
| **Immij-{{VERSION}}-Classic.dsk** | Mac OS 7.5 through 9: all three apps, a Read Me, samples and a palette |
| **Immij-{{VERSION}}-Floppy.dsk** | The same, minus Carbon, on a 1.44 MB floppy |
| **Immij-{{VERSION}}-Tiger.dmg** | Mac OS X 10.4 Tiger, PowerPC: Immij Carbon, native |
| **Immij-{{VERSION}}-PowerPC.hqx**, **-68k.hqx**, **-Carbon.hqx** | Each app alone, for StuffIt Expander |

**Getting it onto your Mac:**

- **Emulators** (SheepShaver, Basilisk II, QEMU, Infinite Mac): add `Classic.dsk` as a disk.
  Mini vMac's color Mac II build reads the floppy.
- **BlueSCSI or ZuluSCSI**: copy `Classic.dsk` to the SD card as a CD image, named the way your
  device's documentation asks.
- **FloppyEmu**: put `Floppy.dsk` on its SD card. Or write a real floppy with a USB floppy drive.
- **A CD**: burn `Classic.dsk` as a disc image. Any old Mac reads it.
- **Over the network** (AppleShare, FTP, a file server): send the `.hqx` for your Mac and open it
  with StuffIt Expander, which comes with Mac OS 8 and 9.
- **Tiger**: double-click the `.dmg` and drag Immij Carbon to Applications.

Which app? **Immij 68k** for 68k Macs with color and System 7.5 or later, **Immij** for PowerPC
Macs on Mac OS 7.5 through 9, **Immij Carbon** for Mac OS 9 with CarbonLib or Mac OS X. They all
open and save `.imj` sprites, and so does the modern Immij for macOS.

`SHA256SUMS` lists each file's checksum.
