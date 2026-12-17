# Grenade sounds made from scratch (noise + tones), mono 44.1 kHz ogg, like synth_fx_sounds.py.
# Usage: python3 tools/synth_grenade_sounds.py assets/audio/fx
import subprocess, sys, numpy as np
SR = 44100
rng = np.random.default_rng(11)
out = sys.argv[1]

def band_noise(n, lo, hi):
    x = rng.standard_normal(n)
    f = np.fft.rfft(x)
    fr = np.fft.rfftfreq(n, 1 / SR)
    m = ((fr >= lo) & (fr <= hi)).astype(float)
    m = np.convolve(m, np.hanning(41) / np.hanning(41).sum(), mode="same")
    y = np.fft.irfft(f * m, n)
    return y / (np.abs(y).max() + 1e-9)

def env(n, attack, decay):
    t = np.arange(n) / SR
    return np.clip(t / max(attack, 1e-4), 0, 1) * np.exp(-t / decay)

def tone(n, f, decay):
    t = np.arange(n) / SR
    return np.sin(2 * np.pi * f * t) * np.exp(-t / decay)

def lowpass(y, cutoff):
    f = np.fft.rfft(y)
    fr = np.fft.rfftfreq(len(y), 1 / SR)
    f *= 1.0 / (1.0 + (fr / cutoff) ** 2)
    return np.fft.irfft(f, len(y))

def save(name, y, peak_db=-1.0):
    y = y / (np.abs(y).max() + 1e-9) * 10 ** (peak_db / 20)
    pcm = (np.clip(y, -1, 1) * 32767).astype(np.int16).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(SR), "-ac", "1", "-i", "-",
        "-c:a", "libvorbis", "-q:a", "5", f"{out}/{name}.ogg"], input=pcm, check=True)
    print(name, "%.2fs" % (len(y) / SR))

def n_(s): return int(s * SR)

# Frag: a sharp crack, a deep boom with a pitch drop, then a rumbling tail.
n = n_(2.6)
t = np.arange(n) / SR
crack = band_noise(n, 1500, 9000) * env(n, 0.0005, 0.02)
body = lowpass(band_noise(n, 30, 900), 300) * env(n, 0.003, 0.35)
thump = np.sin(2 * np.pi * (55 * t - 15 * t * t)) * np.exp(-t / 0.25)
tail = lowpass(band_noise(n, 20, 400), 150) * env(n, 0.05, 0.9) * 0.6
save("frag_explode", crack * 0.7 + body * 1.0 + thump * 0.9 + tail, -0.5)

# Flashbang: a very sharp, bright bang with a short ringing body.
n = n_(1.4)
bang = band_noise(n, 800, 12000) * env(n, 0.0003, 0.03)
mid = band_noise(n, 150, 3000) * env(n, 0.001, 0.12)
ring = tone(n, 3150, 0.25) * 0.15 + tone(n, 4400, 0.2) * 0.1
save("flash_bang", bang * 1.0 + mid * 0.6 + ring, -0.5)

# Ear ringing after a flash: a steady high whine that fades in and out.
n = n_(4.0)
t = np.arange(n) / SR
whine = np.sin(2 * np.pi * 3600 * t) * 0.7 + np.sin(2 * np.pi * 3610 * t) * 0.3
shape = np.clip(t / 0.15, 0, 1) * np.clip((4.0 - t) / 2.5, 0, 1)
save("ear_ring", whine * shape + band_noise(n, 2500, 6000) * shape * 0.04, -6)

# Grenade bouncing: a dull metal clink.
n = n_(0.25)
save("nade_bounce", tone(n, 1450, 0.03) * 0.8 + tone(n, 2600, 0.02) * 0.4 + band_noise(n, 400, 4000) * env(n, 0.0005, 0.015) * 0.7, -4)

# Pulling the pin / spoon flying off: two small metallic ticks.
n = n_(0.3)
y = (tone(n, 3200, 0.015) + band_noise(n, 3000, 9000) * env(n, 0.0003, 0.006)) * 0.8
k = n_(0.12)
y[k:] += (tone(n - k, 2400, 0.02) + band_noise(n - k, 2000, 8000) * env(n - k, 0.0003, 0.008)) * 0.6
save("nade_pin", y, -6)

# Smoke / gas canister going off: a pop then a rushing hiss.
n = n_(2.5)
t = np.arange(n) / SR
pop = band_noise(n, 200, 3000) * env(n, 0.0005, 0.03)
hiss = band_noise(n, 2000, 10000) * np.clip(t / 0.1, 0, 1) * np.exp(-t / 1.2)
save("nade_hiss", pop * 0.8 + hiss * 0.6, -3)
