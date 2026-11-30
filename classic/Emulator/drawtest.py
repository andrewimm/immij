# drawtest.py: with Sprout open in Immij (frame 1, not playing), draws with every tool through
# the real mouse and checks the canvas on screen after each step.
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vm

ORIGIN = (12, 48)              # the window's content, as the app places its first window
SIDEBAR_SWATCH = (8, 116, 12)  # palette left, top, size within the sidebar
results = []

def check(name, ok, detail=''):
    results.append(ok)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ': ' + detail), flush=True)

def canvas():
    """The canvas's left and top on screen, found by where the grey desk ends."""
    img = vm.screen()
    y = 200
    x = ORIGIN[0] + 113
    while vm.pixel(img, x, y) == (184, 184, 184): x += 1
    top = 60
    while vm.pixel(img, x + 2, top) == (184, 184, 184) or top < ORIGIN[1]: top += 1
    return x, top

def away():
    vm.goto(ORIGIN[0] + 60, ORIGIN[1] + 80)  # over the sidebar, clear of the canvas

def sprite(px, py, img=None):
    img = img or vm.screen()
    return vm.pixel(img, LEFT + px * 8 + 4, TOP + py * 8 + 4)

def at(px, py):
    return (LEFT + px * 8 + 4, TOP + py * 8 + 4)

def clear(c):
    return c in ((255, 255, 255), (204, 204, 204))  # the checkerboard

def keys(*k):
    for key in k:
        vm.monitor('sendkey ' + key)
        time.sleep(0.25)
    time.sleep(0.4)

def well():
    return vm.pixel(vm.screen(), ORIGIN[0] + 8 + 6, ORIGIN[1] + 42 + 6)

def swatch(i):
    left, top, size = SIDEBAR_SWATCH
    return (ORIGIN[0] + left + (i % 8) * size + size // 2, ORIGIN[1] + top + (i // 8) * size + size // 2)

away()
LEFT, TOP = canvas()
print('canvas at', LEFT, TOP, flush=True)
first = sprite(1, 1)
check('the top-left is see-through to begin with', clear(first), str(first))

# 1. The pencil, dragged as a staircase: pixel-perfect leaves a clean diagonal.
vm.drag([at(k, k) for k in range(1, 8)])
away()
img = vm.screen()
color1 = sprite(1, 1, img)
check('pencil drew the diagonal', all(sprite(k, k, img) == color1 and not clear(color1) for k in range(1, 8)), str([sprite(k, k, img) for k in range(1, 8)]))
check('pixel-perfect removed the corners', all(clear(sprite(k + 1, k, img)) and clear(sprite(k, k + 1, img)) for k in range(1, 7)))
vm.shot = None
keys('meta_l-z')
img = vm.screen()
check('undo removed it', all(clear(sprite(k, k, img)) for k in range(1, 8)))
keys('meta_l-shift-z')
img = vm.screen()
check('redo put it back', all(sprite(k, k, img) == color1 for k in range(1, 8)))

# 2. A palette color and a bigger brush.
sw = swatch(9)
vm.click(*sw)
away()
c9 = vm.pixel(vm.screen(), *sw)
check('the swatch became the drawing color', well() == c9, '%s vs %s' % (well(), c9))
plus = (ORIGIN[0] + 112 - 8 - 16 + 8, ORIGIN[1] + 90 + 8)
vm.click(*plus)
vm.click(*at(12, 3))
away()
img = vm.screen()
check('a 2-pixel brush stamps 2 x 2', all(sprite(x, y, img) == c9 for x in (12, 13) for y in (3, 4)) and clear(sprite(14, 3, img)) and clear(sprite(12, 5, img)))

# 3. Fill the background, then undo it.
keys('g')
vm.click(*at(30, 1))
away()
img = vm.screen()
check('fill reached the far corner', sprite(31, 0, img) == c9, str(sprite(31, 0, img)))
keys('meta_l-z')
check('undoing the fill', clear(sprite(31, 0)))

# 4. The eyedropper takes what's under it; the eraser clears.
keys('i')
for p in [(20, 20), (16, 27), (12, 20)]:
    target = sprite(*p)
    vm.click(*at(*p))
    away()
    check('the eyedropper picked %s at %s' % (target, p), well() == target and not clear(target), '%s vs %s' % (well(), target))
before = well()
vm.click(*at(30, 1))
away()
check('picking see-through leaves the drawing color', clear(sprite(30, 1)) and well() == before)
keys('e')
minus = (ORIGIN[0] + 112 - 8 - 32 - 2 + 8, ORIGIN[1] + 90 + 8)
vm.click(*minus)
vm.drag([at(16, 14), at(16, 18)])
target = sprite(17, 16)
away()
img = vm.screen()
check('the eraser cleared a column', all(clear(sprite(16, y, img)) for y in range(14, 19)), str([sprite(16, y, img) for y in range(14, 19)]))
check('...and nothing beside it', sprite(17, 16, img) == target)

# 5. Closing asks about the changes; Command-D doesn't save.
keys('meta_l-w')
vm.screen()
import subprocess
subprocess.run([os.path.join(os.path.dirname(os.path.abspath(__file__)), 'shot.sh'), 'savechanges'])
keys('meta_l-d')
img = vm.screen()
check('the window closed without saving', vm.pixel(img, LEFT + 20, TOP + 20) not in ((255, 255, 255), (204, 204, 204)))

print('%d of %d passed' % (sum(results), len(results)))
