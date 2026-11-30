"""Build assets/audio/music/ from the tracks on OpenGameArt.org.

Needs curl and ffmpeg with libvorbis on PATH. Run `python tools/build_music.py`.

Each track is converted to Ogg Vorbis, because MP3 padding leaves a gap at the loop
point, then trimmed of that padding and levelled to about TARGET_LUFS, because the
sources range from -22 to -7 LUFS. docs/ASSETS.md lists authors and licenses.
"""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "assets" / "audio" / "music"
CACHE = Path(tempfile.gettempdir()) / "kinect_music"
BASE_URL = "https://opengameart.org/sites/default/files/"

TARGET_LUFS = -16.0
CEILING_DB = -1.0
EDGE_FADE = 0.004
SILENCE_DB = -50

TRACKS = {
    "menu": "Eye%20of%20the%20Storm.mp3",       # /content/eye-of-the-storm, Joth, CC0
    "traffic": "8bit%20attempt.ogg",            # /content/summer-park-8bit-tune-loop, Scribe, CC0
    "energy_slice": "dirty_.mp3",               # /content/drum-dirty-loop, Gega, CC BY 3.0 (also offered under GPL 3.0)
    "sort_it": "mysterious_calm.ogg",           # /content/mysterious-calm, bart, CC BY 3.0
    "plant_city": "happyland_128_0.mp3",        # /content/wgs-music-20-happy-land-loops, Retimer, CC BY 3.0
}


def run(*command: str) -> str:
    return subprocess.run(command, capture_output=True, text=True, check=True).stderr


def build(track: str, remote: str, work: Path) -> None:
    source = CACHE / (track + Path(remote).suffix)
    if not source.exists():
        source.parent.mkdir(parents=True, exist_ok=True)
        run("curl", "-sSf", "-o", str(source), BASE_URL + remote)
    trimmed = work / f"{track}.wav"
    edges = f"silenceremove=start_periods=1:start_threshold={SILENCE_DB}dB,areverse," \
        f"silenceremove=start_periods=1:start_threshold={SILENCE_DB}dB,areverse"
    run("ffmpeg", "-nostdin", "-y", "-i", str(source), "-af", edges, "-c:a", "pcm_f32le", str(trimmed))
    report = run("ffmpeg", "-nostdin", "-i", str(trimmed), "-af", "ebur128=peak=true", "-f", "null", "-")
    loudness = float(re.findall(r"I:\s+(-?[\d.]+) LUFS", report)[-1])
    peak = float(re.findall(r"Peak:\s+(-?[\d.]+) dBFS", report)[-1])
    gain = min(TARGET_LUFS - loudness, CEILING_DB - peak)
    length = float(re.search(r"Duration: (\d+):(\d+):([\d.]+)", report).group(3)) + \
        60 * int(re.search(r"Duration: (\d+):(\d+):", report).group(2))
    shape = f"volume={gain:.2f}dB,afade=t=in:d={EDGE_FADE},afade=t=out:st={length - EDGE_FADE:.3f}:d={EDGE_FADE}"
    run("ffmpeg", "-nostdin", "-y", "-i", str(trimmed), "-af", shape, "-ar", "44100",
        "-c:a", "libvorbis", "-q:a", "4", str(OUTPUT / f"{track}.ogg"))
    print(f"{track:14} {length:6.1f} s  {loudness:6.1f} -> {loudness + gain:6.1f} LUFS  peak {peak + gain:5.1f} dB")


def main() -> None:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        for track, remote in TRACKS.items():
            build(track, remote, Path(folder))


if __name__ == "__main__":
    main()
