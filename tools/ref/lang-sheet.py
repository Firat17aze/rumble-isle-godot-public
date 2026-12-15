# Live beside the port:  python3 tools/ref/lang-sheet.py OUT.png LIVE.png=PORT.png ...  (live left; 844 wide each)
import sys
from PIL import Image
rows = []
for pair in sys.argv[2:]:
    ims = []
    for p in pair.split("="):
        im = Image.open(p).convert("RGB"); ims.append(im.resize((844, round(im.height * 844 / im.width)), Image.LANCZOS))
    rows.append(ims)
S = Image.new("RGB", (1688, sum(max(i.height for i in r) + 6 for r in rows)))
y = 0
for r in rows:
    for k, im in enumerate(r): S.paste(im, (k * 844, y))
    y += max(i.height for i in r) + 6
S.save(sys.argv[1])
