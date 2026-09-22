"""Build the game's procedural SFX. Kenney pack audio stays unmodified.

Pure Python standard library: math, wave, random, struct. Every file is
44100 Hz, 16-bit, mono. Regenerate with `python tools/build_audio.py`;
output is deterministic (fixed seeds, no clock input), so a rebuild is
byte-identical.

Sound rules for this audience: soft attacks everywhere (a raised-cosine
fade in, never a sample that starts mid-wave), gentle levels (peaks near
0.45, never full scale), and releases long enough that nothing clicks or
pops at the end. Nothing here is loud, sudden or startling.

Vendored, not generated: `confirm.wav`'s and `lights_off.ogg`'s sources
are Kenney UI Pack clicks copied from `assets/kenney/ui-pack/Sounds/`
(see docs/ASSETS.md). This script writes only the nine synthesized ids.
"""
from pathlib import Path
import math
import random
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


def lowpass(samples, cutoff):
    """One-pole lowpass. Cheap, and smooth enough for soft sound effects."""
    alpha = 1.0 - math.exp(-TAU * cutoff / RATE)
    out = []
    y = 0.0
    for x in samples:
        y += alpha * (x - y)
        out.append(y)
    return out


def highpass(samples, cutoff):
    lp = lowpass(samples, cutoff)
    return [x - l for x, l in zip(samples, lp)]


def lowpass_sweep(samples, cutoffs):
    """One-pole lowpass whose cutoff is given per sample, for whooshes."""
    out = []
    y = 0.0
    for x, cutoff in zip(samples, cutoffs):
        y += (1.0 - math.exp(-TAU * cutoff / RATE)) * (x - y)
        out.append(y)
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


def noise_burst(dur, attack, decay_tau, hp, lp, level, rng):
    """Filtered noise with an exponential decay: splashes, ticks, puffs."""
    n = int(dur * RATE)
    xs = lowpass(highpass([rng.uniform(-1.0, 1.0) for _ in range(n)], hp), lp)
    out = []
    for i in range(n):
        t = i / RATE
        a = 0.5 - 0.5 * math.cos(TAU * 0.5 * min(1.0, t / attack))
        out.append(xs[i] * a * math.exp(-t / decay_tau) * level)
    return out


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


def water_flowing():
    """Two seconds of river, built to loop with no seam.

    The last 0.12 s are crossfaded over the first 0.12 s, so sample
    N-1 -> sample 0 is sample-continuous and the file can loop cleanly.
    Nothing else here loops: play_sfx has no stop path and a looping
    stream never emits `finished`, so an import-time loop would pin an
    SFX voice forever. Playback stays one-shot until an ambient loop
    with a stop path exists; then edit/loop_mode=2 (Forward) in the
    .import file is all it takes.
    """
    n = int(2.0 * RATE)
    xfade = int(0.12 * RATE)
    rng = random.Random(20260922)
    noise = [rng.uniform(-1.0, 1.0) for _ in range(n + xfade)]
    body = lowpass(highpass(noise, 160), 1500)
    # Two slow swells so it breathes like water rather than hissing flat.
    body = [
        b * (1.0 + 0.22 * math.sin(TAU * 0.6 * i / RATE)
             + 0.13 * math.sin(TAU * 2.1 * i / RATE + 1.3))
        for i, b in enumerate(body)
    ]
    rumble = lowpass(noise, 220)
    mixed = [0.9 * b + 0.35 * r for b, r in zip(body, rumble)]
    out = mixed[:n]
    for i in range(xfade):
        w = 0.5 - 0.5 * math.cos(math.pi * i / xfade)
        out[i] = mixed[n + i] * (1.0 - w) + mixed[i] * w
    return normalize(out, 0.42)


def cloud_cleared():
    """A soft airy puff that opens up: the cloud lifting off the panel."""
    dur = 0.6
    n = int(dur * RATE)
    rng = random.Random(20260923)
    noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    cutoffs = [900.0 + 1500.0 * (i / n) for i in range(n)]
    puffed = lowpass_sweep(highpass(noise, 300), cutoffs)
    e = envelope(n, 0.20, 0.28)
    return normalize([s * e for s, e in zip(puffed, e)], 0.4)


def solar_aligned():
    """A bright, small ding for the panel locking onto the sun."""
    canvas = [0.0] * int(0.6 * RATE)
    place(canvas, note(880.0, 0.5, 0.012, 0.16, [1.0, 0.4, 0.18]), 0.0)
    place(canvas, note(1760.0, 0.4, 0.012, 0.09, [1.0], level=0.25), 0.03)
    return normalize(canvas, 0.45)


def wind_aligned():
    """An airy swell with a faint fifth underneath: the rotor catching wind."""
    dur = 0.95
    n = int(dur * RATE)
    rng = random.Random(20260924)
    noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    e = envelope(n, 0.32, 0.5)
    cutoffs = [320.0 + 980.0 * e[i] for i in range(n)]
    airy = lowpass_sweep(noise, cutoffs)
    canvas = [a * e[i] for i, a in enumerate(airy)]
    for freq in [392.0, 587.99]:
        tone = note(freq, dur, 0.3, 1.2, [1.0], level=0.05)
        canvas = [c + t for c, t in zip(canvas, tone)]
    return normalize(canvas, 0.4)


def branch_cleared():
    """A gentle woody knock with a soft tick: the branch leaving the blades."""
    canvas = [0.0] * int(0.5 * RATE)
    place(canvas, note(172.0, 0.4, 0.006, 0.09, [1.0, 0.35, 0.12]), 0.0)
    rng = random.Random(20260925)
    place(canvas, noise_burst(0.03, 0.002, 0.012, 2400.0, 8000.0, 0.25, rng), 0.0)
    return normalize(canvas, 0.45)


def debris_cleared():
    """A low knock plus a small splash: the log leaving the tailrace."""
    canvas = [0.0] * int(0.7 * RATE)
    rng = random.Random(20260926)
    place(canvas, note(118.0, 0.5, 0.008, 0.12, [1.0, 0.4]), 0.0)
    place(canvas, noise_burst(0.35, 0.015, 0.10, 450.0, 1800.0, 0.5, rng), 0.0)
    place(canvas, note(118.0, 0.35, 0.008, 0.10, [1.0, 0.4], level=0.5), 0.13)
    return normalize(canvas, 0.45)


def battery_charging():
    """Three short plucks rising: G4, C5, E5. Power going in."""
    canvas = [0.0] * int(0.85 * RATE)
    for i, freq in enumerate([392.0, 523.25, 659.25]):
        place(canvas, note(freq, 0.45, 0.014, 0.2, [1.0, 0.3]), i * 0.17)
    return normalize(canvas, 0.45)


def battery_discharging():
    """The charging motif falling: E5, C5, G4. Power going back out."""
    canvas = [0.0] * int(0.95 * RATE)
    for i, freq in enumerate([659.25, 523.25, 392.0]):
        place(canvas, note(freq, 0.45, 0.014, 0.2, [1.0, 0.3]), i * 0.19)
    return normalize(canvas, 0.45)


SOUNDS = [
    minigame_success,
    water_flowing,
    cloud_cleared,
    solar_aligned,
    wind_aligned,
    branch_cleared,
    debris_cleared,
    battery_charging,
    battery_discharging,
]

if __name__ == "__main__":
    for sound in SOUNDS:
        write_wav(sound.__name__, sound())
