# macbinary.py <file.bin> <destination>: unpacks a MacBinary file onto this Mac's disk, with its
# resource fork and its Finder type, creator and flags, so hdiutil can carry it into a disk image
# for Mac OS X. Retro68 writes apps as MacBinary; release-tiger.sh uses this for Immij Carbon.
import struct, subprocess, sys

source, destination = sys.argv[1], sys.argv[2]
data = open(source, 'rb').read()
header = data[:128]
file_type, creator = header[65:69], header[69:73]
flags = header[73] << 8 | header[101]
data_length, resource_length = struct.unpack('>II', header[83:91])
padded = (data_length + 127) // 128 * 128
open(destination, 'wb').write(data[128:128 + data_length])
open(destination + '/..namedfork/rsrc', 'wb').write(data[128 + padded:128 + padded + resource_length])
# FinderInfo: type, creator and flags, with "inited" cleared so the Finder places the icon afresh.
info = file_type + creator + struct.pack('>H', flags & ~0x0100) + bytes(22)
subprocess.run(['xattr', '-wx', 'com.apple.FinderInfo', info.hex(), destination], check=True)
