"""The average colour of a box of a frame, as "R G B" (0-255), and its brightness.
    python3 colour.py frame.png X0 Y0 X1 Y1"""
import sys
from PIL import Image, ImageStat
x0, y0, x1, y1 = map(int, sys.argv[2:6])
box = Image.open(sys.argv[1]).convert("RGB").crop((x0, y0, x1, y1))
r, g, b = (round(v) for v in ImageStat.Stat(box).mean)
print(r, g, b, round(0.2126 * r + 0.7152 * g + 0.0722 * b))
