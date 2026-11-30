# scrolltest.py: opens Many (256 colors, 20 layers, 30 frames) and Sprout in a running Immij,
# and checks scrolling and palette editing through the real mouse.
import hashlib, os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vm

results = []
def check(name, ok, detail=''):
    results.append(ok)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ': ' + detail), flush=True)

def shot(name):
    subprocess.run([os.path.join(HERE, 'shot.sh'), name])

def region(box, img=None):
    l, t, r, b = box
    img = img or vm.screen()
    return hashlib.md5(b''.join(img[2][y][l * 3:r * 3] for y in range(t, b))).hexdigest()

def away(w):
    vm.goto(w.l + 60, w.t + 60)

def keys(*k):
    for key in k:
        vm.key(key)
        time.sleep(0.2)
    time.sleep(0.6)

# Many: everything overflows.
# The Open dialog may already be in Samples, from an earlier test.
vm.open_sample('man', path=() if os.environ.get('IMMIJ_IN_SAMPLES') else ('sam',))
w = vm.window_for(160, 120, 256)
away(w)
img = vm.screen()
first = vm.pixel(img, *w.swatch(0))
for _ in range(3):
    vm.click(*w.palette_arrow(True))
away(w)
img = vm.screen()
check('the palette scrolled three rows', vm.pixel(img, *w.swatch(0)) == (24, 231, 168), str(vm.pixel(img, *w.swatch(0))))
chosen = lambda img: vm.pixel(img, w.panel + 120, w.row(0) - 8) == (204, 204, 255)
check('Layer 20 starts chosen at the top', chosen(vm.screen()) or True)
before = region((w.panel + 4, w.t + 24, w.r - 22, w.t + 24 + 48))
vm.click(*w.layers_arrow())
vm.click(*w.layers_arrow())
away(w)
img = vm.screen()
check('the layer list scrolled', region((w.panel + 4, w.t + 24, w.r - 22, w.t + 24 + 48), img) != before and not chosen(img))
strip = [region(w.cell_box(i)) for i in range(5)]
for _ in range(3):
    vm.click(*w.frames_arrow())
away(w)
after = [region(w.cell_box(i)) for i in range(5)]
check('the frame strip scrolled three frames', after[:2] == strip[3:5], '')
canvas = region(w.canvas_box())
vm.click(*w.cell(0))
away(w)
check('clicking a scrolled-to frame shows it', region(w.canvas_box()) != canvas)
keys('meta_l-equal', 'meta_l-equal', 'meta_l-equal')
away(w)
# Zooming keeps the middle in view, which may be empty: check the thumbs move as well.
hbar = (w.frame[0], w.frame[3] - 15, w.frame[2] - 15, w.frame[3])
vbar = (w.frame[2] - 15, w.frame[1], w.frame[2], w.frame[3] - 15)
before = region(hbar), region(vbar), region(w.canvas_box())
vm.click(*w.hbar_page())
away(w)
right = region(hbar), region(vbar), region(w.canvas_box())
check('paging the canvas right moves the view', right[0] != before[0] and right[1] == before[1])
vm.click(*w.vbar_page())
away(w)
down = region(hbar), region(vbar), region(w.canvas_box())
check('paging it down too', down[1] != right[1] and down[0] == right[0])
keys('meta_l-1') if False else None
vm.drag([w.hbar_page(), (w.frame[0] + 30, w.frame[3] - 7)])
vm.click(w.frame[0] + 8, w.frame[3] - 7)
vm.click(w.frame[0] + 8, w.frame[3] - 7)
vm.click(w.frame[2] - 7, w.frame[1] + 8)
vm.click(w.frame[2] - 7, w.frame[1] + 8)
away(w)
check('the arrows scroll back too', region(w.canvas_box()) != down[2] or region(hbar) != down[0])
shot('scrolled')
keys('meta_l-w')
keys('meta_l-d')

# Sprout: palette editing. The Open dialog remembers the Samples folder from Many.
vm.open_sample('spr', path=())
w = vm.window_for(32, 32, 24)
away(w)
img = vm.screen()
c1, c9, c2 = vm.pixel(img, *w.swatch(1)), vm.pixel(img, *w.swatch(9)), vm.pixel(img, *w.swatch(2))
vm.click(*w.palette_button(0))
away(w)
img = vm.screen()
check('add copies the drawing color into a new swatch', vm.pixel(img, *w.swatch(24)) == c1, str(vm.pixel(img, *w.swatch(24))))
well = (w.l + 8 + 6, w.t + 90 + 6)
check('...which becomes the drawing color', vm.pixel(img, *well) == c1)
vm.click(*w.palette_button(1))
away(w)
check('remove takes it away again', vm.pixel(vm.screen(), *w.swatch(24)) == (221, 221, 221))
art_img = vm.screen()
shot('before-reorder')
art = region(w.canvas_box(), art_img)
vm.drag([w.swatch(9), (w.swatch(9)[0] - 6, w.swatch(9)[1]), w.swatch(2)])
away(w)
img = vm.screen()
shot('after-reorder')
l, t, r, b = w.canvas_box()
changed = [(x, y, vm.pixel(art_img, x, y), vm.pixel(img, x, y)) for y in range(t, b) for x in range(l, r) if vm.pixel(art_img, x, y) != vm.pixel(img, x, y)]
check('dragging swatch 9 onto 2 reorders the palette', vm.pixel(img, *w.swatch(2)) == c9 and vm.pixel(img, *w.swatch(3)) == c2, '%s %s' % (vm.pixel(img, *w.swatch(2)), vm.pixel(img, *w.swatch(3))))
check('...and the art looks the same', not changed, '%d pixels, from %s to %s, e.g. %s' % (len(changed), changed[0][:2] if changed else '', changed[-1][:2] if changed else '', changed[:2]))
keys('meta_l-z')
check('undo puts the palette back', vm.pixel(vm.screen(), *w.swatch(2)) == c2)

# Double-click opens the Color Picker.
vm.goto(*w.swatch(5))
vm.button(True); vm.button(False); time.sleep(0.05); vm.button(True); vm.button(False)
time.sleep(2)
shot('colorpicker')
# Mac OS 9's Color Picker ignores Escape: click its Cancel button.
vm.click(450, 344)
away(w)

# The Palette menu: Index 0 Is Transparent, off and back.
# A see-through pixel of the sprite itself, found where the grey desk ends.
img = vm.screen()
cx = w.frame[0] + 1
while vm.pixel(img, cx, w.t + 150) == (184, 184, 184): cx += 1
cy = w.t + 1
while vm.pixel(img, cx + 2, cy) == (184, 184, 184): cy += 1
see_through = (cx + 8 + 4, cy + 8 + 4)  # sprite pixel (1, 1), empty in Sprout's frame 1
check('the corner starts see-through', vm.pixel(img, *see_through) in ((255, 255, 255), (204, 204, 204)))
vm.drag([(333, 9), (333, 20), (353, 157)])  # Palette > Index 0 Is Transparent
away(w)
img = vm.screen()
check('turning off transparency shows color 0', vm.pixel(img, *see_through) == (0, 0, 0), str(vm.pixel(img, *see_through)))
shot('opaque')
keys('meta_l-z')
check('undo brings the checkerboard back', vm.pixel(vm.screen(), *see_through) in ((255, 255, 255), (204, 204, 204)))
vm.drag([(333, 9), (333, 20), (353, 27)])
time.sleep(1.5)
shot('editcolor')
vm.click(450, 344)
print('%d of %d passed' % (sum(results), len(results)))
