# cliptest.py: with Sprout open in Immij on Mac OS 9 (frame 1, whose top ten rows are
# see-through), copies, pastes, cuts and flips through the real menus and keys, checking the
# canvas after each step.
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

def canvas_origin():
    img = vm.screen()
    x = W.l + 129
    while vm.pixel(img, x, W.t + 150) == (184, 184, 184): x += 1
    y = W.t + 1
    while vm.pixel(img, x + 2, y) == (184, 184, 184): y += 1
    return x, y

def away():
    vm.goto(W.l + 60, W.t + 60)

def keys(*k):
    for key in k:
        vm.key(key)
        time.sleep(0.3)
    time.sleep(0.6)

TITLES = {'Edit': 90, 'Sprite': 178}
def choose(menu, item, separators=0):
    x = TITLES[menu]
    y = 27 + 16 * (item - 1 - separators) + 6 * separators
    vm.drag([(x, 9), (x, 20), (x + 20, y)])
    time.sleep(1)
    away()

away()
LEFT, TOP = canvas_origin()
at = lambda x, y: (LEFT + x * 8 + 4, TOP + y * 8 + 4)
def px(x, y, img):
    return vm.pixel(img, *at(x, y))
def clear(c):
    return c in ((255, 255, 255), (204, 204, 204))
def drag(points):
    vm.drag([at(*p) for p in points])
    away()
    return vm.screen()
def row(y, img, xs=range(0, 12)):
    return [not clear(px(x, y, img)) for x in xs]
INK4 = [False, True, True, True, True] + [False] * 7  # x 1 to 4 inked, of 0 to 11

# Four pixels to work with.
keys('b')
img = drag([(1, 1), (2, 1), (4, 1)])
ink = px(1, 1, img)
check('drew four pixels', row(1, img) == INK4, str(row(1, img)))

# Copy them, paste them back in place, and they're ready to move.
keys('m')
drag([(1, 1), (2, 1), (4, 1)])
keys('meta_l-c')
img = vm.screen()
check('copying changes nothing', row(1, img) == INK4)
keys('meta_l-v')
img = drag([(2, 1), (2, 2), (2, 3)])
check('pasted in place, then moved with the Move tool', row(3, img) == INK4 and row(1, img) == INK4,
      str(row(1, img)) + ' ' + str(row(3, img)))
check('in the same color', px(1, 3, img) == ink, str(px(1, 3, img)))
shot('pasted')

# Cut takes the selection away; Paste brings it back where it was.
keys('meta_l-x')
img = vm.screen()
check('Cut clears it', not any(row(3, img)) and row(1, img) == INK4, str(row(3, img)))
keys('meta_l-v')
img = vm.screen()
check('Paste puts it back', row(3, img) == INK4, str(row(3, img)))
keys('meta_l-d')

# Flips: across a selection of x 0 to 9, then over rows 0 to 3.
keys('m')
drag([(0, 0), (5, 2), (9, 3)])
choose('Sprite', 3, separators=1)        # Flip Horizontal
img = vm.screen()
FLIPPED = [False] * 5 + [True] * 4 + [False] * 3  # x 5 to 8
check('Sprite > Flip Horizontal', row(1, img) == FLIPPED and row(3, img) == FLIPPED, str(row(1, img)) + ' ' + str(row(3, img)))
choose('Sprite', 4, separators=1)        # Flip Vertical
img = vm.screen()
check('Sprite > Flip Vertical', row(0, img) == FLIPPED and row(2, img) == FLIPPED and not any(row(1, img)) and not any(row(3, img)),
      str([row(y, img) for y in range(4)]))
shot('flipped')
keys('meta_l-z', 'meta_l-z')
img = vm.screen()
check('undo unflips both', row(1, img) == INK4 and row(3, img) == INK4)

# Clear through the menu, and without a selection Edit > Clear takes the whole layer.
keys('meta_l-d')
choose('Edit', 7, separators=1)          # Clear
img = vm.screen()
check('Edit > Clear without a selection clears the layer', not any(row(1, img)) and not any(row(3, img)))
keys('meta_l-z')
img = vm.screen()
check('and undo brings it back', row(1, img) == INK4)
print('%d of %d passed' % (sum(results), len(results)))
