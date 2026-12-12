# Small game sounds made from scratch (noise + tones), written as mono 44.1 kHz ogg.
import subprocess, sys, numpy as np
SR = 44100
rng = np.random.default_rng(7)
out = sys.argv[1]

def band_noise(n, lo, hi, tilt=0.0):
    x = rng.standard_normal(n)
    f = np.fft.rfft(x)
    fr = np.fft.rfftfreq(n, 1 / SR)
    m = ((fr >= lo) & (fr <= hi)).astype(float)
    # soft edges
    m = np.convolve(m, np.hanning(41) / np.hanning(41).sum(), mode="same")
    if tilt:
        m *= (np.maximum(fr, 1) / 1000.0) ** tilt
    y = np.fft.irfft(f * m, n)
    return y / (np.abs(y).max() + 1e-9)

def env(n, attack, decay):
    t = np.arange(n) / SR
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    return a * np.exp(-t / decay)

def tone(n, f, decay, phase=0.0):
    t = np.arange(n) / SR
    return np.sin(2 * np.pi * f * t + phase) * np.exp(-t / decay)

def save(name, y, peak_db=-1.0):
    y = y / (np.abs(y).max() + 1e-9) * 10 ** (peak_db / 20)
    pcm = (np.clip(y, -1, 1) * 32767).astype(np.int16).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(SR), "-ac", "1", "-i", "-",
        "-c:a", "libvorbis", "-q:a", "5", f"{out}/{name}.ogg"], input=pcm, check=True)
    print(name, "%.2fs" % (len(y) / SR))

def n_(s): return int(s * SR)

# Hit marker: a short, dry tick.
n = n_(0.07)
save("hit_marker", band_noise(n, 2500, 9000) * env(n, 0.0005, 0.008) * 0.6 + tone(n, 2300, 0.012) * 0.7, -4)

# Headshot: a bright metallic ding.
n = n_(0.45)
ding = tone(n, 1850, 0.12) + 0.6 * tone(n, 3120, 0.08) + 0.35 * tone(n, 4710, 0.05)
save("hit_head", ding + band_noise(n, 3000, 9000) * env(n, 0.0005, 0.006) * 0.5, -3)

# Kill confirm: a low knock under a tick.
n = n_(0.3)
save("kill", tone(n, 140, 0.07) * 1.0 + tone(n, 2000, 0.02) * 0.5 + band_noise(n, 1500, 8000) * env(n, 0.0005, 0.01) * 0.4, -2)

# Bullet into concrete/asphalt: crack + gritty spray.
n = n_(0.25)
y = band_noise(n, 1200, 7000) * env(n, 0.0003, 0.02) + 0.5 * band_noise(n, 300, 2500) * env(n, 0.002, 0.06) + 0.4 * tone(n, 180, 0.03)
save("impact_concrete", y, -2)

# Bullet into a car: metallic ping.
n = n_(0.4)
y = 0.8 * tone(n, 2650, 0.07) + 0.5 * tone(n, 4150, 0.05) + 0.4 * tone(n, 1330, 0.1) + band_noise(n, 2000, 9000) * env(n, 0.0003, 0.01)
save("impact_metal", y, -2)

# Bullet into a person: dull thud.
n = n_(0.18)
y = tone(n, 95, 0.05) + 0.6 * band_noise(n, 150, 1400) * env(n, 0.001, 0.03)
save("impact_body", y, -2)

# Tyre squeal: a seamless 2 s loop of tonal rubber scream.
L = n_(2.0); xf = n_(0.2)
n = L + xf
t = np.arange(n) / SR
fm = 1150 + 90 * np.sin(2 * np.pi * 3.1 * t) + 40 * np.sin(2 * np.pi * 7.3 * t + 1.0)
ph = 2 * np.pi * np.cumsum(fm) / SR
core = np.sin(ph) + 0.45 * np.sin(2 * ph + 0.3) + 0.2 * np.sin(3 * ph + 1.1)
y = 0.55 * core * (0.75 + 0.25 * np.sin(2 * np.pi * 11 * t)) + 0.5 * band_noise(n, 700, 3500)
loop = y[:L].copy()
w = np.linspace(0, 1, xf)
loop[:xf] = y[L:L + xf] * (1 - w) + y[:xf] * w     # crossfade the end into the start
save("tyre_squeal_loop", loop, -3)
