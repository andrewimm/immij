# exporttest.py: with Sprout open in Immij on Mac OS 9 (frame 1), exports it five ways through
# File > Export, each to the Desktop: PNG, a GIF at 200%, TIFF, a PNG sequence, and a spritesheet
# in a grid named Sheet. export.sh then checks the files against the core on the host.
import os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vm

results = []
def check(name, ok, detail=''):
    results.append(ok)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ': ' + detail), flush=True)

def shot(name):
    subprocess.run([os.path.join(HERE, 'shot.sh'), name])

# The dialog's content, on a 640 x 480 screen, and its items there.
OX, OY = 130, 84  # measured: Format's pop-up is at (206, 96)
def at(left, top, right, bottom):
    return (OX + (left + right) // 2, OY + (top + bottom) // 2)
FORMAT, SCALE, LAYOUT = at(76, 12, 290, 32), at(76, 90, 160, 110), at(76, 124, 200, 144)

def pop(where, now, choice):
    """Chooses item `choice` of a pop-up showing item `now`: its menu opens with that item under
    the pointer, 16 pixels an item."""
    x, y = where
    vm.menu([(x, y), (x, y + 16 * (choice - now))])
    time.sleep(1)

def typed(text):
    for c in text:
        vm.key('dot' if c == '.' else 'shift-' + c.lower() if c.isupper() else c)

def save(name=None):
    """Return takes Export; then the Save dialog, on the Desktop."""
    before = vm.fingerprint()
    vm.key('ret')
    vm.settle(before)
    if name:
        typed(name)
    vm.key('meta_l-d')
    time.sleep(1.5)
    before = vm.fingerprint()
    vm.key('ret')
    vm.settle(before)
    time.sleep(1)

def export():
    before = vm.fingerprint()
    vm.key('meta_l-e')
    vm.settle(before)

export()
shot('export-png')
save()
export()
pop(FORMAT, 1, 4)                        # Animated GIF
pop(SCALE, 1, 2)                         # 200%
shot('export-gif')
save()
export()
pop(FORMAT, 4, 3)                        # TIFF
pop(SCALE, 2, 1)                         # 100%
save()
export()
pop(FORMAT, 3, 6)                        # PNG Sequence
shot('export-sequence')
save()
export()
pop(FORMAT, 6, 7)                        # Spritesheet + JSON: Spacing is chosen
typed('1')
pop(LAYOUT, 1, 3)                        # Grid, which shows Columns, chosen
typed('2')
time.sleep(1)
shot('export-sheet')
save('Sheet.png')
shot('export-done')
print('exported')
