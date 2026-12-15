# Colours of live and port pictures in spots:  python3 tools/ref/px-diff.py LIVE PORT x,y ... (CSS px, 844 wide)
import sys
from PIL import Image
a, b = [Image.open(p).convert("RGB") for p in sys.argv[1:3]]
a, b = [i.resize((844, round(i.height * 844 / i.width)), Image.BOX) for i in (a, b)]
for s in sys.argv[3:]:
    x, y = map(int, s.split(",")); print(s, a.getpixel((x, y)), b.getpixel((x, y)))
