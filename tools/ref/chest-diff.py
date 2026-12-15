# Compares two folders of the same captures: python3 tools/ref/chest-diff.py live godot [sheet.png]
import sys, os
from PIL import Image, ImageChops, ImageStat
a, b = sys.argv[1:3]
names = [n for n in sorted(os.listdir(a), key=lambda n: (n.split("-")[0], float(n.split("-")[1][:-4].replace("_", ".")))) if os.path.exists(f"{b}/{n}")]
rows = []
for n in names:
    x, y = (Image.open(f"{d}/{n}").convert("RGB") for d in (a, b))
    if x.size != y.size:
        print(n, "SIZE", x.size, y.size); continue
    d = ImageChops.difference(x, y)
    g = d.convert("L")
    over = sum(g.histogram()[25:]) / (g.width * g.height) * 100
    print(f"{n:20} mean {sum(ImageStat.Stat(d).mean)/3:6.2f}  over 24/255: {over:5.2f} %")
    rows.append((x, y))
if len(sys.argv) > 3 and rows:
    w, h = rows[0][0].width // 2, rows[0][0].height // 2
    sheet = Image.new("RGB", (w * 2, h * len(rows)))
    for i, (x, y) in enumerate(rows):
        sheet.paste(x.resize((w, h)), (0, i * h)); sheet.paste(y.resize((w, h)), (w, i * h))
    sheet.save(sys.argv[3])
