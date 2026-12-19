"""Where the bar has something drawn, inside a box of a frame: "LEFT RIGHT" in
pixels (the first and last column that isn't the bar's own background), or
"0 0" for nothing. The background is the box's most common colour.
    python3 ink.py frame.png X0 Y0 X1 Y1"""
import sys
from PIL import Image
x0, y0, x1, y1 = map(int, sys.argv[2:6])
box = Image.open(sys.argv[1]).convert("L").crop((x0, y0, x1, y1))
bg = max(box.getcolors(1 << 16), key=lambda c: c[0])[1]
cols = box.point(lambda v: 255 if abs(v - bg) > 40 else 0).getbbox()
print(f"{x0 + cols[0]} {x0 + cols[2]}" if cols else "0 0")
