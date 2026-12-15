#!/usr/bin/env python3
"""Synthesises the per-car engine loops in assets/audio/car/engine_<vehicle>.ogg.

Each loop is a whole number of engine cycles (two turns of the crank), so it repeats
without a click. A loop is built from:
  * one pulse per cylinder firing: a few damped resonances (the exhaust note), with a
    fixed loudness and timing offset per cylinder (that unevenness is the V8 burble),
  * combustion noise shaped by the same firing envelope,
  * extras per engine: diesel injector clatter, intake whine, a deep body rumble.
Filtering is done in the frequency domain over the whole loop (circular), which keeps
the loop seamless. The game pitches the loop up and down with speed and gears.

Run:  python3 tools/engine_synth.py   (needs numpy and ffmpeg)
"""
import os
import subprocess
import sys
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio", "car")

# rpm: what the loop is recorded at. cyl: cylinders (4-stroke). uneven: per-cylinder
# loudness spread (burble). res: exhaust resonances [Hz, decay ms, gain]. noise: combustion
# hiss level and its band [lo, hi]. lp: final low-pass (Hz).
ENGINES = {
    # Rental hatchback: small buzzy inline-3.
    "fukurou_spark": dict(rpm=2600, cyl=3, uneven=0.10, jitter=0.03,
        res=[[190, 9, 1.0], [620, 4, 0.45], [1400, 2, 0.18]], thump=0.35,
        noise=0.22, band=[400, 3500], lp=4200, cycles=24),
    # Small sedan: smoother inline-4, a touch raspier.
    "fukurou_tensa": dict(rpm=2500, cyl=4, uneven=0.08, jitter=0.03,
        res=[[160, 10, 1.0], [480, 5, 0.5], [1150, 2.5, 0.22]], thump=0.45,
        noise=0.2, band=[300, 3000], lp=3800, cycles=24),
    # Van: four-cylinder diesel, low and gruff with injector clatter.
    "longhorn_van": dict(rpm=1700, cyl=4, uneven=0.14, jitter=0.05,
        res=[[95, 14, 1.0], [260, 7, 0.55], [700, 3, 0.25]], thump=0.8,
        noise=0.28, band=[150, 1800], lp=3000, cycles=16,
        clatter=0.55),
    # Pickup: big truck V8, deep and slow.
    "longhorn_titan": dict(rpm=1600, cyl=8, uneven=0.28, jitter=0.04,
        res=[[72, 18, 1.0], [170, 9, 0.6], [420, 4, 0.25]], thump=0.9,
        noise=0.18, band=[120, 1500], lp=2400, cycles=16, rumble=0.5),
    # Police car: V6, purposeful.
    "royal_e": dict(rpm=2300, cyl=6, uneven=0.12, jitter=0.03,
        res=[[120, 12, 1.0], [360, 6, 0.55], [900, 3, 0.25]], thump=0.55,
        noise=0.2, band=[200, 2500], lp=3400, cycles=20),
    # Bigger police car: V8 interceptor.
    "royal_j": dict(rpm=2100, cyl=8, uneven=0.2, jitter=0.03,
        res=[[95, 15, 1.0], [260, 8, 0.6], [640, 3.5, 0.28]], thump=0.7,
        noise=0.2, band=[150, 2200], lp=3000, cycles=20, rumble=0.25),
    # Muscle car: lumpy cam V8, loud and uneven.
    "longhorn_wild": dict(rpm=1800, cyl=8, uneven=0.45, jitter=0.06,
        res=[[82, 20, 1.0], [210, 10, 0.75], [520, 4, 0.35]], thump=1.0,
        noise=0.24, band=[120, 2000], lp=2800, cycles=16, rumble=0.45),
    # Supercar: V12, high and smooth with an intake howl.
    "buletti_soltempra": dict(rpm=3600, cyl=12, uneven=0.05, jitter=0.015,
        res=[[340, 6, 1.0], [880, 3, 0.6], [1900, 1.5, 0.3]], thump=0.25,
        noise=0.16, band=[600, 6000], lp=7000, cycles=36, whine=0.35),
    # Its idle, recorded at idle revs: a smooth low V12 burble with no intake howl (the
    # driving loop pitched down sounded like a whistle). The game crossfades the two.
    "buletti_soltempra_idle": dict(rpm=1050, cyl=12, uneven=0.12, jitter=0.03,
        res=[[140, 12, 1.0], [380, 6, 0.5], [850, 3, 0.2]], thump=0.6,
        noise=0.12, band=[200, 2200], lp=2600, cycles=12, rumble=0.12),
}


def fft_filter(x, gain_fn):
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    spec *= gain_fn(f)
    return np.fft.irfft(spec, len(x))


def damped(n, freq, decay_ms):
    t = np.arange(n) / SR
    return np.exp(-t / (decay_ms / 1000.0)) * np.sin(2 * np.pi * freq * t)


def synth(p, seed):
    rng = np.random.default_rng(seed)
    cycle = 120.0 / p["rpm"]                 # seconds per engine cycle (two turns)
    n = int(round(cycle * p["cycles"] * SR))
    out = np.zeros(n)
    env = np.zeros(n)
    cyl = p["cyl"]
    gap = cycle / cyl
    # Fixed per-cylinder character: loudness and a small timing offset.
    loud = 1.0 + p["uneven"] * rng.uniform(-1, 1, cyl)
    if cyl == 8:
        # Cross-plane V8: two cylinders on one bank fire close together, which gives the
        # familiar off-beat. Pair them louder.
        loud *= np.array([1.15, 0.85, 1.05, 0.8, 1.15, 0.9, 1.0, 0.82]) ** (1 + 2 * p["uneven"])
    offs = rng.uniform(-1, 1, cyl) * p["jitter"] * gap
    # One firing pulse shape (long enough for the slowest decay).
    plen = int(SR * 0.12)
    pulse = np.zeros(plen)
    for f, d, g in p["res"]:
        pulse += g * damped(plen, f * rng.uniform(0.98, 1.02), d)
    t = np.arange(plen) / SR
    pulse += p["thump"] * np.exp(-t / 0.012) * np.sin(2 * np.pi * 45 * t)
    penv = np.exp(-t / 0.006)
    click = None
    if p.get("clatter"):
        click = rng.normal(0, 1, int(SR * 0.004)) * np.exp(-np.arange(int(SR * 0.004)) / (SR * 0.0008))
        click = fft_filter(np.pad(click, (0, 2048)), lambda f: ((f > 1800) & (f < 7000)).astype(float))[:len(click) + 400]
    for c in range(p["cycles"]):
        for k in range(cyl):
            start = c * cycle + k * gap + offs[k] + rng.normal(0, 0.002) * gap
            i = int(round(start * SR)) % n
            a = loud[k] * rng.uniform(0.93, 1.07)
            idx = (i + np.arange(plen)) % n
            out[idx] += a * pulse
            env[idx] += a * penv
            if click is not None:
                cidx = (i + int(0.003 * SR) + np.arange(len(click))) % n
                out[cidx] += p["clatter"] * click * rng.uniform(0.6, 1.2)
    # Combustion noise follows the firings.
    lo, hi = p["band"]
    hiss = fft_filter(rng.normal(0, 1, n), lambda f: np.exp(-((np.log(np.maximum(f, 1) / np.sqrt(lo * hi))) ** 2) / (2 * 0.6 ** 2)))
    hiss /= np.max(np.abs(hiss)) + 1e-9
    out /= np.max(np.abs(out)) + 1e-9
    out += p["noise"] * hiss * (0.35 + env / (np.max(env) + 1e-9))
    fire_hz = p["rpm"] / 60.0 * cyl / 2.0
    tt = np.arange(n) / SR
    if p.get("rumble"):
        # Half-order body rumble (once per crank turn): heavy engines shake the car.
        crank = p["rpm"] / 60.0
        out += p["rumble"] * (np.sin(2 * np.pi * crank * tt) * 0.6 + np.sin(2 * np.pi * crank * 2 * tt) * 0.4)
    if p.get("whine"):
        # Intake howl: an exact multiple of the loop's base so it stays seamless.
        base = 1.0 / (n / SR)
        for h, g in [(2.0, 1.0), (3.0, 0.45), (4.0, 0.25)]:
            f = round(fire_hz * h / base) * base
            out += p["whine"] * g * np.sin(2 * np.pi * f * tt)
    lp = p["lp"]
    out = fft_filter(out, lambda f: 1.0 / np.sqrt(1.0 + (f / lp) ** 4) * (1.0 - np.exp(-f / 25.0)))
    out /= np.max(np.abs(out)) + 1e-9
    return out * 0.89


def write(path, x):
    wav = path[:-4] + ".wav"
    with wave.open(wav, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", wav, "-c:a", "libvorbis", "-q:a", "4", path], check=True)
    os.remove(wav)


def main():
    only = sys.argv[1:]
    for i, (vid, p) in enumerate(ENGINES.items()):
        if only and vid not in only:
            continue
        x = synth(p, 1000 + i)
        path = os.path.join(OUT, "engine_%s.ogg" % vid)
        write(path, x)
        print("%-18s %5.2f s  %s" % (vid, len(x) / SR, os.path.relpath(path)))


if __name__ == "__main__":
    main()
