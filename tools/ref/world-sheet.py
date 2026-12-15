# Live (left) beside the port (right), the middle of each scene: python3 tools/ref/world-sheet.py OUT [name,...]
import sys, glob, os
from PIL import Image, ImageDraw
out = sys.argv[1]
names = sys.argv[2].split(",") if len(sys.argv) > 2 else [os.path.basename(f)[:-4] for f in sorted(glob.glob("build/dev/world/*.png"))]
W, H = int(os.environ.get("W", 760)), int(os.environ.get("H", 430))
sheet = Image.new("RGB", (W * 2 + 10, (H + 6) * len(names)))
draw = ImageDraw.Draw(sheet)
for i, n in enumerate(names):
    for k, d in enumerate(["build/ref-world", "build/dev/world"]):
        f = f"{d}/{n}.png"
        if not os.path.exists(f): continue
        im = Image.open(f).convert("RGB")
        x, y = im.width // 2, im.height // 2
        sheet.paste(im.crop((x - W // 2, y - H // 2, x + W // 2, y + H // 2)), (k * (W + 10), i * (H + 6)))
    draw.text((8, i * (H + 6) + 6), n, fill="white")
sheet.save(out)
