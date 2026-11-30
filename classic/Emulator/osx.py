# osx.py: drives Immij Carbon on Mac OS X Tiger in QEMU, through the USB tablet. Positions are
# for run-osx.sh's 1024 x 768 screen and the account install-osx.sh's Setup Assistant made.
import os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vm

def shot(name):
    subprocess.run([os.path.join(HERE, 'shot.sh'), name])

def boot(disk=None):
    """A clean Tiger with the Immij disk as a CD, at the desktop."""
    subprocess.run(['pkill', '-f', 'qemu-system-ppc.*Immij on Tiger'])
    time.sleep(2)
    log = open(os.path.join(vm.HERE, 'tiger-run.log'), 'w')
    subprocess.Popen([os.path.join(HERE, 'run-osx.sh')] + ([disk] if disk else []), stdout=log, stderr=log)
    for _ in range(120):
        if os.path.exists(os.path.join(vm.HERE, 'monitor.sock')):
            break
        time.sleep(0.5)
    # The desktop is up when the Immij CD's grey icon sits on the blue desktop, the Finder's
    # menu bar is drawn, and the screen has held still for a while.
    def grey(c):
        return max(c) - min(c) < 30 and min(c) > 120
    end = time.time() + 600
    while time.time() < end:
        time.sleep(5)
        try:
            img = vm.screen()
        except Exception:
            continue
        if grey(vm.pixel(img, 945, 135)) and min(vm.pixel(img, 600, 5)) > 200:
            before = vm.fingerprint()
            time.sleep(10)
            if vm.fingerprint() == before:
                return True
    return False

def launch():
    """Opens the CD and Immij Carbon."""
    vm.tap(945, 145, twice=True)
    time.sleep(5)
    vm.tap(715, 160, twice=True)
    time.sleep(15)

def open_sample(row):
    """File > Open, the Immij disk, Samples, and the sample on `row` (0 is Bouncer, 5 is Sprout)."""
    vm.key('meta_l-o')
    time.sleep(5)
    vm.tap(291, 293)       # the Immij disk in the sidebar
    time.sleep(3)
    vm.tap(444, 294)       # Samples
    time.sleep(3)
    vm.tap(609, 237 + 19 * row)
    time.sleep(2)
    vm.tap(733, 529)       # Open
    time.sleep(6)
    vm.tablet(1010, 600)   # out of the way
    time.sleep(1)

if __name__ == '__main__':
    print('booted' if boot() else 'timed out')
