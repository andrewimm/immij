# menutest.py: with Sprout open in Immij on Mac OS 9 (frame 1), uses one command from each menu
# through the menu bar and checks what it did. The panels' own buttons are tested elsewhere;
# this is for the menus, which share commands with them but have their own dispatch.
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

# Menu titles on Mac OS 9's 640 x 480 menu bar, and items: 16 pixels each, separators 6.
TITLES = {'File': 53, 'Edit': 90, 'View': 130, 'Sprite': 178, 'Layer': 227, 'Frame': 278, 'Palette': 333}
def choose(menu, item, separators=0):
    x = TITLES[menu]
    y = 27 + 16 * (item - 1 - separators) + 6 * separators  # separators count as items but are short
    vm.drag([(x, 9), (x, 20), (x + 20, y)])
    time.sleep(1)
    away()

def region(box, img=None):
    l, t, r, b = box
    img = img or vm.screen()
    return hashlib.md5(b''.join(img[2][y][l * 3:r * 3] for y in range(t, b))).hexdigest()

def rows(img=None):
    img = img or vm.screen()
    return sum(any(vm.pixel(img, W.panel + 8 + x, W.row(i) - 6 + y)[0] < 160 for x in range(12) for y in range(12)) for i in range(8))

away()
check('two layers to start', rows() == 2, str(rows()))
choose('Layer', 1)                       # Add Layer
check('Layer > Add Layer', rows() == 3, str(rows()))
choose('Layer', 4)                       # Delete Layer
check('Layer > Delete Layer', rows() == 2, str(rows()))
# Sprout has four frames: a fifth cell appears, then goes. The panel test checks where.
fifth = lambda: region(W.cell_box(4))
empty = fifth()
choose('Frame', 1)                       # Add Frame
check('Frame > Add Frame', fifth() != empty)
choose('Frame', 3)                       # Delete Frame
check('Frame > Delete Frame', fifth() == empty)
swatch = W.swatch(24)
choose('Palette', 2)                     # Add Color
check('Palette > Add Color', vm.pixel(vm.screen(), *swatch) != (221, 221, 221))
vm.key('meta_l-z'); time.sleep(1)
# The sprite's top-left on screen, where the grey desk ends.
img = vm.screen()
cx = W.frame[0] + 1
while vm.pixel(img, cx, W.t + 150) == (184, 184, 184): cx += 1
cy = W.t + 1
while vm.pixel(img, cx + 2, cy) == (184, 184, 184): cy += 1
top_edge = lambda img: [vm.pixel(img, cx + k, cy) for k in range(0, 64)]
check('no ants before', (0, 0, 0) not in top_edge(img))
choose('Edit', 9, separators=2)          # Select All
img = vm.screen()
check('Edit > Select All shows the ants', (0, 0, 0) in top_edge(img) and (255, 255, 255) in top_edge(img))
choose('Edit', 10, separators=2)         # Deselect
caption = (W.l + 4, W.caption + 2, W.l + 80, W.caption + 14)
before = region(caption)
choose('Sprite', 1)                      # Canvas Size...
time.sleep(1)
shot('canvassize')
vm.type_text('48'); vm.key('tab'); vm.type_text('40')
vm.key('ret'); time.sleep(2)
away()
shot('resized')
check('Sprite > Canvas Size changes the size in the caption', region(caption) != before)
vm.key('meta_l-z'); time.sleep(2)
check('undo brings the old size back', region(caption) == before)
print('%d of %d passed' % (sum(results), len(results)))
