# librarytest.py: with Sprout open in Immij on Mac OS 9 (frame 1), saves a palette to the library,
# replaces with it, makes a new sprite from it, and removes it, checking the swatches each time.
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

PALETTE = 333
def item(n, separators):
    return 27 + 16 * (n - 1 - separators) + 6 * separators

def choose(y, then=()):
    vm.menu([(PALETTE, 9), (PALETTE, 20), (PALETTE + 20, y)] + list(then))
    time.sleep(1.5)

def submenu(parent_y, n, separators=0):
    """A submenu's item n, its first item level with its parent."""
    y = parent_y + 16 * (n - 1 - separators) + 6 * separators
    return [(PALETTE + 110, parent_y), (PALETTE + 187, parent_y), (PALETTE + 187, y)]

def swatches(w=W):
    img = vm.screen()
    return [vm.pixel(img, *w.swatch(i)) for i in range(10)]

def near(a, b):
    return all(abs(x - y) <= 8 for x, y in zip(a, b))

EMPTY = (221, 221, 221)
GAME_BOY = [(224, 240, 192), (136, 176, 104), (56, 104, 80), (16, 32, 40)]

def matches(got, want):
    # Index 0's swatch is a checkerboard while it's see-through.
    return all(near(g, w) for g, w in zip(got[1:], want[1:])) and all(near(g, EMPTY) for g in got[len(want):])

REPLACE, SAVE, REMOVE = item(5, 1), item(8, 2), item(9, 2)

away()
original = swatches()

# Game Boy, kept by number, saved to the library as "Pocket".
choose(REPLACE, submenu(REPLACE, 2))
vm.key('ret'); time.sleep(2)
choose(SAVE)
vm.key('meta_l-a'); time.sleep(0.5)
vm.monitor('sendkey shift-p'); vm.type_text('ocket'); time.sleep(0.5)
shot('library-save')
vm.key('ret'); time.sleep(2)
away()
shot('library-saved')
check('saving keeps the palette', matches(swatches(), GAME_BOY), str(swatches()[:5]))

# Back to Immij 24 by undoing the rename and the replace, then Pocket from Replace With.
vm.key('meta_l-z'); time.sleep(1.2); vm.key('meta_l-z'); time.sleep(1.5)
away()
check('undo brings Immij 24 back', swatches() == original)
choose(REPLACE, submenu(REPLACE, 5, 1))
shot('library-replace')
vm.key('ret'); time.sleep(2)
away()
check('Replace With offers the saved palette', matches(swatches(), GAME_BOY), str(swatches()[:5]))

# File > New with Pocket from the pop-up.
vm.key('meta_l-n'); time.sleep(2)
popup = (306, 181)
vm.drag([popup, (popup[0], popup[1] + 4), (popup[0], popup[1] + 16 * 3 + 6)])
time.sleep(1)
shot('library-new')
vm.key('ret'); time.sleep(3)
away()
shot('library-new-window')
# New windows are staggered 20 pixels from the one before.
new = vm.Window(W.r - W.l, W.b - W.t, left=W.l + 20, top=W.t + 20)
check('a new sprite can start with it', matches(swatches(new), GAME_BOY), str(swatches(new)[:5]))
vm.key('meta_l-w'); time.sleep(1.5)

# Remove From Library: Replace With no longer offers it.
vm.key('meta_l-z'); time.sleep(1.5)
away()
check('undo again', swatches() == original)
choose(REMOVE, submenu(REMOVE, 1))
choose(REPLACE, submenu(REPLACE, 5, 1))
time.sleep(1)
shot('library-removed')
vm.key('esc'); time.sleep(1)
away()
check('Remove From Library takes it away', swatches() == original, str(swatches()[:5]))
print('%d of %d passed' % (sum(results), len(results)))
