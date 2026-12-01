# palettetest.py: with Sprout open in Immij on Mac OS 9 (frame 1), replaces the palette with a
# built-in one, loads :Palettes:Sunset.gpl from the Immij disk, exports it to the Desktop, and loads
# the export back, checking the swatches each time; then undoes it all.
import os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vm

W = vm.window_for(32, 32, 24)
results = []
def check(name, ok, detail=''):
    results.append(ok)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ': ' + detail), flush=True)

def shot(name):
    subprocess.run([os.path.join(HERE, 'shot.sh'), name])

def away():
    vm.goto(W.l + 60, W.t + 260)

# The Palette menu: items 16 pixels apart, separators 6.
PALETTE = 333
def item(n, separators):
    return 27 + 16 * (n - 1 - separators) + 6 * separators

def choose(y, then=()):
    vm.menu([(PALETTE, 9), (PALETTE, 20), (PALETTE + 20, y)] + list(then))
    time.sleep(1.5)

def swatches():
    img = vm.screen()
    return [vm.pixel(img, *W.swatch(i)) for i in range(10)]

def near(a, b):
    return all(abs(x - y) <= 8 for x, y in zip(a, b))

EMPTY = (221, 221, 221)
GAME_BOY = [(224, 240, 192), (136, 176, 104), (56, 104, 80), (16, 32, 40)]
SUNSET = [(26, 28, 44), (93, 39, 93), (177, 62, 83), (239, 125, 87), (255, 205, 117), (167, 240, 112), (56, 183, 100), (37, 113, 121)]

def matches(got, want):
    # Index 0's swatch is a checkerboard while it's see-through.
    return all(near(g, w) for g, w in zip(got[1:], want[1:])) and all(near(g, EMPTY) for g in got[len(want):])

def open_file(path):
    """Load Palette's Open dialog, from the Desktop through `path`, by first letters."""
    vm.key('meta_l-d'); time.sleep(1.2)
    for word in path:
        vm.type_text(word); time.sleep(0.8)
        vm.key('ret'); time.sleep(1.5)

away()
original = swatches()
check('Sprout starts with Immij 24', near(original[1], (20, 18, 29)) and not near(original[9], EMPTY), str(original[:3]))

# Replace With > Game Boy, matching colors: Return takes the default button.
y = item(5, 1)
choose(y, [(PALETTE + 110, y), (PALETTE + 187, y), (PALETTE + 187, y + 16)])
shot('replace-ask')
vm.key('ret'); time.sleep(2)
away()
check('Replace With > Game Boy gives four colors', matches(swatches(), GAME_BOY), str(swatches()[:5]))
img = vm.screen()
art = vm.pixel(img, W.frame[0] + 140, W.t + 150)
check('and the art takes them', any(near(art, c) for c in GAME_BOY), str(art))

# Load Palette..., keeping index numbers.
choose(item(6, 1))
open_file(['imm', 'pal', 'sun'])
shot('load-ask')
vm.click(210, 201)  # Keep Index Numbers
time.sleep(2)
away()
check('Load Palette reads Sunset.gpl', matches(swatches(), SUNSET), str(swatches()))

# Export as GPL... to the Desktop, then load the export over Game Boy.
choose(item(11, 3))  # Export as GPL...
vm.key('meta_l-d'); time.sleep(1.2)
shot('export')
vm.key('ret'); time.sleep(2)
choose(y, [(PALETTE + 110, y), (PALETTE + 187, y), (PALETTE + 187, y + 16)])
vm.key('ret'); time.sleep(2)
away()
check('back to Game Boy', matches(swatches(), GAME_BOY))
choose(item(6, 1))
open_file(['sun'])
vm.key('ret'); time.sleep(2)
away()
check('the exported .gpl loads back the same', matches(swatches(), SUNSET), str(swatches()))

for _ in range(4):
    vm.key('meta_l-z'); time.sleep(1.2)
away()
check('undo brings Immij 24 back', swatches() == original)
print('%d of %d passed' % (sum(results), len(results)))
