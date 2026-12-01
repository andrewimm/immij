# menuapp.py [--until <hash> <seconds> | --until-not <hash> <seconds>]: a hash of the application
# menu at the right end of Mac OS 9's menu bar, which names the frontmost app; or waits until it
# is, or isn't, the given one. Exits 1 if it times out.
import hashlib, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vm

def now():
    img = vm.screen()
    return hashlib.md5(b''.join(img[2][y][560 * 3:640 * 3] for y in range(2, 18))).hexdigest()

if len(sys.argv) == 1:
    print(now())
    sys.exit(0)
mode, target, seconds = sys.argv[1], sys.argv[2], float(sys.argv[3])
end = time.time() + seconds
while time.time() < end:
    if (now() == target) == (mode == '--until'):
        sys.exit(0)
    time.sleep(1)
sys.exit(1)
