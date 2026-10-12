"""Build the aim mark and dwell ring SVGs. Kenney pack artwork stays unmodified."""
from pathlib import Path
from math import cos, sin, pi

ROOT = Path(__file__).resolve().parents[1] / "addons/utfpr_kinect/assets"
INK = "#172d3b"
GOLD = "#ffcc00"


def save(name, body, width=128, height=128):
    path = ROOT / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
        f'viewBox="0 0 {width} {height}">{body}</svg>\n', encoding="utf-8")


def line(path, color=INK, width=6):
    return f'<path d="{path}" fill="none" stroke="{color}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"/>'


save('symbols/aim.svg','<circle cx="16" cy="16" r="11" fill="#172d3b" stroke="white" stroke-width="3"/><circle cx="16" cy="16" r="4" fill="#ffcc00"/>',32,32)

for i in range(21):
    a = -pi/2 + 2*pi*i/20
    x,y = 128+103*cos(a),128+103*sin(a)
    body = '<circle cx="128" cy="128" r="103" fill="none" stroke="white" stroke-width="22"/><circle cx="128" cy="128" r="103" fill="none" stroke="#172d3b" stroke-width="16"/>'
    if i == 20:
        body += '<circle cx="128" cy="128" r="103" fill="none" stroke="#ffcc00" stroke-width="10"/>'
    elif i:
        body += line(f'M128 25A103 103 0 {1 if i>10 else 0} 1 {x:.3f} {y:.3f}', GOLD,10)
    body += f'<circle cx="{x:.3f}" cy="{y:.3f}" r="12" fill="{GOLD}" stroke="{INK}" stroke-width="4"/>'
    save(f'dwell/dwell_ring_{i:02}.svg',body,256,256)
