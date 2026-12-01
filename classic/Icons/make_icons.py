# Draws Immij's classic Finder icons and writes them as Rez resources (App/FinderIcons.r), as the
# modern app's icon for .imj files (App/Resources/ClassicDocument.icns, with macOS's iconutil),
# and as enlarged previews. Run: python3 classic/Icons/make_icons.py [preview folder]
#
# Era-appropriate means the way Mac OS 8 icons were made: drawn a pixel at a time at 32 x 32 and
# 16 x 16, outlined in black, lit from the top left, in 1-bit (ICN#, ics#), the 16-color system
# palette (icl4, ics4) and the 256-color system palette (icl8, ics8). The motif follows the modern
# app's icon: a green computer whose screen shows the sprout.
import os, struct, sys, zlib

HERE = os.path.dirname(os.path.abspath(__file__))

# The Mac's 16-color palette (clut 4), as the Finder draws icl4 icons.
MAC16 = [(0xFF, 0xFF, 0xFF), (0xFC, 0xF3, 0x05), (0xFF, 0x64, 0x02), (0xDD, 0x08, 0x06), (0xF2, 0x08, 0x84), (0x46, 0x00, 0xA5),
         (0x00, 0x00, 0xD4), (0x02, 0xAB, 0xEA), (0x1F, 0xB7, 0x14), (0x00, 0x64, 0x11), (0x56, 0x2C, 0x05), (0x90, 0x71, 0x3A),
         (0xC0, 0xC0, 0xC0), (0x80, 0x80, 0x80), (0x40, 0x40, 0x40), (0x00, 0x00, 0x00)]

def mac256():
    """The Mac's 256-color palette (clut 8): a 6 x 6 x 6 cube from white, then ramps of red,
    green, blue and grey without the cube's steps, then black."""
    out = []
    for i in range(215):
        out.append((0xFF - 0x33 * (i // 36), 0xFF - 0x33 * (i // 6 % 6), 0xFF - 0x33 * (i % 6)))
    ramp = [0xEE, 0xDD, 0xBB, 0xAA, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11]
    out += [(v, 0, 0) for v in ramp] + [(0, v, 0) for v in ramp] + [(0, 0, v) for v in ramp] + [(v, v, v) for v in ramp]
    out.append((0, 0, 0))
    return out
MAC256 = mac256()

# What each letter in a drawing is at each depth: an RGB from the 256-color palette, an index
# into the 16-color one, and black or white.
INK = {
    'K': ((0x00, 0x00, 0x00), 15, 1),  # outline
    'L': ((0xCC, 0xFF, 0xCC), 0, 0),   # case, lit edge
    'B': ((0x99, 0xCC, 0x99), 12, 0),  # case
    'D': ((0x66, 0x99, 0x66), 13, 0),  # case, shaded edge
    'S': ((0x00, 0x33, 0x00), 15, 1),  # screen
    'g': ((0x33, 0x66, 0x33), 14, 1),  # screen glare
    'G': ((0x66, 0xFF, 0x66), 8, 0),   # the sprout, glowing
    'w': ((0xFF, 0xFF, 0xCC), 0, 0),   # button
    'W': ((0xFF, 0xFF, 0xFF), 0, 0),   # paper
    'F': ((0xCC, 0xCC, 0xCC), 12, 0),  # paper's folded corner
    'f': ((0x99, 0x99, 0x99), 13, 1),  # fold's edge
}

def canvas(w, h):
    return [['.'] * w for _ in range(h)]

def rounded(img, x0, y0, x1, y1, r, fill, outline=None, lit=None, shade=None):
    """A rounded rectangle, inclusive, with an outline and lit and shaded inner edges."""
    def inside(x, y, inset):
        a0, b0, a1, b1, rr = x0 + inset, y0 + inset, x1 - inset, y1 - inset, max(0, r - inset)
        if x < a0 or x > a1 or y < b0 or y > b1:
            return False
        cx = a0 + rr if x < a0 + rr else a1 - rr if x > a1 - rr else x
        cy = b0 + rr if y < b0 + rr else b1 - rr if y > b1 - rr else y
        return (x - cx) ** 2 + (y - cy) ** 2 <= rr * rr + rr * 0.8
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            if not inside(x, y, 0):
                continue
            c = fill
            if outline and not inside(x, y, 1):
                c = outline
            elif lit and not inside(x, y, 2) and (not inside(x - 1, y - 1, 1) or not inside(x, y - 1, 1) or not inside(x - 1, y, 1)) and not (not inside(x + 1, y + 1, 1)):
                c = lit
            elif shade and not inside(x, y, 2):
                c = shade
            img[y][x] = c

def stamp(img, x0, y0, rows, ink):
    for y, row in enumerate(rows):
        for x, c in enumerate(row):
            if c == 'X':
                img[y0 + y][x0 + x] = ink

# The sprout, after the modern icon: a big leaf to the left, a higher one to the right, a stem
# that bends at its foot.
SPROUT = [
    "XXX.........",
    "XXXX....XXXX",
    ".XXXX..XXXXX",
    "..XXXX.XXXX.",
    "...XXX.XXX..",
    ".....XXX....",
    ".....XX.....",
    ".....X......",
    ".....X......",
    "....XX......",
]
SPROUT_SMALL = [
    "XX..XX",
    "XXX.XX",
    ".XXXX.",
    "..X...",
    ".XX...",
]
SPROUT_MID = [
    "XX......",
    "XXX..XXX",
    ".XXX.XX.",
    "..XXXX..",
    "...XX...",
    "...X....",
    "..XX....",
]
SPROUT_TINY = [
    "XX.XX",
    ".XXX.",
    "..X..",
    ".XX..",
]

def app32():
    img = canvas(32, 32)
    rounded(img, 1, 1, 30, 29, 4, 'B', 'K', 'L', 'D')
    rounded(img, 5, 4, 26, 21, 3, 'S', 'K')
    for x, y in [(8, 7), (9, 7), (10, 7), (8, 8), (8, 9)]:
        img[y][x] = 'g'
    stamp(img, 10, 8, SPROUT, 'G')
    for x in range(6, 15):
        img[25][x] = 'K'       # the floppy slot
    for x in range(21, 26):
        img[24][x] = 'w'
        img[25][x] = 'w'
        img[26][x] = 'D'
    # A foot, so it stands.
    for x in range(8, 24):
        img[30][x] = 'K'
    for x in range(9, 23):
        img[29][x] = img[29][x] if img[29][x] == 'K' else 'D'
    return img

def doc32():
    img = canvas(32, 32)
    # The page, with its top right corner folded down.
    for y in range(1, 31):
        for x in range(3, 29):
            img[y][x] = 'W'
    for x in range(3, 29):
        img[30][x] = 'K'
    for y in range(1, 31):
        img[y][3] = 'K'
        img[y][28] = 'K'
    for x in range(3, 22):
        img[1][x] = 'K'
    for i in range(7):     # the fold: shaded under its diagonal, nothing beyond it
        for x in range(22 + i, 29):
            img[1 + i][x] = '.'
        for x in range(22, 21 + i):
            img[1 + i][x] = 'F'
        img[1 + i][21 + i] = 'K'
        img[1 + i][21] = 'K'
    for x in range(21, 29):
        img[8][x] = 'K'
    for y in range(1, 9):
        img[y][21] = 'K'
    rounded(img, 8, 11, 23, 25, 2, 'S', 'K')
    stamp(img, 12, 15, SPROUT_MID, 'G')
    img[13][10] = img[13][11] = img[14][10] = 'g'
    return img

def app16():
    img = canvas(16, 16)
    rounded(img, 0, 0, 15, 14, 2, 'B', 'K', 'L', 'D')
    rounded(img, 2, 2, 13, 10, 1, 'S', 'K')
    stamp(img, 6, 4, SPROUT_TINY, 'G')
    for x in range(3, 7):
        img[12][x] = 'K'
    img[12][11] = img[12][12] = 'w'
    for x in range(4, 12):
        img[15][x] = 'K'
    return img

def doc16():
    img = canvas(16, 16)
    for y in range(0, 16):
        for x in range(2, 14):
            img[y][x] = 'W'
    for y in range(16):
        img[y][2] = img[y][13] = 'K'
    for x in range(2, 14):
        img[15][x] = 'K'
    for x in range(2, 10):
        img[0][x] = 'K'
    for i in range(4):
        for x in range(10 + i + 1, 14):
            img[i][x] = '.'
        img[i][10 + i] = 'K'
        for x in range(10, 10 + i):
            img[i][x] = 'F'
        img[i][10] = 'K'
    for x in range(10, 14):
        img[4][x] = 'K'
    rounded(img, 4, 6, 11, 13, 1, 'S', 'K')
    stamp(img, 5, 8, SPROUT_TINY, 'G')
    return img

# Encoding, as the Resource Manager stores icons.

def bits(img, test):
    out = b''
    for row in img:
        v = 0
        for x, c in enumerate(row):
            if test(c):
                v |= 1 << (len(row) - 1 - x)
        out += v.to_bytes(len(row) // 8, 'big')
    return out

def one_bit(img):
    icon = bits(img, lambda c: c != '.' and INK[c][2] == 1)
    mask = bits(img, lambda c: c != '.')
    return icon + mask

def nearest(rgb, palette):
    return min(range(len(palette)), key=lambda i: sum((a - b) ** 2 for a, b in zip(rgb, palette[i])))

def eight_bit(img):
    out = bytearray()
    for row in img:
        for c in row:
            if c == '.':
                out.append(0)  # white, masked off
            else:
                i = MAC256.index(INK[c][0]) if INK[c][0] in MAC256 else nearest(INK[c][0], MAC256)
                out.append(i)
    return bytes(out)

def four_bit(img):
    out = bytearray()
    for row in img:
        for x in range(0, len(row), 2):
            a, b = (0 if c == '.' else INK[c][1] for c in row[x:x + 2])
            out.append(a << 4 | b)
    return bytes(out)

def rez_hex(data, indent='    '):
    lines = []
    for i in range(0, len(data), 32):
        lines.append(indent + '$"' + data[i:i + 32].hex().upper() + '"')
    return '\n'.join(lines)

def png(path, img, depth, scale=8):
    """An enlarged preview, on a grey desktop, at one of the depths the Finder can show."""
    h, w = len(img), len(img[0])
    rows = []
    for y in range(h):
        row = []
        for x in range(w):
            c = img[y][x]
            if c == '.':
                rgb = (0x99, 0x99, 0xCC)  # the Mac OS 8 desktop's purple-grey
            elif depth == 8:
                rgb = MAC256[MAC256.index(INK[c][0]) if INK[c][0] in MAC256 else nearest(INK[c][0], MAC256)]
            elif depth == 4:
                rgb = MAC16[INK[c][1]]
            else:
                rgb = (0, 0, 0) if INK[c][2] else (0xFF, 0xFF, 0xFF)
            row += [rgb] * scale
        rows += [row] * scale
    raw = b''.join(b'\0' + bytes(v for p in r for v in p) for r in rows)
    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w * scale, h * scale, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')
    open(path, 'wb').write(data)

ICONS = {128: ('application', app32(), app16()), 129: ('document', doc32(), doc16())}

def png_rgba(path, img, scale):
    """The icon in its 256 colors, enlarged by whole pixels, see-through where masked off."""
    h, w = len(img), len(img[0])
    rows = []
    for y in range(h):
        row = []
        for x in range(w):
            c = img[y][x]
            if c == '.':
                rgba = (0, 0, 0, 0)
            else:
                rgba = MAC256[MAC256.index(INK[c][0]) if INK[c][0] in MAC256 else nearest(INK[c][0], MAC256)] + (255,)
            row += [rgba] * scale
        rows += [row] * scale
    raw = b''.join(b'\0' + bytes(v for p in r for v in p) for r in rows)
    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w * scale, h * scale, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b'')
    open(path, 'wb').write(data)

def modern_icon(name, big, small, out):
    """An .icns for macOS today, from the classic drawings: the 16-pixel one at 16 points, the
    32-pixel one above that, every size a whole-number enlargement so the pixels stay square."""
    import subprocess, tempfile
    with tempfile.TemporaryDirectory() as folder:
        iconset = os.path.join(folder, name + '.iconset')
        os.mkdir(iconset)
        for points in (16, 32, 128, 256, 512):
            for factor in (1, 2):
                pixels = points * factor
                drawing = small if pixels < 32 else big
                suffix = '' if factor == 1 else '@2x'
                png_rgba(os.path.join(iconset, 'icon_%dx%d%s.png' % (points, points, suffix)), drawing, pixels // len(drawing))
        subprocess.run(['iconutil', '-c', 'icns', iconset, '-o', out], check=True)

def check(img, size):
    assert len(img) == size and all(len(r) == size for r in img), 'icons are square'
    for row in img:
        for c in row:
            assert c == '.' or c in INK, 'unknown ink ' + c

def main():
    out = ['/* Immij\'s Finder icons, written by classic/Icons/make_icons.py. Do not edit; run that. */', '#include "Icons.r"', '']
    for rid, (name, big, small) in ICONS.items():
        check(big, 32)
        check(small, 16)
        out.append('/* The %s */' % name)
        out.append("resource 'ICN#' (%d) {\n    {\n%s,\n%s\n    }\n};" % (rid, rez_hex(one_bit(big)[:128], '        '), rez_hex(one_bit(big)[128:], '        ')))
        out.append("resource 'icl4' (%d) {\n%s\n};" % (rid, rez_hex(four_bit(big))))
        out.append("resource 'icl8' (%d) {\n%s\n};" % (rid, rez_hex(eight_bit(big))))
        out.append("resource 'ics#' (%d) {\n    {\n%s,\n%s\n    }\n};" % (rid, rez_hex(one_bit(small)[:32], '        '), rez_hex(one_bit(small)[32:], '        ')))
        out.append("resource 'ics4' (%d) {\n%s\n};" % (rid, rez_hex(four_bit(small))))
        out.append("resource 'ics8' (%d) {\n%s\n};" % (rid, rez_hex(eight_bit(small))))
        out.append('')
    open(os.path.join(HERE, '..', 'App', 'FinderIcons.r'), 'w').write('\n'.join(out))
    # The modern app shows classic .imj files with the classic document icon.
    modern_icon('ClassicDocument', doc32(), doc16(), os.path.join(HERE, '..', '..', 'App', 'Resources', 'ClassicDocument.icns'))
    if len(sys.argv) > 1:
        for rid, (name, big, small) in ICONS.items():
            for depth in (8, 4, 1):
                png(os.path.join(sys.argv[1], '%s-%d.png' % (name, depth)), big, depth)
                png(os.path.join(sys.argv[1], '%s-small-%d.png' % (name, depth)), small, depth, 16)

if __name__ == '__main__':
    main()
