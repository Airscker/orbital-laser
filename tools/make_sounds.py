#!/usr/bin/env python3
"""Synthesises the Orbital Laser sounds from scratch (no samples, no voice) and encodes them as Ogg.

    python3 tools/make_sounds.py      (needs ffmpeg with libvorbis)

- lock-on.ogg   a low capacitor hum that rises while the cannon locks on
- fire.ogg      the discharge on the platform: a short electric crack and a falling whine
- beam.ogg      the beam arriving on the planet: a sizzling column of sound
- impact.ogg    a deep, muffled thump with a little debris noise
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "orbital-laser", "sound")
SR = 44100
rng = np.random.default_rng(17)


def t_axis(sec):
    return np.arange(int(SR * sec)) / SR


def lowpass(x, cutoff):
    """One-pole low-pass, cutoff in Hz (scalar or per-sample array)."""
    cutoff = np.broadcast_to(np.asarray(cutoff, float), x.shape)
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc = (1 - a[i]) * x[i] + a[i] * acc
        y[i] = acc
    return y


def highpass(x, cutoff):
    return x - lowpass(x, cutoff)


def envelope(t, attack, release, total):
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    r = np.clip((total - t) / max(release, 1e-4), 0, 1)
    return a * r


def chirp(t, f0, f1, curve=1.0):
    """Sine sweep from f0 to f1 over the duration of t."""
    u = (t / t[-1]) ** curve
    f = f0 + (f1 - f0) * u
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def lock_on():
    T = 2.0
    t = t_axis(T)
    hum = 0.5 * np.sin(2 * np.pi * 50 * t) + 0.25 * np.sin(2 * np.pi * 100 * t) + 0.12 * np.sin(2 * np.pi * 150 * t)
    rise = chirp(t, 180, 620, 1.6) * 0.18 + chirp(t, 361, 1243, 1.6) * 0.05
    buzz = lowpass(rng.standard_normal(len(t)), 900) * 0.25 * (t / T)
    env = envelope(t, 0.5, 0.12, T) * (0.4 + 0.6 * t / T)
    return (hum * 0.6 + rise + buzz) * env


def fire():
    T = 1.1
    t = t_axis(T)
    crack = highpass(rng.standard_normal(len(t)), 1500) * np.exp(-t / 0.035)
    whine = chirp(t, 1400, 260, 0.6) * 0.22 * np.exp(-t / 0.35)
    thump = np.sin(2 * np.pi * np.cumsum(90 * np.exp(-t / 0.2) + 35) / SR) * np.exp(-t / 0.25) * 0.7
    return (crack * 0.6 + whine + thump) * envelope(t, 0.002, 0.2, T)


def beam():
    T = 1.4
    t = t_axis(T)
    sizzle = lowpass(highpass(rng.standard_normal(len(t)), 2500), 7000)
    flutter = 0.6 + 0.4 * np.sin(2 * np.pi * 31 * t + 2 * np.sin(2 * np.pi * 3 * t))
    roar = lowpass(rng.standard_normal(len(t)), 300) * 1.6
    tone = 0.15 * np.sin(2 * np.pi * 220 * t) + 0.08 * np.sin(2 * np.pi * 331 * t)
    return (sizzle * 0.35 * flutter + roar * 0.5 + tone) * envelope(t, 0.03, 0.5, T)


def impact():
    T = 2.2
    t = t_axis(T)
    boom = np.sin(2 * np.pi * np.cumsum(70 * np.exp(-t / 0.15) + 28) / SR) * np.exp(-t / 0.55)
    rumble = lowpass(rng.standard_normal(len(t)), 160) * 3.0 * np.exp(-t / 0.7)
    debris = lowpass(highpass(rng.standard_normal(len(t)), 800), 3000) * 0.25 * np.exp(-t / 0.3)
    return (boom + rumble * 0.6 + debris) * envelope(t, 0.004, 0.6, T)


def write(name, x, peak=0.7):
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, name + ".wav")
        with wave.open(wav, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((x * 32767).astype(np.int16).tobytes())
        out = os.path.join(OUT, name + ".ogg")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", out], check=True)
    print("wrote", os.path.relpath(out, HERE))


if __name__ == "__main__":
    write("lock-on", lock_on(), 0.5)
    write("fire", fire(), 0.7)
    write("beam", beam(), 0.6)
    write("impact", impact(), 0.8)
