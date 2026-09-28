"""Build the game's procedural SFX. Kenney pack audio stays unmodified.

Pure Python standard library: math, wave, random, struct. Every file is
44100 Hz, 16-bit, mono. Regenerate with `python tools/build_audio.py`;
output is deterministic (fixed seeds, no clock input), so a rebuild is
byte-identical.

Sound rules for this audience: soft attacks everywhere (a raised-cosine
fade in, never a sample that starts mid-wave), gentle levels (peaks near
0.45, never full scale), and releases long enough that nothing clicks or
pops at the end. Nothing here is loud, sudden or startling.

Vendored, not generated: `confirm.ogg`'s and `lights_off.ogg`'s sources
are Kenney UI Pack clicks copied from `assets/kenney/ui-pack/Sounds/`
(see docs/ASSETS.md). This script writes only the synthesized
`minigame_success.wav`, the chime Energy Slice plays when a life comes back.
"""
from pathlib import Path
import math
import struct
import wave

ROOT = Path(__file__).resolve().parents[1] / "assets/audio/sfx"
RATE = 44100
TAU = 2.0 * math.pi


# --- small synthesis helpers -------------------------------------------


def envelope(n, attack, release):
    """Raised-cosine attack and release on an otherwise flat envelope."""
    a = max(1, int(attack * RATE))
    r = max(1, int(release * RATE))
    out = [1.0] * n
    for i in range(min(a, n)):
        out[i] = 0.5 - 0.5 * math.cos(TAU * 0.5 * i / a)
    for i in range(min(r, n)):
        out[n - 1 - i] = 0.5 - 0.5 * math.cos(TAU * 0.5 * i / r)
    return out


def note(freq, dur, attack, decay_tau, partials, level=1.0):
    """One soft struck tone: sine partials under an exponential decay."""
    n = int(dur * RATE)
    out = []
    for i in range(n):
        t = i / RATE
        amp = level * math.exp(-t / decay_tau)
        s = 0.0
        for k, weight in enumerate(partials, start=1):
            s += weight * math.sin(TAU * freq * k * t)
        out.append(s * amp)
    e = envelope(n, attack, min(0.08, dur * 0.25))
    return [s * e for s, e in zip(out, e)]


def place(canvas, samples, at):
    """Add `samples` into `canvas` at time `at`, trimmed at the canvas end."""
    start = int(at * RATE)
    for i, s in enumerate(samples):
        if start + i >= len(canvas):
            break
        canvas[start + i] += s
    return canvas


def normalize(samples, peak):
    m = max(1e-9, max(abs(s) for s in samples))
    return [s * peak / m for s in samples]


def write_wav(name, samples):
    ROOT.mkdir(parents=True, exist_ok=True)
    path = ROOT / (name + ".wav")
    frames = bytearray()
    for s in samples:
        frames += struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767))
    w = wave.open(str(path), "wb")
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(RATE)
    w.writeframes(bytes(frames))
    w.close()
    print("wrote %s (%.2fs)" % (path.name, len(samples) / RATE))


# --- the sounds ---------------------------------------------------------


def minigame_success():
    """A warm three-note chime: C5, E5, G5, staggered, decaying softly."""
    canvas = [0.0] * int(1.25 * RATE)
    for i, freq in enumerate([523.25, 659.25, 783.99]):
        place(canvas, note(freq, 0.9, 0.018, 0.34, [1.0, 0.42, 0.14]), i * 0.16)
    return normalize(canvas, 0.5)


SOUNDS = [
    minigame_success,
]

if __name__ == "__main__":
    for sound in SOUNDS:
        write_wav(sound.__name__, sound())
