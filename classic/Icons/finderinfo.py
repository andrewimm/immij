# finderinfo.py <type> <creator> <file>...: gives files a classic Finder type and creator, for
# Mac OS X versions that still open documents by creator.
import subprocess, sys

file_type, creator = sys.argv[1].encode('mac_roman'), sys.argv[2].encode('mac_roman')
for path in sys.argv[3:]:
    info = file_type + creator + bytes(24)
    subprocess.run(['xattr', '-wx', 'com.apple.FinderInfo', info.hex(), path], check=True)
