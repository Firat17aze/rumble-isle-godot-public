"""Compares the two probe recordings (tools/sim/audioProbe.ts), sound by sound: loudness (dB) in
each, the envelope's correlation (5 ms RMS) at the best lag within +-30 ms, and the spectrum's
octave bands (the largest band difference, dB, among bands within 30 dB of the loudest).
Usage: python3 tools/audio/compare.py web.f32 native.f32 [--wav dir]"""
import sys, os, wave
import numpy as np

RATE = 44100
PROBE = [0.2, 1.0, 1.8, 3.2, 3.6, 4.4, 4.8, 5.2, 5.6, 6.0, 7.2, 8.6, 9.4, 10.4, 12.0, 13.2, 14.0]
NAMES = ["shot ranger", "shot sidearm far", "explosion", "empty fire", "reload", "ui click", "ui open", "ui toggle",
         "xp tick", "level up", "title win", "medal", "canopy open", "storm scan", "emote thunder", "emote zap", "emote strum"]
END = 15.5
BANDS = [63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

def load(p):
    a = np.fromfile(p, dtype=np.float32).reshape(-1, 2)
    return a

def db(x):
    return 20 * np.log10(max(float(x), 1e-9))

def env(x, win=220):
    n = len(x) // win
    return np.sqrt((x[:n*win].reshape(n, win) ** 2).mean(axis=1))

def best_corr(a, b, max_lag=6):
    best = (-2, 0)
    for lag in range(-max_lag, max_lag + 1):
        if lag >= 0: x, y = a[lag:], b[:len(b)-lag]
        else: x, y = a[:lag], b[-lag:]
        n = min(len(x), len(y))
        if n < 4 or x[:n].std() == 0 or y[:n].std() == 0: continue
        r = float(np.corrcoef(x[:n], y[:n])[0, 1])
        if r > best[0]: best = (r, lag)
    return best

def bands(x):
    spec = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    freqs = np.fft.rfftfreq(len(x), 1 / RATE)
    out = []
    for c in BANDS:
        m = (freqs >= c / np.sqrt(2)) & (freqs < c * np.sqrt(2))
        out.append(10 * np.log10(spec[m].sum() + 1e-20))
    return np.array(out)

web, nat = load(sys.argv[1]), load(sys.argv[2])
# The sounds and their times, as the native probe wrote them (game/tests/audio_probe.gd).
import json
meta = json.load(open(sys.argv[2] + ".json"))
PROBE = [float(t) for t, _ in meta["sounds"]]
NAMES = [n for _, n in meta["sounds"]]
END = float(meta["seconds"])
print(f"{'sound':18} {'web dB':>7} {'native':>7} {'diff':>6} {'env r':>6} {'lag ms':>6}  {'worst band':>17}  {'jump web/nat':>12}")
for i, t in enumerate(PROBE):
    s = int(t * RATE); e = int((PROBE[i+1] if i + 1 < len(PROBE) else END) * RATE)
    a, b = web[s:e].mean(axis=1), nat[s:e].mean(axis=1)
    ra, rb = np.sqrt((a**2).mean()), np.sqrt((b**2).mean())
    r, lag = best_corr(env(a), env(b))
    ba, bb = bands(a), bands(b)
    keep = ba > ba.max() - 30
    d = np.where(keep, bb - ba, 0)
    k = int(np.argmax(np.abs(d)))
    # Clicks: the largest sample-to-sample step (a seam or a cut shows as one far above the other side's).
    ja, jb = float(np.abs(np.diff(a)).max()) if len(a) > 1 else 0, float(np.abs(np.diff(b)).max()) if len(b) > 1 else 0
    print(f"{NAMES[i]:18} {db(ra):7.1f} {db(rb):7.1f} {db(rb)-db(ra):6.1f} {r:6.2f} {lag*5:6d}  {BANDS[k]:>5} Hz {d[k]:+5.1f} dB  {ja:5.3f}/{jb:5.3f}")
if '--wav' in sys.argv:
    d = sys.argv[sys.argv.index('--wav') + 1]
    for name, a in (('web', web), ('native', nat)):
        w = wave.open(os.path.join(d, f'probe-{name}.wav'), 'wb'); w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes((np.clip(a, -1, 1) * 32767).astype('<i2').tobytes()); w.close()
