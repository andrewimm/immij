# roundtrip.py: in a running Immij on Mac OS 9, makes a new 16 x 16 Game Boy sprite, draws a
# diagonal, widens the canvas to 24 x 16 around the middle, and saves it on the Desktop as
# "Roundtrip". roundtrip.sh then reads the file out of the emulator's disk.
import os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vm

def shot(name):
    subprocess.run([os.path.join(HERE, 'shot.sh'), name])

vm.key('meta_l-n'); time.sleep(2)
vm.type_text('16'); vm.key('tab'); vm.type_text('16')
vm.click(252, 198)          # Game Boy
vm.click(413, 232)          # Create
time.sleep(2)
img = vm.screen()
x = 12 + 129
while vm.pixel(img, x, 200) == (184, 184, 184): x += 1
y = 49
while vm.pixel(img, x + 2, y) == (184, 184, 184): y += 1
at = lambda a, b: (x + a * 16 + 8, y + b * 16 + 8)
vm.key('l'); time.sleep(0.4)
vm.drag([at(1, 1), at(8, 8), at(14, 14)])
vm.drag([(178, 9), (178, 20), (198, 27)])   # Sprite > Canvas Size...
time.sleep(1.5)
vm.type_text('24'); vm.key('tab'); vm.type_text('16')
vm.click(412, 142)          # the middle anchor
shot('roundtrip-size')
vm.key('ret'); time.sleep(2)
vm.key('meta_l-shift-s'); time.sleep(2)
vm.key('meta_l-d'); time.sleep(1)
vm.key('meta_l-a')
vm.monitor('sendkey shift-r'); vm.type_text('oundtrip')
shot('roundtrip-save')
vm.key('ret'); time.sleep(3)
shot('roundtrip-saved')
