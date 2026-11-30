# paneltest.py: with Sprout open in Immij (frame 1, not playing), uses the layers panel and the
# timeline through the real mouse and checks the window after each step.
import hashlib, os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vm

WIN = vm.window_for(32, 32, 24)  # Sprout's window
O = (WIN.l, WIN.t)
W, H = WIN.r - WIN.l, WIN.b - WIN.t
PANEL = WIN.panel            # the layers panel's left edge
ROW0 = O[1] + 24             # the first layer row's top
results = []

def check(name, ok, detail=''):
    results.append(ok)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ': ' + detail), flush=True)

def shot(name):
    subprocess.run([os.path.join(HERE, 'shot.sh'), name])

def keys(*k):
    for key in k:
        vm.monitor('sendkey ' + key)
        time.sleep(0.25)
    time.sleep(0.5)

def typed(text):
    for c in text:
        vm.monitor('sendkey ' + ('shift-' + c.lower() if c.isupper() else 'spc' if c == ' ' else c))
        time.sleep(0.12)

def away():
    vm.goto(O[0] + 60, O[1] + 80)

def region(left, top, right, bottom, img=None):
    img = img or vm.screen()
    return hashlib.md5(b''.join(img[2][y][left * 3:right * 3] for y in range(top, bottom))).hexdigest()

def canvas(img=None):
    return region(*WIN.canvas_box(), img=img)

def row(i):                  # the middle of layer row i, counting from the top
    return WIN.row(i)

def chosen_row(img=None):
    img = img or vm.screen()
    rows = [i for i in range(6) if vm.pixel(img, PANEL + 100, row(i) - 8) == (204, 204, 255)]
    return rows[0] if len(rows) == 1 else rows

def rows_shown(img=None):
    """Rows with an eye drawn in them."""
    img = img or vm.screen()
    return sum(any(vm.pixel(img, PANEL + 8 + x, row(i) - 6 + y)[0] < 160 for x in range(12) for y in range(12)) for i in range(8))

def canvas_origin():
    """The sprite's top-left on screen, where the grey desk ends."""
    img = vm.screen()
    x = O[0] + 129
    while vm.pixel(img, x, O[1] + 150) == (184, 184, 184): x += 1
    y = O[1] + 1
    while vm.pixel(img, x + 2, y) == (184, 184, 184): y += 1
    return x, y
LEFT, TOP = None, None

def sprite_px(x, y, img=None):
    img = img or vm.screen()
    return vm.pixel(img, LEFT + x * 8 + 4, TOP + y * 8 + 4)

def clear(c):
    return c in ((255, 255, 255), (204, 204, 204))

TL = (WIN.timeline[0], WIN.timeline[1])  # the timeline's left and top
def tbutton(i):              # previous, play, next, then add, duplicate, delete
    x = TL[0] + 6 + i * 26 if i < 3 else PANEL - 1 - 6 - (6 - i) * 26
    return (x + 11, TL[1] + 13)
def cell(i):
    return (TL[0] + 6 + i * 44 + 17, TL[1] + 28 + 17)
def cells(img=None):
    """Each thumbnail's inside, clear of the outline that marks the chosen frame."""
    img = img or vm.screen()
    return [region(*WIN.cell_box(i), img=img) for i in range(6)]
def lbutton(i):              # add, duplicate, merge, delete
    return (PANEL + 6 + i * 26 + 11, WIN.caption - 24 + 2 + 9)

away()
LEFT, TOP = canvas_origin()
start = vm.screen()
check('Sprout is chosen, on top', chosen_row(start) == 0, str(chosen_row(start)))
ground = sprite_px(2, 30, start)

# Layers: the eye hides and shows; undo brings it back.
vm.click(PANEL + 10, row(1))
away()
check('the eye hid the ground', clear(sprite_px(2, 30)), str(sprite_px(2, 30)))
keys('meta_l-z')
check('undo showed it again', sprite_px(2, 30) == ground)

vm.click(PANEL + 100, row(1))
away()
check('clicking a row chooses it', chosen_row() == 1, str(chosen_row()))
vm.click(*lbutton(0))
away()
check('add puts a new layer above the chosen one', rows_shown() == 3 and chosen_row() == 1, '%s rows, chosen %s' % (rows_shown(), chosen_row()))

# Double-click renames.
vm.goto(PANEL + 100, row(1))
vm.button(True); vm.button(False); time.sleep(0.05); vm.button(True); vm.button(False)
time.sleep(1.2)
typed('Shine')
shot('rename')
keys('ret')
away()
shot('renamed')

# Drag the new layer to the top.
vm.drag([(PANEL + 100, row(1)), (PANEL + 100, row(1) - 8), (PANEL + 100, row(0) - 6)])
away()
check('dragging moved it to the top', chosen_row() == 0, str(chosen_row()))
vm.drag([(LEFT + 5 * 8 + 4, TOP + 5 * 8 + 4), (LEFT + 9 * 8 + 4, TOP + 5 * 8 + 4)])
away()
check('drawing goes to the new layer', not clear(sprite_px(7, 5)))
vm.click(*lbutton(3))
away()
check('delete removed it, and its drawing', rows_shown() == 2 and clear(sprite_px(7, 5)), '%s rows' % rows_shown())
keys('meta_l-z')
check('undo restored it', rows_shown() == 3 and not clear(sprite_px(7, 5)))
shot('layers')

# Timeline.
before = canvas()
vm.click(*tbutton(2))
away()
check('next frame shows another frame', canvas() != before)
vm.click(*tbutton(0))
away()
check('previous goes back', canvas() == before)
strip = cells()
vm.click(*tbutton(3))
away()
after = cells()
check('add frame puts a blank frame second', after[0] == strip[0] and after[1] != strip[1] and after[2:5] == strip[1:4], '%s -> %s' % (strip, after))
check('the new frame is blank and chosen', clear(sprite_px(16, 20)))
vm.click(*tbutton(5))
away()
check('delete frame takes it out again', cells()[:4] == strip[:4])
vm.click(*tbutton(4))
away()
after = cells()
# Deleting a middle frame kept the second frame chosen, so that's the one copied.
check('duplicate frame copies the chosen frame after it', after[:3] == strip[:2] + strip[1:2] and after[3:5] == strip[2:4], '%s -> %s' % (strip, after))
keys('meta_l-z')

# The duration box asks for a new duration.
vm.click(TL[0] + 155, TL[1] + 13)
time.sleep(1.2)
typed('250')
shot('duration')
keys('ret')
away()
shot('duration-set')

# Drag the first frame to the end.
strip = cells()
vm.drag([cell(0), (cell(0)[0] + 10, cell(0)[1]), (cell(3)[0] + 20, cell(3)[1])])
away()
moved = cells()
check('dragging a frame reorders the strip', moved[:4] == strip[1:4] + strip[:1], '%s -> %s' % (strip, moved))

# Play and stop.
vm.click(*tbutton(1))
seen = set()
for _ in range(5):
    seen.add(canvas())
    time.sleep(0.2)
vm.click(*tbutton(1))
away()
still = canvas(); time.sleep(0.6)
check('play animates', len(seen) >= 2, '%d different frames seen' % len(seen))
check('stop stops', canvas() == still)
shot('panels-done')
print('%d of %d passed' % (sum(results), len(results)))
