# viewtest.py: with Sprout open in Immij on Mac OS 9 (frame 1, at 800%), turns grids and onion
# skins on and off through the View menu and checks the canvas: grid lines fall on pixel edges,
# guides every 8 or 16 pixels, and onion skins tint neighboring frames red before, blue after.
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
    vm.goto(W.l + 60, W.t + 60)

def item_y(item, separators):
    return 27 + 16 * (item - 1 - separators) + 6 * separators

def choose(item, separators=0, sub=None):
    y = item_y(item, separators)
    path = [(130, 9), (130, 20), (150, y)]
    if sub:  # a submenu opens to the right, its first item level with this one
        path += [(240, y), (260, y + 16 * (sub - 1))]
    vm.menu(path)
    time.sleep(1.5)
    away()

def canvas_origin():
    img = vm.screen()
    x = W.l + 129
    while vm.pixel(img, x, W.t + 150) == (184, 184, 184): x += 1
    y = W.t + 1
    while vm.pixel(img, x + 2, y) == (184, 184, 184): y += 1
    return x, y

away()
LEFT, TOP = canvas_origin()
center = lambda x, y, img: vm.pixel(img, LEFT + x * 8 + 4, TOP + y * 8 + 4)
edge = lambda x, y, img: vm.pixel(img, LEFT + x * 8, TOP + y * 8 + 4)  # a pixel's left edge
gray = lambda c: c in ((255, 255, 255), (204, 204, 204))
blue = lambda c: c[2] > c[0] + 60
tinted = lambda c: c in ((219, 219, 219), (183, 183, 183))  # the pixel grid over the checkerboard

# Row 2 is see-through in frame 1, so the checkerboard shows what's drawn over it.
# 68k Macs start without the pixel grid, to keep the canvas fast; the others match the modern app.
SLOW = os.environ.get('IMMIJ_68K') == '1'
img = vm.screen()
if SLOW:
    check('68k starts without the pixel grid', gray(edge(3, 2, img)), str(edge(3, 2, img)))
    choose(8, 1)                         # Pixel Grid
    img = vm.screen()
check('the pixel grid shows' + ('' if SLOW else ' by default'), tinted(edge(3, 2, img)) and gray(center(3, 2, img)),
      str([edge(3, 2, img), center(3, 2, img)]))
choose(8, 1)                             # Pixel Grid
img = vm.screen()
check('View > Pixel Grid hides it', gray(edge(3, 2, img)), str(edge(3, 2, img)))

choose(7, 1)                             # Guide Grid
img = vm.screen()
check('View > Guide Grid draws a line every 8 pixels', blue(edge(8, 2, img)) and blue(edge(16, 2, img)) and gray(edge(4, 2, img)),
      str([edge(x, 2, img) for x in (4, 8, 16)]))
choose(9, 1, sub=2)                      # Guide Size > 16
img = vm.screen()
check('Guide Size > 16 spaces them out', gray(edge(8, 2, img)) and blue(edge(16, 2, img)), str([edge(x, 2, img) for x in (8, 16)]))
vm.key("meta_l-apostrophe"); time.sleep(1.5)
img = vm.screen()
check('Show Grids hides them all', gray(edge(16, 2, img)))
vm.key("meta_l-apostrophe"); time.sleep(1.5)
img = vm.screen()
check('and shows them again', blue(edge(16, 2, img)))
choose(7, 1)                             # Guide Grid, off again
shot('guides')

# Onion skins, from frame 2: pixels clear in it but drawn in frame 1 go red, in frame 3 blue.
vm.key('dot'); time.sleep(2)
def ghosts():
    img = vm.screen()
    cs = [center(x, y, img) for y in range(32) for x in range(32)]
    return sum(c[0] > c[2] + 15 for c in cs if not gray(c)), sum(c[2] > c[0] + 15 for c in cs if not gray(c))
red0, blue0 = ghosts()
choose(11, 2)                             # Onion Skin
red1, blue1 = ghosts()
shot('onionskin')
check('View > Onion Skin ghosts the frames before and after', red1 > red0 + 5 and blue1 > blue0 + 5, str((red0, blue0, red1, blue1)))
vm.goto(130, 9); vm.button(True); time.sleep(0.5); vm.goto(150, 60); time.sleep(1.5)
img = vm.screen()
vm.goto(400, 300); vm.button(False); time.sleep(1)
away()
mark = lambda y: any(vm.pixel(img, x, y + dy)[0] < 80 for x in range(113, 124) for dy in range(-4, 5))
check('the menu checks Onion Skin', mark(item_y(11, 2)) and not mark(item_y(8, 1)))
choose(12, 2, sub=1)                     # Onion Before > None
red2, blue2 = ghosts()
# Where a red ghost lay over a blue one, the blue now shows on its own.
check('Onion Before > None leaves only the blue', red2 == red0 and blue2 >= blue1, str((red0, blue0, red1, blue1, red2, blue2)))
choose(11, 2)                             # Onion Skin, off
red3, blue3 = ghosts()
check('and turning it off clears them', (red3, blue3) == (red0, blue0), str((red3, blue3)))
vm.key('comma'); time.sleep(1)
if not SLOW:
    choose(8, 1)                         # Pixel Grid back on, as later tests expect
print('%d of %d passed' % (sum(results), len(results)))
