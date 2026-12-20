"""The height in pixels of the bright text inside a box of a frame (the bar's clock).
    python3 text-height.py frame.png X0 Y0 X1 Y1"""
import sys
from PIL import Image
x0, y0, x1, y1 = map(int, sys.argv[2:6])
box = Image.open(sys.argv[1]).convert("L").crop((x0, y0, x1, y1)).point(lambda v: 255 if v > 170 else 0).getbbox()
print(box[3] - box[1] if box else 0)
