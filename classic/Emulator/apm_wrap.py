# apm_wrap.py <volume image> <out.img> [name]: wraps a bare HFS or HFS+ volume in an Apple Partition
# Map, as real Mac discs are laid out. OpenBIOS (QEMU's Mac firmware) only finds files on
# partitioned media, so a DVD image that's just the volume won't boot until it's wrapped.
import os, struct, sys

BLOCK, START = 512, 64  # the volume starts 32 KB in, after the map

def entry(count, start, size, name, kind, status):
    """One 512-byte partition map entry ('PM')."""
    e = struct.pack('>2sHIII32s32sIIIII', b'PM', 0, count, start, size, name.encode('mac_roman')[:31], kind.encode()[:31],
                    0, size, status, 0, 0)
    return e.ljust(BLOCK, b'\0')

def main():
    src, out = sys.argv[1], sys.argv[2]
    name = sys.argv[3] if len(sys.argv) > 3 else 'Volume'
    size = os.path.getsize(src)
    blocks = (size + BLOCK - 1) // BLOCK
    total = START + blocks
    ddm = struct.pack('>2sHI', b'ER', BLOCK, total).ljust(BLOCK, b'\0')  # driver descriptor, no drivers
    with open(out, 'wb') as f:
        f.write(ddm)
        f.write(entry(2, 1, START - 1, 'Apple', 'Apple_partition_map', 0x3))
        f.write(entry(2, START, blocks, name, 'Apple_HFS', 0x40000033))
        f.write(b'\0' * BLOCK * (START - 3))
        with open(src, 'rb') as s:
            while True:
                chunk = s.read(16 << 20)
                if not chunk:
                    break
                f.write(chunk)
        f.write(b'\0' * (total * BLOCK - f.tell()))

if __name__ == '__main__':
    main()
