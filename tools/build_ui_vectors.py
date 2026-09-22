"""Build the game's semantic SVG cues. Kenney pack artwork stays unmodified."""
from pathlib import Path
from math import cos, sin, pi

ROOT = Path(__file__).resolve().parents[1] / "assets/ui"
INK = "#172d3b"
GOLD = "#ffcc00"


def save(name, body, width=128, height=128):
    path = ROOT / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
        f'viewBox="0 0 {width} {height}">{body}</svg>\n', encoding="utf-8")


def badge(body):
    return f'<rect x="5" y="5" width="118" height="118" rx="26" fill="#f7fafb" stroke="{INK}" stroke-width="6"/>{body}'


def line(path, color=INK, width=6):
    return f'<path d="{path}" fill="none" stroke="{color}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"/>'


solar = '<circle cx="91" cy="32" r="13" fill="#ffcc00"/>' + line('M91 12V8 M111 32H117 M105 17L110 12')
solar += f'<path d="M26 52H90L102 91H16Z" fill="#419ccb" stroke="{INK}" stroke-width="5"/>'
solar += line('M47 53L43 90 M69 53L74 90 M23 71H95 M58 92V108 M40 108H78', width=4)
wind = line('M64 54V110 M46 110H82', width=8) + f'<path d="M64 51L58 17Q59 10 67 14L74 50 105 72Q107 80 99 80L69 64 33 81Q25 79 30 72L57 54Z" fill="#419ccb" stroke="{INK}" stroke-width="4"/>'
wind += f'<circle cx="64" cy="56" r="8" fill="{GOLD}" stroke="{INK}" stroke-width="4"/>'
hydro = f'<path d="M64 18Q28 56 34 75Q39 91 64 91Q89 91 94 75Q100 56 64 18Z" fill="#419ccb" stroke="{INK}" stroke-width="5"/>' + line('M25 105Q37 97 49 105T73 105T103 105', width=5)
battery = f'<rect x="22" y="37" width="79" height="58" rx="8" fill="white" stroke="{INK}" stroke-width="6"/><path d="M106 51V81" stroke="{INK}" stroke-width="9"/>'
battery += ''.join(f'<rect x="{31+i*22}" y="47" width="15" height="38" rx="3" fill="#47a98a"/>' for i in range(3))
city = f'<path d="M20 105V53H46V25H81V63H108V105Z" fill="#419ccb" stroke="{INK}" stroke-width="5"/>'
city += ''.join(f'<rect x="{x}" y="{y}" width="9" height="11" rx="1" fill="{GOLD}"/>' for x,y in [(28,65),(28,84),(56,38),(56,58),(56,78),(89,76),(89,94)])
for name, body in [('solar',solar),('wind',wind),('hydro',hydro),('battery',battery),('city',city)]:
    save(f'symbols/icon_{name}.svg', badge(body))

play = f'<path d="M42 26L102 64 42 102Z" fill="{GOLD}" stroke="{INK}" stroke-width="6" stroke-linejoin="round"/>'
save('symbols/icon_play.svg', badge(play))

# A gear drawn as eight thick spokes plus a ring, so it reads at small sizes.
gear = ''.join(line(f'M64 20V44 M64 84V108 M20 64H44 M84 64H108 '
                   f'M33 33L50 50 M78 78L95 95 M95 33L78 50 M50 78L33 95', INK, 12))
gear += f'<circle cx="64" cy="64" r="26" fill="white" stroke="{INK}" stroke-width="8"/>'
save('symbols/icon_settings.svg', badge(gear))

pause = ''.join(line(f'M{44+i*26} 30V98', INK, 14) for i in range(2))
save('symbols/icon_pause.svg', badge(pause))

back = line('M28 64H96 M56 36L28 64 56 92', INK, 12)
save('symbols/icon_back.svg', badge(back))

for state in ['on','off']:
    body = f'<rect x="5" y="5" width="86" height="86" rx="20" fill="{INK}" stroke="white" stroke-width="5"/>'
    body += (f'<path d="M53 15L27 53H44L39 81 70 40H52Z" fill="{GOLD}"/>' if state=='on' else '<path d="M32 48H64" stroke="#c3d0d7" stroke-width="7" stroke-linecap="round"/>')
    save(f'symbols/energy_bolt_{state}.svg', body,96,96)

for i,name in enumerate(['empty','low','half','high','full']):
    body = f'<rect x="7" y="19" width="150" height="76" rx="12" fill="{INK}" stroke="white" stroke-width="7"/><path d="M166 40V74" stroke="white" stroke-width="10" stroke-linecap="round"/>'
    for j in range(4):
        body += f'<rect x="{20+j*33}" y="32" width="24" height="50" rx="4" fill="{GOLD if j<i else "none"}" stroke="{GOLD if j<i else "#70818b"}" stroke-width="2"/>'
    save(f'symbols/battery_{name}.svg', body,176,112)

sun = '<circle cx="128" cy="128" r="57" fill="#ffcc00" stroke="#172d3b" stroke-width="9"/>'
for i in range(8):
    a = i*pi/4
    sun += line(f'M{128+79*cos(a):.2f} {128+79*sin(a):.2f}L{128+105*cos(a):.2f} {128+105*sin(a):.2f}', 'white',16)
save('symbols/sun.svg',sun,256,256)
save('symbols/arrow_wind.svg', '<path d="M18 55H203V20L302 80 203 140V105H18Z" fill="#ffcc00" stroke="white" stroke-width="10" stroke-linejoin="round"/>',320,160)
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
