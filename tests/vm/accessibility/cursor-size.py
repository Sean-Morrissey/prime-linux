"""How big the pointer is on screen: a frame with the pointer at X,Y and one with it
moved far away; the box around what differs within 96 px of X,Y is the pointer.
    python3 cursor-size.py with.png without.png X Y  ->  prints "W H" in pixels"""
import sys
from PIL import Image, ImageChops
a, b = (Image.open(p).convert("RGB") for p in sys.argv[1:3])
x, y = int(sys.argv[3]), int(sys.argv[4])
area = (max(0, x - 8), max(0, y - 8), x + 96, y + 96)
box = ImageChops.difference(a.crop(area), b.crop(area)).convert("L").point(lambda v: 255 if v > 24 else 0).getbbox()
print(f"{box[2] - box[0]} {box[3] - box[1]}" if box else "0 0")
