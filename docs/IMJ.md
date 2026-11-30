# The `.imj` format

`.imj` is Immij's single-file format: the one that classic Mac OS reads and writes, and the one to
send to people. It is written as if Immij 1.0 had shipped for Mac OS in 1997 and the format had
grown from there. Immij didn't exist then; the history is a design device, and it keeps the
format honest about what a Mac of that era could handle.

| Era | Format | |
| --- | --- | --- |
| Immij 1.0, Mac OS 7.5 to 9 (1997) | `.imj` chunks marked **1.0** | Runs on a 68k Mac with a few megabytes free |
| Immij 2.0, Carbon for Mac OS 9 and X (2001) | `.imj` plus chunks marked **2.0** | Unicode names, exact timing, a tracing image |
| Immij 2026 | `.immij` package | JSON, indexed PNG and CSV in a folder; opens `.imj` and saves copies as one |

## Finding the file

On classic Mac OS a document needs no extension. The Finder knows it by:

- **type** `IMJd`
- **creator** `IMMJ`

Files saved for other systems are named with `.imj`, three letters for the benefit of DOS and
Windows. The modern app sets the type and creator when it writes a file, so a copy carried to an
old Mac on intact HFS media opens with a double-click.

## Structure

An `.imj` file is an [EA IFF 85](https://wiki.amigaos.net/wiki/EA_IFF_85_Standard_for_Interchange_Format_Files)
`FORM`, the same structure as Apple's AIFF sound files:

```
"FORM"  u32 size  "IMJ "  chunk...
```

Each chunk is a four-character code, a `u32` length, the data, and one zero byte of padding when
the length is odd. The length doesn't count the padding.

- All numbers are big-endian, the native order of 68k and PowerPC.
- `u8`, `u16`, `u32` are unsigned; `f64` is an IEEE 754 double.
- `pstr` is a Pascal string: a `u8` length, then that many bytes of Mac OS Roman text.
- **Readers skip chunks they don't know.** An editor that opens an `.imj` and saves it back over
  itself must write those chunks back unchanged. This is how newer files survive older apps.
- Chunks may appear in any order after `HEAD`, which comes first.

## Chunks from Immij 1.0

### `HEAD`: required, first

| Type | Field | |
| --- | --- | --- |
| `u16` | version | `1`. Raised only by a change that old readers would misread, never for new chunks |
| `u16` | width | 1 to 4096 pixels |
| `u16` | height | 1 to 4096 pixels |
| `u16` | layer count | at least 1 |
| `u16` | frame count | at least 1 |
| `u16` | flags | bit 0: palette index 0 is transparent. Others are 0 |
| `u16` | tile width | 4 to 128, or 0 with no tileset |
| `u16` | tile height | 4 to 128, or 0 with no tileset |

### `CLUT`: required

The palette, laid out like a Mac color table.

| Type | Field | |
| --- | --- | --- |
| `pstr` | name | |
| `u16` | count | 1 to 256 |
| `u16` × 3 × count | colors | red, green, blue, each 0 to 65535 |

Immij keeps 8 bits per channel and writes each as `value × 257`. Readers round other values to the
nearest 8-bit value. Index 0 is drawn as transparent when the `HEAD` flag says so.

### `LAYR`: required

Layers from bottom to top, `layer count` of them.

| Type | Field | |
| --- | --- | --- |
| `u16` | flags | bit 0 visible, bit 1 locked, bit 2 tile layer |
| `pstr` | name | |

### `FRAM`: required

`frame count` durations, each a `u16` in ticks, the Mac's 1/60 of a second: 1 to 600.

### `CEL `: one per non-blank layer and frame

| Type | Field | |
| --- | --- | --- |
| `u16` | layer | index into `LAYR`; must be a pixel layer |
| `u16` | frame | index into `FRAM` |
| bytes | pixels | `height` rows of `width` palette indices, each row packed with PackBits |

A missing cel is blank. No two `CEL ` chunks have the same layer and frame.

### `TSET`: required when the tile size isn't 0

| Type | Field | |
| --- | --- | --- |
| `u16` | count | tiles including tile 0, which is always empty and not stored: 1 to 4096 |
| bytes | pixels | tiles 1 to count − 1, each `tile height` rows of `tile width` indices, each row packed with PackBits |

### `TMAP`: one per non-blank tile layer and frame

| Type | Field | |
| --- | --- | --- |
| `u16` | layer | must be a tile layer |
| `u16` | frame | |
| `u16` | columns | `⌈width ÷ tile width⌉` |
| `u16` | rows | `⌈height ÷ tile height⌉` |
| bytes | cells | `rows` rows of `columns` cells, each row packed with PackBits as big-endian `u16`s |

A cell's bits 0 to 11 are the tile number, bit 14 flips it vertically, bit 15 mirrors it
horizontally, and bits 12 and 13 are 0. Tile 0 is empty, and an empty cell has no flip bits set.

### PackBits

The run-length scheme in every classic Mac's ROM, as `PackBits` and `UnpackBits`. Each row is a
sequence of runs, each starting with a signed header byte `n`:

- `0` to `127`: the next `n + 1` bytes are copied as they are.
- `−1` to `−127`: the next byte is repeated `1 − n` times.
- `−128`: nothing; skip it.

A row never runs into the next. A row of `w` bytes packs to at most `w + ⌈w ÷ 128⌉` bytes.

## Chunks from Immij 2.0

Optional, and skipped by 1.0 readers. Each must still agree with the 1.0 data it extends. An older
editor can change that data without knowing these chunks exist, so where they disagree the 1.0
data wins.

### `UNAM`: names in Unicode

| Type | Field |
| --- | --- |
| `u16` + bytes | the palette's name in UTF-8, after its length in bytes |
| `u16` + bytes | each layer's name, in `LAYR` order |

A name here is used only when converting it to Mac OS Roman (with `?` for characters it lacks, and
cut to 255 bytes) gives exactly the name in `CLUT` or `LAYR`. If the counts don't match `LAYR`, the
whole chunk is ignored.

### `MSEC`: exact timing

`frame count` durations as `u16` milliseconds, 10 to 10000. Each is used only when it rounds to
the tick count in `FRAM`. Otherwise the frame lasts `ticks × 1000 ÷ 60` milliseconds.

### `TRAC`: a picture to trace

| Type | Field | |
| --- | --- | --- |
| `f64` | x | left edge, in sprite pixels |
| `f64` | y | top edge |
| `f64` | scale | sprite pixels per picture pixel |
| `f64` | opacity | 0 to 1 |
| `u16` | flags | bit 0 visible, bit 1 drawn in front of the art |
| `pstr` | file extension | the picture's format, such as `png` or `jpg` |
| `u16` + bytes | name | UTF-8 |
| bytes | picture | the original file, to the end of the chunk |

The tracing is never part of the art. A reader that can't decode the picture doesn't show it, and
one whose fields are cut short drops the chunk. An editor without tracings keeps an intact `TRAC`
chunk when it saves, as it does any chunk it doesn't use.

## Limits

Readers refuse files that would expand past what the device can hold. Immij's limit is 2 GB of
pixels, counting cels and maps; a classic Mac's is the memory the app has.

## Example

A 2 × 1 sprite, one layer, one frame of 6 ticks, colors black and white, the second pixel white:

```
46 4F 52 4D 00 00 00 5A  49 4D 4A 20              FORM, 90 bytes, "IMJ "
48 45 41 44 00 00 00 10  00 01 00 02 00 01 00 01  HEAD: version 1, 2 x 1, 1 layer,
00 01 00 01 00 00 00 00                                 1 frame, index 0 transparent, no tiles
43 4C 55 54 00 00 00 0F  00 00 02 00 00 00 00 00  CLUT: no name, 2 colors: black,
00 FF FF FF FF FF FF 00                                 white, then a padding byte
4C 41 59 52 00 00 00 04  00 01 01 41              LAYR: visible, named "A"
46 52 41 4D 00 00 00 02  00 06                    FRAM: 6 ticks
43 45 4C 20 00 00 00 07  00 00 00 00 01 00 01 00  CEL: layer 0, frame 0, packed row
                                                        "01 00 01", then padding
```

The packed row is a literal run (`01`: copy the next two bytes), then indices `0` and `1`.
This example is checked against the encoder by a test, so it stays accurate.
