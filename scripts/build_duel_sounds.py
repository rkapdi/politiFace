#!/usr/bin/env python3
"""Builds the Duel sound effects (app/assets/audio/duel_*.wav).

Each Duel moment is one finished file: the layers the founder picked in the
Sound Lab, already trimmed, levelled and lined up, so the app makes one play
call per moment and the layers can never drift apart. For a hit, the impact
sits HIT_LEAD ms into the file, which is when the fighter's lunge lands.

Sources: Freesound clips that are CC0, clips generated for Politiface with
ElevenLabs, and tones synthesized here. Clips under a licence that forbids
redistribution (the Sonniss bundle) must never be added: this repository is
public.

  python3 scripts/build_duel_sounds.py <folder with freesound/ and elevenlabs/>

Needs numpy and ffmpeg.
"""
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np

SR = 44100
HIT_LEAD = 180
OUT = Path(__file__).resolve().parent.parent / "app" / "assets" / "audio"
RNG = np.random.default_rng(20261219)


def tone(freq, dur, shape="sine", gain=0.15, to=0, at=0.0):
    """One enveloped oscillator note, optionally gliding to another pitch."""
    n = int(SR * dur)
    t = np.arange(n) / SR
    f = freq * (to / freq) ** (t / dur) if to else np.full(n, float(freq))
    phase = np.cumsum(f) / SR
    wave_ = {
        "sine": np.sin(2 * np.pi * phase),
        "triangle": 2 * np.abs(2 * (phase % 1) - 1) - 1,
        "square": np.sign(np.sin(2 * np.pi * phase)) * 0.8,
        "sawtooth": 2 * (phase % 1) - 1,
    }[shape]
    attack = 0.006
    env = np.where(
        t < attack,
        1e-4 * (gain / 1e-4) ** (t / attack),
        gain * (1e-3 / gain) ** ((t - attack) / max(dur - attack, 1e-3)),
    )
    return at, wave_ * env


def noise(dur, gain, cutoff, at=0.0, kind="lowpass"):
    """A burst of filtered noise with a quick decay."""
    n = int(SR * dur)
    x = RNG.uniform(-1, 1, n) * (1 - np.arange(n) / n) ** 2
    spec = np.fft.rfft(x)
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 1)
    r = f / cutoff
    response = {
        "lowpass": 1 / np.sqrt(1 + r**4),
        "highpass": r**2 / np.sqrt(1 + r**4),
        "bandpass": 1 / np.sqrt(1 + (r - 1 / r) ** 2),
    }[kind]
    return at, np.fft.irfft(spec * response, n) * gain


def clip(root, rel, gain=1.0, trim_ms=0, at=0.0, max_s=None):
    """A recorded clip, mono, with its head trimmed."""
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(root / rel), "-ac", "1",
         "-ar", str(SR), "-f", "f32le", "-"],
        check=True, capture_output=True,
    ).stdout
    x = np.frombuffer(raw, dtype=np.float32).astype(float)[int(trim_ms * SR / 1000):]
    if max_s:
        x = x[: int(max_s * SR)].copy()
        fade = min(len(x), int(0.15 * SR))
        x[-fade:] *= np.linspace(1, 0, fade)
    return at, x * gain


def mix(layers):
    length = max(int(at * SR) + len(x) for at, x in layers)
    out = np.zeros(length)
    for at, x in layers:
        i = int(at * SR)
        out[i:i + len(x)] += x
    return out


def finish(x, loudness, ceiling=0.89):
    """Levels the loudest 300 ms to [loudness] RMS, then soft-limits."""
    window = int(0.3 * SR)
    power = np.convolve(x**2, np.ones(window) / window, mode="full")
    x = x * (loudness / max(np.sqrt(power.max()), 1e-6))
    over = np.abs(x) > ceiling * 0.7
    knee = ceiling * 0.7
    x[over] = np.sign(x[over]) * (
        knee + (ceiling - knee) * np.tanh((np.abs(x[over]) - knee) / (ceiling - knee))
    )
    audible = np.nonzero(np.abs(x) > 0.002)[0]
    x = x[: audible[-1] + 1]
    fade = min(len(x), int(0.01 * SR))
    x[-fade:] *= np.linspace(1, 0, fade)
    return x


def main(root):
    lead = HIT_LEAD / 1000
    swing = lead - 0.15
    fs, orig, el = "freesound/", "freesound/originals/", "elevenlabs/"

    def c(rel, *a, **k):
        return clip(root, rel, *a, **k)

    def whoosh(gain, at=swing):
        a, x = noise(0.16, 0.25, 2600, at, "bandpass")
        return a, x * gain * 3

    moments = {
        # name: (loudness, layers)
        "round": (0.16, [c(orig + "184438__capslok__cash-register-fake.wav", 1.99, 445, max_s=1.4)]),
        "floor": (0.13, [tone(523, .08, "square", .16), tone(784, .3, "square", .18, at=.09), noise(.2, .2, 5000, .09, "highpass")]),
        "lock": (0.07, [c(orig + "342200__christopherderp__videogame-menu-button-click.wav", 1.5)]),
        "tick": (0.05, [c(orig + "534094__pbimal__clock-tick-01.flac", 6.267, max_s=.3)]),
        "hit": (0.16, [whoosh(.7), c(fs + "hit_light__fs104183.n.mp3", 1.0, 259, max_s=.8)]),
        "hit_snap": (0.18, [whoosh(.8), c(fs + "hit_heavy__fs248142.n.mp3", 1.0, at=lead - .031)]),
        "stumble": (0.11, [c(fs + "miss__fs326133.n.mp3", 1.0, 545, max_s=.9)]),
        "chain": (0.11, [c(orig + "683101__florianreichelt__quick-woosh.mp3", 1.316, max_s=1.0)]),
        "gavel_ready": (0.10, [tone(523, .1, "triangle", .16), tone(784, .1, "triangle", .16, at=.09), tone(1047, .22, "triangle", .18, at=.18)]),
        "gavel_drop": (0.13, [noise(.5, .3, 900, 0, "bandpass"), tone(110, .5, "sawtooth", .2, 440), tone(55, .5, "sine", .5, 110)]),
        "gavel_land": (0.19, [whoosh(.8, 0), c(el + "gavel__el2.mp3", 1.0, at=lead), c(orig + "635110__radiocounseling__crowd-gasp.wav", .24, 725, at=lead + .12)]),
        "ko": (0.20, [c(el + "whoosh__el5.mp3", .5, max_s=.4), c(el + "ko_slam__el1.mp3", 1.0, at=lead)]),
        "time": (0.10, [tone(700, .4, "square", .14, 690)]),
        "quickfire": (0.09, [tone(f, .06, "square", .12, at=i * .05) for i, f in enumerate([880, 1100, 1320, 1760])]),
        "win": (0.17, [c(orig + "415504__exchanger__tadaa.wav", .902, 800, max_s=2.6)]),
        "lose": (0.09, [tone(f, .3, "triangle", .14, at=i * .17) for i, f in enumerate([392, 349, 294, 220])]),
    }
    for name, (loudness, layers) in moments.items():
        x = finish(mix(layers), loudness)
        path = OUT / f"duel_{name}.wav"
        with wave.open(str(path), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((x * 32767).astype("<i2").tobytes())
        peak_at = int(np.argmax(np.abs(x)) / SR * 1000)
        print(f"{path.name:24} {len(x) / SR * 1000:6.0f} ms  peak {np.abs(x).max():.2f} at {peak_at} ms  {path.stat().st_size // 1024} KB")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]).expanduser())
