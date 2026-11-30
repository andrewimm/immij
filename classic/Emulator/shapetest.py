# shapetest.py: with Sprout open in Immij on Mac OS 9 (frame 1, whose top ten rows are
# see-through), draws lines, rectangles and ellipses, then selects, moves, nudges and clears,
# through the real mouse, checking the canvas after each step.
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

away()
LEFT, TOP = canvas_origin()
at = lambda x, y: (LEFT + x * 8 + 4, TOP + y * 8 + 4)
def px(x, y, img):
    return vm.pixel(img, *at(x, y))
def clear(c):
    return c in ((255, 255, 255), (204, 204, 204))
def drag(points, shift=False):
    if shift:
        vm.goto(*at(*points[0]))
        vm.hold('shift', True)
    vm.drag([at(*p) for p in points])
    if shift:
        vm.hold('shift', False)
    away()
    return vm.screen()

# Lines.
keys('l')
img = drag([(1, 1), (5, 1), (10, 1)])
ink = px(1, 1, img)
check('a line', not clear(ink) and all(px(x, 1, img) == ink for x in range(1, 11)) and clear(px(11, 1, img)))
img = drag([(1, 3), (6, 3), (10, 4)], shift=True)
check('Shift snaps it flat', all(px(x, 3, img) == ink for x in range(1, 11)) and clear(px(10, 4, img)), str([px(x, 3, img) for x in (1, 10)] + [px(10, 4, img)]))

# Rectangles, outlined then filled.
keys('u')
img = drag([(12, 1), (15, 4), (18, 6)])
check('a rectangle outline', all(not clear(px(x, y, img)) for x, y in [(12, 1), (18, 1), (12, 6), (18, 6), (15, 1)]) and clear(px(15, 3, img)))
option = (W.l + 8 + 5, W.t + 160 + 5)
vm.click(*option)
img = drag([(20, 1), (23, 3), (25, 5)])
check('a filled rectangle', not clear(px(22, 3, img)) and not clear(px(25, 5, img)), str(px(22, 3, img)))

# A filled ellipse: full in the middle, empty in the corners.
keys('o')
img = drag([(1, 6), (5, 8), (9, 10)])
check('a filled ellipse', not clear(px(5, 8, img)) and clear(px(1, 6, img)) and clear(px(9, 10, img)), str([px(5, 8, img), px(1, 6, img)]))
shot('shapes')
for _ in range(5):
    keys('meta_l-z')
img = vm.screen()
check('undo takes all five away', all(clear(px(x, y, img)) for x, y in [(1, 1), (1, 3), (12, 1), (22, 3), (5, 8)]))

# Select, then the pencil stays inside it.
keys('m')
drag([(2, 2), (4, 4), (6, 6)])
keys('b')
img = drag([(0, 4), (5, 4), (9, 4)])
check('the pencil stays in the selection', all(px(x, 4, img) == ink for x in range(2, 7)) and clear(px(1, 4, img)) and clear(px(7, 4, img)),
      str([px(x, 4, img) for x in range(0, 9)]))
shot('selected')

# Move it, nudge it, clear it.
keys('v')
img = drag([(4, 4), (6, 4), (9, 4)])
check('moving takes the selection along', all(px(x, 4, img) == ink for x in range(7, 12)) and clear(px(2, 4, img)) and clear(px(6, 4, img)),
      str([px(x, 4, img) for x in range(0, 13)]))
keys('right')
img = vm.screen()
check('an arrow nudges it a pixel', px(12, 4, img) == ink and clear(px(7, 4, img)))
keys('backspace')
img = vm.screen()
check('Delete clears it', all(clear(px(x, 4, img)) for x in range(0, 16)))
keys('esc')
shot('deselected')
print('%d of %d passed' % (sum(results), len(results)))
