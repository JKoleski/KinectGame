"""Build assets/audio/sfx/ from CC0 sounds on OpenGameArt.org.

Needs curl, 7z and ffmpeg with libvorbis on PATH. Run `python tools/build_sfx.py`.
To change a sound, edit its line in SOUNDS and run the script again.
confirm.ogg is not built here: it is Kenney's UI Pack tap-a.ogg, copied unchanged.

Some players startle easily, so every file gets a short fade in and a fade out,
and no peak goes above CEILING_DB. Each sound is levelled to its own target,
because the sources range from whispered paper to a car horn at full scale.
"""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "assets" / "audio" / "sfx"
TRAIN_OUTPUT = ROOT / "assets" / "audio" / "train"
CACHE = Path(tempfile.gettempdir()) / "kinect_sfx"
BASE_URL = "https://opengameart.org/sites/default/files/"

CEILING_DB = -6.0
FADE_IN = 0.003
RAILS_SECONDS = 8.0
RAILS_CROSSFADE = 0.5
RAILS_BAR = 1.0
RAILS_HITS = (0.0, 0.16, 0.5, 0.66)
RAILS_HIT_DB = -6.0

PACKS = {
    "ding": "dingclicks.7z",            # /content/6-user-interface-ding-clicks, qubodup
    "swish": "swishes.zip",             # /content/swishes-sound-pack, artisticdude
    "ui": "ui_ogg.zip",                 # /content/ui-sound-effects-button-clicks-user-feedback-notifications, Robin Lamb
    "cc0": "100-CC0-SFX_0.zip",         # /content/100-cc0-sfx, rubberduck
    "rustle": "qubodup-rustle.7z",      # /content/20-rustles-dry-leaves, qubodup
    "mech": "mechanical.7z",            # /content/7-mechanical-clicks-and-buzzes, qubodup
    "jingle": "jingleSounds_Kenney.zip",  # /content/85-short-music-jingles, Kenney
    "flame": "flame_0.ogg",             # /content/catching-fire, themightyglider
    "blinker": "blinker01.wav",         # /content/car-blinker-sfx, looneybits
    "bell": "bell_ding1.wav",           # /content/bell-dingschimes, PWL
    "soft_bell": "bell_ding2.wav",      # /content/bell-dingschimes, PWL
    "whistle": "steamwhistle_0.wav",    # /content/steam-whistle, bart
    "rumble": "background_ambience.ogg",  # /content/background-rumble-noise, gryc, CC BY 3.0
}

# id: (pack, file in the pack or None, start, end or None, target mean dB, seconds between repeats, repeats)
SOUNDS = {
    "countdown_tick": ("ui", "click_3.ogg", 0.0, None, -28.0),
    "round_start": ("ui", "ding_deep.ogg", 0.0, 1.2, -26.0),
    "slice_cut": ("swish", "swish-5.wav", 0.02, None, -22.0),
    "mistake": ("ding", "dingCling-negative.ogg", 0.0, None, -24.0),
    "item_lost": ("ui", "dum.ogg", 0.0, None, -24.0),
    "life_gained": ("ding", "dingCling-levelup.ogg", 0.0, None, -24.0),
    "on_fire": ("flame", None, 0.0, None, -22.0),
    "good_drop": ("ding", "dingCling-positive.ogg", 0.0, None, -24.0),
    "item_pick": ("rustle", "rustle05.flac", 0.08, 0.55, -24.0),
    "plant_tree": ("rustle", "rustle02.flac", 0.0, 0.7, -26.0),
    "plant_panel": ("mech", "mechanical_button-01.flac", 0.0, None, -24.0),
    "undo": ("cc0", "paper_02.ogg", 0.03, None, -26.0),
    "warning": ("ui", "alarm2.ogg", 0.0, 1.2, -28.0),
    "signal_switch": ("cc0", "switch_01.ogg", 0.02, None, -24.0),
    "signal_amber": ("blinker", None, 0.0, None, -28.0),
    "crossroad_new": ("ui", "chimes.ogg", 0.0, 1.45, -26.0),
    "train_bell": ("bell", None, 0.0, 0.6, -24.0, 0.42, 3),
    "jam_warning": ("soft_bell", None, 0.0, 1.2, -30.0),
    "round_win": ("jingle", "jingles_STEEL02.ogg", 0.0, None, -22.0),
    "round_over": ("jingle", "jingles_STEEL01.ogg", 0.0, None, -22.0),
}


def run(*command: str) -> str:
    done = subprocess.run(command, capture_output=True, text=True, check=True)
    return done.stderr


def fetch(pack: str) -> Path:
    download = CACHE / "dl" / PACKS[pack]
    if not download.exists():
        download.parent.mkdir(parents=True, exist_ok=True)
        run("curl", "-sSf", "-o", str(download), BASE_URL + PACKS[pack])
    if download.suffix not in (".zip", ".7z"):
        return download
    unpacked = CACHE / "x" / download.stem
    if not unpacked.exists():
        run("7z", "x", "-y", "-o" + str(unpacked), str(download))
    return unpacked


def source_file(pack: str, member: str | None) -> Path:
    found = fetch(pack)
    if member is None:
        return found
    for path in found.rglob(member):
        if "__MACOSX" not in path.parts:
            return path
    raise FileNotFoundError(f"{member} is not in {PACKS[pack]}")


def duration(path: Path) -> float:
    report = run("ffmpeg", "-nostdin", "-i", str(path), "-f", "null", "-")
    times = re.findall(r"time=(\d+):(\d+):([\d.]+)", report)
    hours, minutes, seconds = times[-1]
    return int(hours) * 3600 + int(minutes) * 60 + float(seconds)


def build(sound_id: str, recipe: tuple, work: Path) -> None:
    pack, member, start, end, target = recipe[:5]
    gap, repeats = recipe[5:7] if len(recipe) > 5 else (0.0, 1)
    trimmed = work / f"{sound_id}_trim.wav"
    source = source_file(pack, member)
    span = ["-t", str(end - start)] if end is not None else []
    run("ffmpeg", "-nostdin", "-y", "-ss", str(start), *span, "-i", str(source),
        "-ac", "1", "-ar", "44100", str(trimmed))
    length = duration(trimmed)
    fade_out = max(0.01, length * 0.25)
    shaped = work / f"{sound_id}_shaped.wav"
    fades = f"afade=t=in:d={FADE_IN},afade=t=out:st={length - fade_out:.3f}:d={fade_out:.3f}"
    if repeats > 1:
        hits = "".join(f"[0:a]{fades},adelay={int(gap * 1000 * i)}[h{i}];" for i in range(repeats))
        inputs = "".join(f"[h{i}]" for i in range(repeats))
        mix = f"{hits}{inputs}amix=inputs={repeats}:normalize=0"
        run("ffmpeg", "-nostdin", "-y", "-i", str(trimmed), "-filter_complex", mix, str(shaped))
    else:
        run("ffmpeg", "-nostdin", "-y", "-i", str(trimmed), "-af", fades, str(shaped))
    report = run("ffmpeg", "-nostdin", "-i", str(shaped), "-af", "volumedetect", "-f", "null", "-")
    mean = float(re.search(r"mean_volume: (-?[\d.]+)", report).group(1))
    peak = float(re.search(r"max_volume: (-?[\d.]+)", report).group(1))
    gain = min(target - mean, CEILING_DB - peak)
    run("ffmpeg", "-nostdin", "-y", "-i", str(shaped), "-af", f"volume={gain:.2f}dB",
        "-c:a", "libvorbis", "-q:a", "5", str(OUTPUT / f"{sound_id}.ogg"))
    print(f"{sound_id:16} {length:5.2f} s  mean {mean + gain:6.1f} dB  peak {peak + gain:6.1f} dB")


def level(source: Path, target: float, destination: Path) -> None:
    report = run("ffmpeg", "-nostdin", "-i", str(source), "-af", "volumedetect", "-f", "null", "-")
    mean = float(re.search(r"mean_volume: (-?[\d.]+)", report).group(1))
    peak = float(re.search(r"max_volume: (-?[\d.]+)", report).group(1))
    gain = min(target - mean, CEILING_DB - peak)
    run("ffmpeg", "-nostdin", "-y", "-i", str(source), "-af", f"volume={gain:.2f}dB",
        "-c:a", "libvorbis", "-q:a", "5", str(destination))
    print(f"{destination.name:16} mean {mean + gain:6.1f} dB  peak {peak + gain:6.1f} dB")


## A real train's rumble, crossfaded into itself so it loops, under two metal hits timed like wheels on rail joints.
def build_train_rails(work: Path) -> None:
    rumble = source_file("rumble", None)
    hits = [source_file("cc0", "hit_03.ogg"), source_file("cc0", "hit_04.ogg")]
    body = work / "rails_body.wav"
    tail = work / "rails_tail.wav"
    start = 5.0
    run("ffmpeg", "-nostdin", "-y", "-ss", str(start), "-t", str(RAILS_SECONDS), "-i", str(rumble),
        "-af", f"lowpass=f=2200,afade=t=in:d={RAILS_CROSSFADE}", "-ac", "1", "-ar", "44100", str(body))
    run("ffmpeg", "-nostdin", "-y", "-ss", str(start + RAILS_SECONDS), "-t", str(RAILS_CROSSFADE), "-i", str(rumble),
        "-af", f"lowpass=f=2200,afade=t=out:d={RAILS_CROSSFADE}", "-ac", "1", "-ar", "44100", str(tail))
    bars = int(RAILS_SECONDS / RAILS_BAR)
    delays = [int((bar * RAILS_BAR + offset) * 1000) for bar in range(bars) for offset in RAILS_HITS]
    inputs = ["-i", str(body), "-i", str(tail)]
    graph = ""
    labels = "[0:a][1:a]"
    for index, delay in enumerate(delays):
        inputs += ["-i", str(hits[index % 2])]
        graph += f"[{index + 2}:a]aresample=44100,aformat=channel_layouts=mono,lowpass=f=1800," \
            f"volume={RAILS_HIT_DB}dB,adelay={delay}[h{index}];"
        labels += f"[h{index}]"
    graph += f"{labels}amix=inputs={len(delays) + 2}:normalize=0:duration=first"
    mixed = work / "train_rails.wav"
    run("ffmpeg", "-nostdin", "-y", *inputs, "-filter_complex", graph, "-ac", "1", "-ar", "44100", str(mixed))
    level(mixed, -24.0, TRAIN_OUTPUT / "rails.ogg")


def build_train_whistle(work: Path) -> None:
    trimmed = work / "train_whistle.wav"
    run("ffmpeg", "-nostdin", "-y", "-ss", "0.08", "-i", str(source_file("whistle", None)), "-ac", "1", "-ar", "44100",
        "-af", "afade=t=in:d=0.12,afade=t=out:st=1.5:d=0.5", str(trimmed))
    level(trimmed, -28.0, TRAIN_OUTPUT / "whistle.ogg")


def main() -> None:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    TRAIN_OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        for sound_id, recipe in SOUNDS.items():
            build(sound_id, recipe, Path(folder))
        build_train_rails(Path(folder))
        build_train_whistle(Path(folder))


if __name__ == "__main__":
    main()
