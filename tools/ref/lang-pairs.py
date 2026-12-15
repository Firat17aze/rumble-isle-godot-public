# Live beside the port by picture number:  python3 tools/ref/lang-pairs.py LANG OUT.png LIVE/NAME=PORT:N ...
# LIVE/NAME: build/ref-LANG/LIVE/NAME.png; PORT:N: the Nth picture (from 1) of build/dev/shots/LANG-PORT.
import subprocess, sys, glob
L, out = sys.argv[1], sys.argv[2]
args = []
for pair in sys.argv[3:]:
    live, port = pair.split("=")
    name, n = port.split(":")
    args.append(f"build/ref-{L}/{live}.png={sorted(glob.glob(f'build/dev/shots/{L}-{name}/*.png'))[int(n) - 1]}")
subprocess.run([sys.executable, "tools/ref/lang-sheet.py", out, *args], check=True)
