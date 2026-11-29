# shared/ui/brand/make.py — makes every Fasolya logo file (owner, 2026-11-28, ui-instructions.txt section 1): the F of
# four, coffee beans for the brand, warm orange per business type. Run from the repo root: python3 shared/ui/brand/make.py
# It writes the SVGs here (the one source), a copy for the design playground (parked/apple-design/logos/, shown on
# logos.html), then runs icons.mjs, which makes each app's icon files from them. Never edit a written file by hand: change
# this file and run it again, so every copy stays the same.
import pathlib, subprocess, sys
HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUTS = [HERE, ROOT / "parked" / "apple-design" / "logos"]
for out in OUTS: out.mkdir(parents=True, exist_ok=True)
B = "M-30 -2 C-30 -14 -18 -16 -8 -12 C-2 -10 2 -10 8 -12 C18 -16 30 -14 30 -2 C30 12 18 16 0 16 C-18 16 -30 12 -30 -2 Z"
def bean(p):
    return (f'<path d="{B}" transform="translate(-31 -21) rotate(90) scale(0.67 0.78)" fill="{p["a"]}"/>'
            f'<path d="{B}" transform="translate(-31 22) rotate(90) scale(0.67 0.78)" fill="{p["b"]}"/>'
            f'<path d="{B}" transform="translate(14 -31) scale(0.97 0.7)" fill="{p["c"]}"/>'
            f'<path d="{B}" transform="translate(6 -1) scale(0.7 0.65)" fill="{p["d"]}"/>')
def caps(p):
    return (f'<path d="M-43 -21 V-29 A12 12 0 0 1 -19 -29 V-21 Z" fill="{p["a"]}"/><path d="M-43 -21 V-13 A12 12 0 0 0 -19 -13 V-21 Z" fill="{p["at"]}"/>'
            f'<path d="M-43 22 V14 A12 12 0 0 1 -19 14 V22 Z" fill="{p["b"]}"/><path d="M-43 22 V30 A12 12 0 0 0 -19 30 V22 Z" fill="{p["bt"]}"/>'
            f'<path d="M14 -42 H-4 A11 11 0 0 0 -4 -20 H14 Z" fill="{p["c"]}"/><path d="M14 -42 H32 A11 11 0 0 1 32 -20 H14 Z" fill="{p["ct"]}"/>'
            f'<path d="M6 -11 H-5 A10 10 0 0 0 -5 9 H6 Z" fill="{p["d"]}"/><path d="M6 -11 H17 A10 10 0 0 1 17 9 H6 Z" fill="{p["dt"]}"/>')
def win(xs, ys, w):
    return "".join(f'<rect x="{x}" y="{y}" width="5" height="5" rx="1" fill="{w}"/>' for y in ys for x in xs)
def bldg(p):
    w = p["w"]
    return (f'<rect x="-43" y="-41" width="24" height="40" rx="5" fill="{p["a"]}"/>' + win([-38, -29], [-35, -25, -15], w) +
            f'<rect x="-43" y="2" width="24" height="40" rx="5" fill="{p["b"]}"/>' + win([-38, -29], [8, 18], w) +
            f'<rect x="-35" y="30" width="8" height="12" rx="2" fill="{p["d"]}"/>'
            f'<rect x="-15" y="-42" width="58" height="22" rx="5" fill="{p["c"]}"/>' + win([-9, 1, 11, 21, 31], [-34], w) +
            f'<rect x="-15" y="-11" width="42" height="20" rx="5" fill="{p["d"]}"/>' + win([-9, 1, 11], [-4], w))
def tags(p):
    w = p["w"]
    return (f'<path d="M-31 -41 L-19 -29 V-5 Q-19 -1 -23 -1 H-39 Q-43 -1 -43 -5 V-29 Z" fill="{p["a"]}"/><circle cx="-31" cy="-27" r="3" fill="{w}"/>'
            f'<path d="M-31 2 L-19 14 V38 Q-19 42 -23 42 H-39 Q-43 42 -43 38 V14 Z" fill="{p["b"]}"/><circle cx="-31" cy="16" r="3" fill="{w}"/>'
            f'<path d="M-15 -31 L-4 -42 H39 Q43 -42 43 -38 V-24 Q43 -20 39 -20 H-4 Z" fill="{p["c"]}"/><circle cx="-2" cy="-31" r="3" fill="{w}"/>'
            f'<path d="M-15 -1 L-5 -11 H23 Q27 -11 27 -7 V5 Q27 9 23 9 H-5 Z" fill="{p["d"]}"/><circle cx="-3" cy="-1" r="3" fill="{w}"/>')
COFFEE = dict(a="#8B6B4E", b="#2A2421", c="#5C4033", d="#C49A6C", w="#F4EDE2")
COFFEE_DARK = dict(a="#C49A6C", b="#F4EDE2", c="#8B6B4E", d="#E3CBB0", w="#1F1814")
WARM = dict(a="#3B2A20", at="#8C7A6E", b="#8B5A3C", bt="#C9A08A", c="#CC4B0B", ct="#EBA27E", d="#E9A15B", dt="#F5CFA6", w="#F4EDE2")
WARM_DARK = dict(a="#F4EDE2", at="#C9BBA8", b="#B07A55", bt="#D9B79C", c="#FF7A2E", ct="#FFB98F", d="#E9A15B", dt="#F5CFA6", w="#2A1F19")
files = {"brand": (bean, COFFEE, COFFEE_DARK), "restaurant": (bean, WARM, WARM_DARK), "clinic": (caps, WARM, WARM_DARK),
         "hotel": (bldg, WARM, WARM_DARK), "retailer": (tags, WARM, WARM_DARK)}
for name, (draw, light, dark) in files.items():
    for mode, p in (("light", light), ("dark", dark)):
        # Two files per logo:
        # - "<name>-<mode>.svg", a full square: for the phone's home screen. iPhone fills see-through corners with black,
        #   and Android cuts its own shape, so both must get a full square and round it themselves.
        # - "<name>-<mode>-rounded.svg", rounded corners with see-through edges: for the browser tab, the computer's
        #   installed app (Chrome and Edge show it as drawn) and inside the apps.
        for suffix, rx in (("", 0), ("-rounded", 115)):  # 115 of 512 = the corner of Apple's app icons
            svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">'
                   f'<rect width="512" height="512" rx="{rx}" fill="{p["w"]}"/><g transform="translate(256 256) scale(3.4)">{draw(p)}</g></svg>\n')
            for out in OUTS: (out / f"{name}-{mode}{suffix}.svg").write_text(svg)
    # "<name>-badge.svg": the logo's shape alone, white on see-through, cut close: the small icon Android shows in the
    # status bar for a notification. Android keeps only the shape of that icon and paints it white, so a full-colour
    # square showed as a plain white square (owner, 2026-11-29).
    white = {k: "#FFFFFF" for k in light}
    badge = (f'<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="-46 -46 92 92">'
             f'<g>{draw(white)}</g></svg>\n')
    for out in OUTS: (out / f"{name}-badge.svg").write_text(badge)
subprocess.run(["node", str(HERE / "icons.mjs")], check=True, cwd=ROOT)
