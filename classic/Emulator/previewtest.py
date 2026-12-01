# previewtest.py: with Sprout open in Immij on Mac OS 9 (frame 1, at 800%), opens the floating
# Preview window from the View menu and checks it: it shows the sprite, follows drawing on the
# canvas behind it, plays while the canvas stays put, changes scale, and closes from its box.
# Also Actual Size and Zoom to Fit. Leaves the Preview closed, as later tests expect.
import hashlib, os, subprocess, sys, time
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

def region(box, img=None):
    l, t, r, b = box
    img = img or vm.screen()
    return hashlib.md5(b''.join(img[2][y][l * 3:r * 3] for y in range(t, b))).hexdigest()

def item_y(item, separators):
    return 27 + 16 * (item - 1 - separators) + 6 * separators

def view(item, separators, sub=None):
    y = item_y(item, separators)
    path = [(130, 9), (130, 20), (150, y)]
    if sub:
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

# The Preview's content at 200%, top right, and the 64-pixel picture in its middle.
CONTENT, PICTURE = (468, 44, 580, 108), (492, 44, 556, 108)
CLOSE = (472, 36)
PLAY = (183, 349)
CAPTION = (W.l + 4, W.caption + 2, W.l + 80, W.caption + 14)

away()
LEFT, TOP = canvas_origin()
CANVAS = (LEFT, TOP, LEFT + 256, TOP + 256)
before = region(CONTENT)
view(15, 3)                              # Show Preview
shot('preview-open')
img = vm.screen()
inside = vm.pixel(img, 524, 100)         # the grass along the sprout's bottom
check('View > Show Preview floats it over the window', region(CONTENT, img) != before and inside[1] > inside[0] + 40, str(inside))

# Drawing on the canvas, behind it, shows in it; undo takes it back.
picture = region(PICTURE)
vm.key('b')
vm.drag([(LEFT + 1 * 8 + 4, TOP + 1 * 8 + 4), (LEFT + 6 * 8 + 4, TOP + 1 * 8 + 4)])
away()
time.sleep(1)
check('drawing on the canvas shows in the Preview', region(PICTURE) != picture)
vm.key('meta_l-z'); time.sleep(1.5)
check('undo shows there too', region(PICTURE) == picture)

# Playing animates the Preview; the canvas stays on its frame, to draw on.
canvas = region(CANVAS)
vm.click(*PLAY)
seen, still = set(), True
for _ in range(8):
    img = vm.screen()
    seen.add(region(PICTURE, img))
    still = still and region(CANVAS, img) == canvas
    time.sleep(0.15)
vm.click(*PLAY)
time.sleep(1)
away()
check('Play animates the Preview', len(seen) > 1, '%d pictures' % len(seen))
check('and leaves the canvas where it was', still)
check('stopping shows the canvas\'s frame again', region(PICTURE) == picture)

# Drawing while it plays: the Preview plays on, and the canvas takes the line.
vm.click(*PLAY)
time.sleep(0.5)
vm.drag([(LEFT + 1 * 8 + 4, TOP + 3 * 8 + 4), (LEFT + 6 * 8 + 4, TOP + 3 * 8 + 4)])
away()
seen = set()
for _ in range(8):
    seen.add(region(PICTURE))
    time.sleep(0.15)
check('drawing doesn\'t stop it playing', len(seen) > 1, '%d pictures' % len(seen))
vm.click(*PLAY)
time.sleep(1)
vm.key('meta_l-z'); time.sleep(1.5)
away()
check('and stopped, then undone, it\'s as it was', region(PICTURE) == picture)

# 400% makes it bigger; back to 200%.
view(16, 3, sub=4)                       # Preview Scale > 400%
shot('preview-400')
img = vm.screen()
grass = vm.pixel(img, 532, 166)          # the bottom of a 128-pixel picture
check('Preview Scale > 400% enlarges it', grass[1] > grass[0] + 40, str(grass))
view(16, 3, sub=2)                       # 200%
check('and 200% shrinks it back', region(PICTURE) == picture)

# Actual Size and Zoom to Fit.
caption = region(CAPTION)
vm.key('meta_l-1'); time.sleep(1.5)
check('View > Actual Size shows it at 100%', region(CAPTION) != caption)
vm.key('meta_l-0'); time.sleep(1.5)
check('View > Zoom to Fit takes it back to 800%', region(CAPTION) == caption)

# The close box closes it.
vm.click(*CLOSE)
time.sleep(1.5)
away()
check('its close box closes it', region(CONTENT) == before)
print('%d of %d passed' % (sum(results), len(results)))
