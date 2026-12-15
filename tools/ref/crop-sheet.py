# The same piece of several scenes, live above the port: python3 tools/ref/crop-sheet.py OUT x0,y0,x1,y1 SCALE name,name...
import sys
from PIL import Image
out, box, k, names = sys.argv[1], tuple(map(int, sys.argv[2].split(","))), float(sys.argv[3]), sys.argv[4].split(",")
w, h = int((box[2] - box[0]) * k), int((box[3] - box[1]) * k)
sheet = Image.new("RGB", ((w + 4) * len(names), h * 2 + 4))
for i, n in enumerate(names):
    for j, d in enumerate(["build/ref-world", "build/dev/world"]):
        sheet.paste(Image.open(f"{d}/{n}.png").convert("RGB").crop(box).resize((w, h), Image.LANCZOS), (i * (w + 4), j * (h + 4)))
sheet.save(out)
