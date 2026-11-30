# bundle_bit.py <app.bin>...: sets the Finder's "has bundle" flag in MacBinary files, so the
# Finder reads the app's BNDL and shows its icons. Retro68 doesn't set it, and Rez can't.
# MacBinary II keeps the flags' high byte at offset 73 and a CRC of the header at 124.
import sys

def crc16(data):  # CRC-16/XMODEM, as MacBinary II uses
    crc = 0
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = (crc << 1 ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc

for path in sys.argv[1:]:
    data = bytearray(open(path, 'rb').read())
    assert data[0] == 0 and 1 <= data[1] <= 63, path + " isn't MacBinary"
    assert crc16(data[:124]) == int.from_bytes(data[124:126], 'big'), path + ': its header CRC is wrong'
    data[73] |= 0x20  # kHasBundle, 0x2000 in the flags
    data[124:126] = crc16(data[:124]).to_bytes(2, 'big')
    open(path, 'wb').write(data)
