# vm.py: drives the running QEMU through its monitor: screenshots, keys and the mouse, and finds
# the classic Mac arrow pointer on screen. Imported by test scripts; run as a module for tools.
import os, socket, struct, subprocess, sys, time, zlib

# Where run.sh keeps the monitor socket and screenshots.
HERE = os.environ.get('IMMIJ_VM') or os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'build', 'vm')

def monitor(command):
    s = socket.socket(socket.AF_UNIX)
    s.connect(os.path.join(HERE, 'monitor.sock'))
    s.settimeout(2)
    s.sendall((command + '\n').encode())
    time.sleep(0.03)
    try:
        s.recv(65536)
    except socket.timeout:
        pass
    s.close()

def screen():
    """The screen as (width, height, rows of RGB bytes)."""
    path = os.path.join(HERE, 'vmshot.ppm')
    if os.path.exists(path):
        os.remove(path)
    monitor('screendump ' + path)
    for _ in range(100):
        if os.path.exists(path) and os.path.getsize(path) > 0:
            time.sleep(0.15)
            break
        time.sleep(0.05)
    data = open(path, 'rb').read()
    # P6, width height, 255, then RGB.
    parts = data.split(b'\n', 3)
    w, h = map(int, parts[1].split())
    pixels = parts[3]
    return w, h, [pixels[y * w * 3:(y + 1) * w * 3] for y in range(h)]

def pixel(img, x, y):
    w, h, rows = img
    return tuple(rows[y][x * 3:x * 3 + 3])

# The arrow, from Inside Macintosh: black where the data is set, white where only the mask is.
ARROW = [0x0000, 0x4000, 0x6000, 0x7000, 0x7800, 0x7C00, 0x7E00, 0x7F00, 0x7F80, 0x7C00, 0x6C00, 0x4600, 0x0600, 0x0300, 0x0300, 0x0000]
MASK = [0xC000, 0xE000, 0xF000, 0xF800, 0xFC00, 0xFE00, 0xFF00, 0xFF80, 0xFFC0, 0xFFE0, 0xFE00, 0xEF00, 0xCF00, 0x8780, 0x0780, 0x0380]
POINTS = [(x, y, bool(ARROW[y] & (0x8000 >> x))) for y in range(16) for x in range(16) if MASK[y] & (0x8000 >> x)]

def find_arrow(img):
    """The arrow's hot spot (its tip), or None."""
    w, h, rows = img
    black, white = b'\x00\x00\x00', b'\xff\xff\xff'
    for y in range(h - 16):
        row = rows[y]
        for x in range(w - 10):
            if row[x * 3:x * 3 + 3] != white or rows[y + 1][x * 3 + 3:x * 3 + 6] != black:
                continue
            if all(rows[y + py][(x + px) * 3:(x + px) * 3 + 3] == (black if b else white) for px, py, b in POINTS):
                return (x + 1, y + 1)
    return None

def find_cross(img):
    """The crosshair's centre, or None. It inverts what's under it, so each arm pixel is the
    inverse of the background beside it."""
    w, h, rows = img
    def inverse_of_side(x, y, horizontal):
        v = pixel(img, x, y)
        sides = [pixel(img, x, y - 1), pixel(img, x, y + 1)] if horizontal else [pixel(img, x - 1, y), pixel(img, x + 1, y)]
        return any(all(a + b == 255 for a, b in zip(v, s)) for s in sides) and v != sides[0]
    for y in range(9, h - 9):
        for x in range(9, w - 9):
            if not inverse_of_side(x, y - 3, False) or not inverse_of_side(x, y + 3, False):
                continue
            vertical = sum(inverse_of_side(x, y + k, False) for k in range(-5, 6) if k)
            horizontal = sum(inverse_of_side(x + k, y, True) for k in range(-5, 6) if k)
            # The crosshair's arms stop within six pixels (the vertical one reaches six below):
            # a longer plus, like the move tool's icon, isn't it.
            beyond = sum(inverse_of_side(x, y + k, False) for k in (-8, -7, 7, 8)) + sum(inverse_of_side(x + k, y, True) for k in (-8, -7, 7, 8))
            if vertical >= 9 and horizontal >= 9 and beyond == 0:
                return (x, y)
    return None

def find_pointer(img=None):
    img = img or screen()
    return find_arrow(img) or find_cross(img)

def move(dx, dy):
    monitor('mouse_move %d %d' % (dx, dy))

def home():
    for _ in range(3):
        move(-3000, -3000)
    time.sleep(0.2)

def button(down):
    monitor('mouse_button %d' % (1 if down else 0))
    time.sleep(0.05)

# Measured on Mac OS 9.2.2 under QEMU: one mouse_move of d units moves the pointer this many
# pixels, the same on both axes and in both directions. Mac OS accelerates faster moves.
TRAVEL = {4: 1, 5: 2, 8: 4, 10: 5, 12: 6, 14: 8, 16: 9, 20: 12, 24: 14, 28: 19, 32: 25, 40: 39, 48: 55}

def steps(pixels):
    """Moves, in units, that travel `pixels` along one axis."""
    out, left = [], abs(pixels)
    while left > 0:
        d = max((d for d, t in TRAVEL.items() if t <= left), key=lambda d: TRAVEL[d])
        out.append(d if pixels > 0 else -d)
        left -= TRAVEL[d]
    return out

def travel(dx, dy):
    """Moves by (dx, dy) pixels, a measured step at a time, one axis then the other."""
    for d in steps(dx):
        move(d, 0)
        time.sleep(0.04)
    for d in steps(dy):
        move(0, d)
        time.sleep(0.04)

def goto(x, y, tries=5):
    """Moves the pointer's hot spot to (x, y), checking where it went."""
    for _ in range(tries):
        at = find_pointer()
        if at is None:
            # Pinned in a corner, part of it off screen: bring it into view and look again.
            move(40, 40)
            time.sleep(0.2)
            at = find_pointer()
        if at is None:
            return None
        if at == (x, y):
            return at
        travel(x - at[0], y - at[1])
        time.sleep(0.15)
    return find_pointer()

def drag(points):
    """Presses at the first point, moves through the rest, and releases."""
    goto(*points[0])
    button(True)
    at = points[0]
    for p in points[1:]:
        travel(p[0] - at[0], p[1] - at[1])
        at = p
        time.sleep(0.05)
    button(False)
    time.sleep(0.3)

def menu(points):
    """Like drag, for menus: checks where the pointer is at each point and waits there, so a
    submenu has opened before the pointer moves into it. Moves the button is held through can
    land off target, which by dead reckoning would choose a neighboring item."""
    goto(*points[0])
    button(True)
    for p in points[1:]:
        goto(*p)
        time.sleep(0.4)
    button(False)
    time.sleep(0.3)

def click(x, y, modifiers=()):
    goto(x, y)
    for m in modifiers:
        monitor('sendkey %s' % m)  # held keys aren't possible this way; see hold()
    button(True)
    button(False)
    time.sleep(0.3)

def fingerprint():
    img = screen()
    return hash(b''.join(img[2][y] for y in range(30, img[1] - 30, 4)))

def settle(before, timeout=30):
    """Waits for the screen to change from `before`, then to hold still for a second."""
    end = time.time() + timeout
    while time.time() < end and fingerprint() == before:
        time.sleep(0.4)
    last, still = fingerprint(), time.time()
    while time.time() < end and time.time() - still < 1.0:
        time.sleep(0.3)
        now = fingerprint()
        if now != last:
            last, still = now, time.time()
    return last

def key(name):
    monitor('sendkey ' + name)
    time.sleep(0.15)

def type_text(text):
    for c in text:
        key('spc' if c == ' ' else c)

def open_sample(prefix, path=('sam',), dialog_open=False):
    """File > Open, through the folders in `path` (by the first letters of their names), and the
    file starting with `prefix`, waiting for each step on screen. Standard File starts in the
    app's folder; Navigation Services, under Carbon, on the Desktop: pass ('imm', 'sam')."""
    if not dialog_open:
        before = fingerprint()
        key('meta_l-o')
        settle(before)
    for word in tuple(path) + (prefix,):
        type_text(word)
        time.sleep(0.8)
        before = fingerprint()
        key('ret')
        settle(before)

# Where things are in a document window, from the layout constants in DocWindow.cpp.

class Window:
    """Where things are in a document window, from the layout constants in DocWindow.cpp."""
    def __init__(self, width, height, left=12, top=48):
        self.l, self.t, self.r, self.b = left, top, left + width, top + height
        self.panel = self.r - 160
        self.caption = self.b - 16
        self.timeline = (self.l + 129, self.caption - 96, self.panel - 1, self.caption)
        self.frame = (self.l + 129, self.t, self.panel - 1, self.caption - 96 - 1)
    def palette_arrow(self, down):
        top, fit = self.t + 181, (self.caption - 24 - 182 - self.t) // 12
        return (self.l + 116, top + fit * 12 - 6) if down else (self.l + 116, top + 8)
    def swatch(self, i, first_row=0):
        return (self.l + 8 + (i % 8) * 12 + 6, self.t + 182 + (i // 8 - first_row) * 12 + 6)
    def layers_arrow(self):
        fit = (self.caption - 24 - 24 - self.t) // 24
        return (self.r - 12, self.t + 23 + fit * 24 - 6)
    def row(self, i):
        return self.t + 24 + i * 24 + 12
    def frames_arrow(self):
        return (self.timeline[2] - 7, self.timeline[3] - 8)
    def cell(self, i):
        return (self.timeline[0] + 6 + i * 44 + 17, self.timeline[1] + 28 + 17)
    def cell_box(self, i):
        x, y = self.cell(i)
        return (x - 12, y - 12, x + 12, y + 12)
    def canvas_box(self):
        return (self.frame[0] + 2, self.frame[1] + 2, self.frame[2] - 18, self.frame[3] - 18)
    def hbar_page(self):
        return (self.frame[2] - 40, self.frame[3] - 7)
    def vbar_page(self):
        return (self.frame[2] - 7, self.frame[3] - 40)
    def palette_button(self, i):
        return (self.l + 8 + i * 26 + 11, self.caption - 24 + 2 + 9)

def window_for(width, height, colors, screen=(640, 480), left=12, top=48):
    """The size DocWindow::Open gives a sprite's window."""
    max_w, max_h = screen[0] - left - 8, screen[1] - top - 8
    chrome_w, chrome_h = 128 + 160 + 2 + 16 + 16, 16 + 96 + 1 + 16 + 16
    zoom = next((z for z in (32, 24, 16, 12, 8, 6, 4, 3, 2, 1) if width * z + chrome_w <= max_w and height * z + chrome_h <= max_h), 1)
    w, h = width * zoom + chrome_w, height * zoom + chrome_h
    h = max(h, 182 + (colors + 7) // 8 * 12 + 24 + 16 + 4)
    w, h = max(w, 300 + 128 + 160), max(h, 182 + 48 + 24 + 16 + 8)
    return Window(min(w, max_w), min(h, max_h))

# Mac OS X has a USB tablet (run-osx.sh adds one): the pointer goes exactly where it's sent,
# through QMP, so there's no hunting for it on screen.

def qmp(*commands):
    import json
    s = socket.socket(socket.AF_UNIX)
    s.connect(os.path.join(HERE, 'qmp.sock'))
    f = s.makefile('rw')
    f.readline()  # the greeting
    for c in ({'execute': 'qmp_capabilities'},) + commands:
        f.write(json.dumps(c) + '\n')
        f.flush()
        while True:
            reply = json.loads(f.readline())
            if 'return' in reply or 'error' in reply:
                break
    s.close()

def tablet(x, y, buttons=None, size=(1024, 768)):
    """Puts the pointer at (x, y); with `buttons`, presses (True) or releases (False) the left button."""
    events = [{'type': 'abs', 'data': {'axis': 'x', 'value': round(x * 32767 / (size[0] - 1))}},
              {'type': 'abs', 'data': {'axis': 'y', 'value': round(y * 32767 / (size[1] - 1))}}]
    if buttons is not None:
        events.append({'type': 'btn', 'data': {'down': buttons, 'button': 'left'}})
    qmp({'execute': 'input-send-event', 'arguments': {'events': events}})
    time.sleep(0.05)

def hold(key, down):
    """Presses or releases a key and leaves it that way, as Shift during a drag."""
    qmp({'execute': 'input-send-event', 'arguments': {'events': [{'type': 'key', 'data': {'down': down, 'key': {'type': 'qcode', 'data': key}}}]}})
    time.sleep(0.1)

def tap(x, y, twice=False):
    """A click, or a double-click, at (x, y)."""
    tablet(x, y)
    for _ in range(2 if twice else 1):
        tablet(x, y, True)
        tablet(x, y, False)
    time.sleep(0.3)

def slide(points):
    """Presses at the first point, moves through the rest, and releases."""
    tablet(*points[0])
    tablet(*points[0], True)
    for p in points[1:]:
        tablet(*p)
        time.sleep(0.05)
    tablet(*points[-1], False)
    time.sleep(0.3)

if __name__ == '__main__':
    img = screen()
    print(find_arrow(img))
