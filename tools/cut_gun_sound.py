# Cut the first gunshot from a long recording: mono 44.1 kHz, trimmed, faded, normalised -> ogg.
import subprocess, sys, numpy as np
from PIL import Image, ImageDraw
src, dst, dur = sys.argv[1], sys.argv[2], float(sys.argv[3])
gain_db = float(sys.argv[4]) if len(sys.argv) > 4 else -1.0
sr = 44100
raw = subprocess.run(["ffmpeg", "-v", "error", "-i", src, "-ac", "1", "-ar", str(sr), "-f", "f32le", "-"], capture_output=True, stdin=subprocess.DEVNULL).stdout
x = np.frombuffer(raw, dtype=np.float32).copy()
peak = np.abs(x).max()
on = int(np.argmax(np.abs(x) > 0.3 * peak))
a = max(0, on - int(0.004 * sr))
b = min(len(x), a + int(dur * sr))
y = x[a:b]
n = len(y)
t = np.arange(n) / sr
fade = np.ones(n)
f0 = int(n * 0.55)
fade[f0:] = np.linspace(1, 0, n - f0) ** 2
y = y * fade
y = y / np.abs(y).max() * (10 ** (gain_db / 20))
pcm = (np.clip(y, -1, 1) * 32767).astype(np.int16).tobytes()
subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(sr), "-ac", "1", "-i", "-", "-c:a", "libvorbis", "-q:a", "5", dst], input=pcm, check=True)
# waveform preview
W, H = 600, 80
img = Image.new("RGB", (W, H), "white"); d = ImageDraw.Draw(img)
env = np.abs(x[max(0, on - sr):on + 3 * sr])
step = max(1, len(env) // W)
for i in range(W):
    v = env[i * step:(i + 1) * step]
    if len(v): d.line([(i, H), (i, H - v.max() / peak * H)], fill="black")
cut0 = (a - max(0, on - sr)) // step; cut1 = (b - max(0, on - sr)) // step
d.rectangle([cut0, 0, cut1, 4], fill="red")
img.save(dst + ".png")
print(dst, "onset %.2fs" % (on / sr), "len %.2fs" % (n / sr))
