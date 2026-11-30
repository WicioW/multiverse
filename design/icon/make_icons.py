#!/usr/bin/env python3
"""Writes the Multiverse app icon proposals as 1024x1024 SVGs next to this file.

Canvas follows the macOS icon grid: an 824 px squircle centred on a 1024 px canvas.
"""
import math
from pathlib import Path

OUT = Path(__file__).parent
C, H = 512, 412  # squircle centre and half size


def squircle(cx=C, cy=C, h=H, n=5.0, steps=720):
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        c, s = math.cos(t), math.sin(t)
        x = cx + h * math.copysign(abs(c) ** (2 / n), c)
        y = cy + h * math.copysign(abs(s) ** (2 / n), s)
        pts.append(f"{x:.1f},{y:.1f}")
    return "M" + " L".join(pts) + " Z"


SQ = squircle()


def icon(name, defs, bg, body, sheen=True):
    """Squircle with background, clipped artwork, Liquid Glass sheen and rim, drop shadow."""
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
  <clipPath id="sq"><path d="{SQ}"/></clipPath>
  <filter id="iconShadow" x="-10%" y="-10%" width="120%" height="125%">
    <feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#000" flood-opacity="0.28"/>
  </filter>
  <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#fff" stop-opacity="0.38"/>
    <stop offset="0.45" stop-color="#fff" stop-opacity="0.06"/>
    <stop offset="1" stop-color="#fff" stop-opacity="0"/>
  </linearGradient>
  <linearGradient id="rim" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#fff" stop-opacity="0.7"/>
    <stop offset="0.5" stop-color="#fff" stop-opacity="0.12"/>
    <stop offset="1" stop-color="#fff" stop-opacity="0.35"/>
  </linearGradient>
{defs}
</defs>
<g filter="url(#iconShadow)"><path d="{SQ}" fill="{bg}"/></g>
<g clip-path="url(#sq)">
{body}
  {'<path d="' + SQ + '" fill="url(#sheen)"/>' if sheen else ""}
</g>
<path d="{SQ}" fill="none" stroke="url(#rim)" stroke-width="5"/>
</svg>
'''
    (OUT / f"{name}.svg").write_text(svg)


def screen(x, y, w, h, grad, r, dim=0.0, shadow=None, menubar=True):
    """A desktop thumbnail: wallpaper gradient, a menu bar strip, a glass edge."""
    sh = f' filter="url(#{shadow})"' if shadow else ""
    mb = (f'<rect x="{x}" y="{y}" width="{w}" height="{h*0.075:.1f}" fill="#fff" fill-opacity="0.45"/>'
          if menubar else "")
    d = (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="#0b0b2a" fill-opacity="{dim}"/>'
         if dim else "")
    cid = f"c{abs(hash((x, y, w, h))) % 10**8}"
    return f'''  <clipPath id="{cid}"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}"/></clipPath>
  <g{sh}><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="url(#{grad})"/></g>
  <g clip-path="url(#{cid})">
    <ellipse cx="{x + w*0.3:.1f}" cy="{y + h*1.05:.1f}" rx="{w*0.55:.1f}" ry="{h*0.45:.1f}" fill="#fff" fill-opacity="0.18"/>
    <ellipse cx="{x + w*0.85:.1f}" cy="{y + h*1.1:.1f}" rx="{w*0.45:.1f}" ry="{h*0.35:.1f}" fill="#000" fill-opacity="0.10"/>
    {mb}
  </g>
  {d}
  <rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="none" stroke="#fff" stroke-opacity="0.55" stroke-width="{max(2, w/90):.1f}"/>'''


def lg(id_, a, b, x2=1, y2=1):
    return (f'  <linearGradient id="{id_}" x1="0" y1="0" x2="{x2}" y2="{y2}">'
            f'<stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient>')


# Round 2: many spaces at once, and the way they move from one to the next.

WORLDS = [  # one wallpaper per space, light corner first
    ("#FF7AA8", "#E0306E"),  # pink
    ("#FFB25C", "#F26B1D"),  # orange
    ("#FFE27A", "#F2B01D"),  # amber
    ("#7BEBB0", "#1FB27A"),  # green
    ("#7FD6FF", "#1E8BE0"),  # blue
    ("#B79BFF", "#6A3CE0"),  # violet
]


def world_grads(prefix):
    return "\n".join(lg(f"{prefix}{i}", a, b) for i, (a, b) in enumerate(WORLDS))


def stroke_poly(pts, fill, round_=28, extra=""):
    """A polygon with rounded corners: same paint as fill and as a fat round-joined stroke."""
    p = " ".join(f"{x:.1f},{y:.1f}" for x, y in pts)
    return (f'<polygon points="{p}" fill="{fill}" stroke="{fill}" stroke-width="{round_}" '
            f'stroke-linejoin="round"{extra}/>')


# ---- D: Portal (spaces nested one behind another, a tunnel through many worlds) ----
def portal():
    defs = [lg("bgD", "#1A0B2E", "#3A0F3F"), world_grads("w"),
            '''  <filter id="depth" x="-20%" y="-20%" width="140%" height="140%">
    <feDropShadow dx="0" dy="6" stdDeviation="16" flood-color="#000" flood-opacity="0.55"/></filter>
  <radialGradient id="core" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#fff"/><stop offset="0.6" stop-color="#E9F6FF"/><stop offset="1" stop-color="#BDE6FF"/></radialGradient>
  <radialGradient id="coreGlow" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#fff" stop-opacity="0.9"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>''']
    body = []
    W0, H0 = 740, 500
    scales = [1.0, 0.8, 0.64, 0.51, 0.41, 0.33]
    vx, vy = 548, 470  # vanishing point, a little up and right: we are moving into it
    for i, s in enumerate(scales):
        w, h = W0 * s, H0 * s
        cx = C + (vx - C) * (1 - s) * 1.6
        cy = 540 + (vy - 540) * (1 - s) * 1.6
        x, y, r = cx - w / 2, cy - h / 2, 64 * s
        body.append(f'  <rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}" fill="url(#w{i})" filter="url(#depth)"/>')
        # menu bar of that space and a glass edge
        body.append(f'  <rect x="{x + r*0.9:.1f}" y="{y + 9*s:.1f}" width="{w - 1.8*r:.1f}" height="{max(5, 10*s):.1f}" rx="{5*s:.1f}" fill="#fff" fill-opacity="0.45"/>')
        body.append(f'  <rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}" fill="none" stroke="#fff" stroke-opacity="0.5" stroke-width="{max(2.5, 5*s):.1f}"/>')
    s = 0.25
    w, h = W0 * s, H0 * s
    cx, cy = C + (vx - C) * (1 - s) * 1.6, 540 + (vy - 540) * (1 - s) * 1.6
    body.append(f'  <ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{w:.1f}" ry="{h:.1f}" fill="url(#coreGlow)"/>')
    body.append(f'  <rect x="{cx - w/2:.1f}" y="{cy - h/2:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{64*s:.1f}" fill="url(#core)"/>')
    icon("D-portal", "\n".join(defs), "url(#bgD)", "\n".join(body))


# ---- E: Carousel (spaces on a curved track, the front one facing you) ---------------
def carousel():
    defs = [lg("bgE", "#FFF4EA", "#FFC9B5", 0, 1), world_grads("w"),
            '''  <filter id="shE" x="-30%" y="-30%" width="160%" height="180%">
    <feDropShadow dx="0" dy="18" stdDeviation="20" flood-color="#7a2a1a" flood-opacity="0.35"/></filter>
''']
    top, bot, mid = 330, 590, 460  # front screen edges, horizon
    # side panels: (near x, far x, near half-height, far half-height, world, dim)
    sides = [(-1, 300, 150, 112, 80, 0, 0.30), (-1, 150, 40, 80, 52, 3, 0.45),
             (1, 724, 874, 112, 80, 5, 0.30), (1, 874, 984, 80, 52, 4, 0.45)]
    shapes = []
    for side, nx, fx, nh, fh, wi, dim in reversed(sides):
        if side < 0:
            nx, fx = C - (C - nx), fx
        pts = [(fx, mid - fh), (nx, mid - nh), (nx, mid + nh), (fx, mid + fh)]
        shapes.append((pts, f"url(#w{wi})", dim))
    front = [(C - 205, top), (C + 205, top), (C + 205, bot), (C - 205, bot)]
    shapes.append((front, "url(#w4)", 0))

    def draw(extra=""):
        out = []
        for pts, fill, dim in shapes:
            out.append("  " + stroke_poly(pts, fill, 40, extra))
            if dim:  # group opacity so fill and fat stroke darken once, not twice where they overlap
                out.append(f'  <g opacity="{dim}">' + stroke_poly(pts, "#3c140a", 40) + '</g>')
        return out

    body = ['  <ellipse cx="512" cy="460" rx="430" ry="260" fill="#fff" fill-opacity="0.5"/>']
    body.append('  <g filter="url(#shE)">')
    body += draw()
    body.append('  </g>')
    # front space details: menu bar, a window, glass edge
    body.append(f'  <rect x="{C-120}" y="{top+70}" width="240" height="150" rx="18" fill="#fff" fill-opacity="0.85"/>')
    body.append(f'  <rect x="{C-120}" y="{top+70}" width="240" height="26" rx="13" fill="#1E8BE0" fill-opacity="0.25"/>')
    body.append(f'  <rect x="{C-225}" y="{top-20}" width="450" height="{bot-top+40}" rx="40" fill="none" stroke="#fff" stroke-opacity="0.7" stroke-width="5"/>')
    icon("E-carousel", "\n".join(defs), "url(#bgE)", "\n".join(body))


# ---- F: Slide (one space sliding over the trail of the ones it passed) --------------
def slide():
    defs = [lg("bgF", "#2E1A7A", "#7B2FD0"), world_grads("w"),
            '''  <filter id="shF" x="-30%" y="-30%" width="160%" height="180%">
    <feDropShadow dx="-6" dy="20" stdDeviation="22" flood-color="#10002a" flood-opacity="0.5"/></filter>
  <linearGradient id="speed" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0" stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#fff" stop-opacity="0.7"/></linearGradient>''']
    w, h, y = 470, 320, 360
    xs = [40, 125, 205, 280, 345]
    body = []
    for i, x in enumerate(xs[:-1]):
        op = 0.22 + 0.18 * i
        body.append(f'  <rect x="{x}" y="{y}" width="{w}" height="{h}" rx="44" fill="url(#w{i})" fill-opacity="{op:.2f}"/>')
        body.append(f'  <rect x="{x}" y="{y}" width="{w}" height="{h}" rx="44" fill="none" stroke="#fff" stroke-opacity="{op*0.8:.2f}" stroke-width="4"/>')
    x = xs[-1]
    body.append(f'  <g filter="url(#shF)"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="44" fill="url(#w4)"/></g>')
    body.append(f'  <clipPath id="fr"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="44"/></clipPath>')
    body.append(f'  <g clip-path="url(#fr)"><rect x="{x}" y="{y}" width="{w}" height="26" fill="#fff" fill-opacity="0.5"/>'
                f'<ellipse cx="{x + w*0.3}" cy="{y + h*1.05}" rx="{w*0.6}" ry="{h*0.45}" fill="#fff" fill-opacity="0.2"/></g>')
    body.append(f'  <rect x="{x}" y="{y}" width="{w}" height="{h}" rx="44" fill="none" stroke="#fff" stroke-opacity="0.8" stroke-width="6"/>')
    for sy, sw, sx in ((y + 70, 260, -20), (y + 160, 330, -40), (y + 250, 220, 10)):
        body.append(f'  <rect x="{xs[0] + sx}" y="{sy - 7}" width="{sw}" height="14" rx="7" fill="url(#speed)" fill-opacity="0.5"/>')
    icon("F-slide", "\n".join(defs), "url(#bgF)", "\n".join(body))


# ---- Round 3: parallel spaces, a row of desktops receding into space like planets ----
import random

COSMOS_DEFS = '''  <linearGradient id="spaceBold" x1="0" y1="0" x2="0.3" y2="1">
    <stop offset="0" stop-color="#2B1C78"/><stop offset="1" stop-color="#0C0A30"/></linearGradient>
  <radialGradient id="space" cx="0.3" cy="0.25" r="0.9">
    <stop offset="0" stop-color="#1B1240"/><stop offset="0.55" stop-color="#0A0820"/><stop offset="1" stop-color="#030210"/></radialGradient>
  <radialGradient id="nebM" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#D0307A" stop-opacity="0.45"/><stop offset="1" stop-color="#D0307A" stop-opacity="0"/></radialGradient>
  <radialGradient id="nebB" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#3A5BFF" stop-opacity="0.35"/><stop offset="1" stop-color="#3A5BFF" stop-opacity="0"/></radialGradient>
  <radialGradient id="sun" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#fff"/><stop offset="0.12" stop-color="#FFE9C9" stop-opacity="0.9"/>
    <stop offset="0.4" stop-color="#FF9A5A" stop-opacity="0.25"/><stop offset="1" stop-color="#FF9A5A" stop-opacity="0"/></radialGradient>
  <linearGradient id="night" x1="0" y1="0" x2="1" y2="0.35">
    <stop offset="0" stop-color="#000" stop-opacity="0"/><stop offset="0.45" stop-color="#000" stop-opacity="0.1"/>
    <stop offset="1" stop-color="#05030f" stop-opacity="0.78"/></linearGradient>
  <linearGradient id="rimLight" x1="0" y1="0" x2="1" y2="0.6">
    <stop offset="0" stop-color="#FFF3E0" stop-opacity="0.95"/><stop offset="0.5" stop-color="#fff" stop-opacity="0.15"/>
    <stop offset="1" stop-color="#fff" stop-opacity="0.05"/></linearGradient>
  <filter id="cast" x="-30%" y="-30%" width="160%" height="160%">
    <feDropShadow dx="-14" dy="10" stdDeviation="18" flood-color="#000" flood-opacity="0.7"/></filter>
  <filter id="twinkle"><feGaussianBlur stdDeviation="2.5"/></filter>'''


def bold_cosmos(rnd, flat=False):
    out = (['  <rect x="0" y="0" width="1024" height="1024" fill="#17153F"/>'] if flat else  # one flat night colour
           ['  <rect x="0" y="0" width="1024" height="1024" fill="url(#spaceBold)"/>',
            '  <ellipse cx="780" cy="260" rx="380" ry="260" fill="url(#nebM)"/>',
            '  <ellipse cx="240" cy="860" rx="380" ry="220" fill="url(#nebB)"/>'])
    placed = []
    while len(placed) < 26:
        x, y = rnd.uniform(110, 914), rnd.uniform(110, 914)
        if all((x - a) ** 2 + (y - b) ** 2 > 90 ** 2 for a, b in placed):
            placed.append((x, y))
    for x, y in placed:
        r = rnd.choice([3, 4, 5, 6])
        out.append(f'  <circle cx="{x:.0f}" cy="{y:.0f}" r="{r * 2.2:.1f}" fill="#fff" fill-opacity="0.35" filter="url(#twinkle)"/>')
        out.append(f'  <circle cx="{x:.0f}" cy="{y:.0f}" r="{r}" fill="#fff"/>')
    for x, y, k in ((820, 180, 30), (200, 250, 24), (880, 700, 26), (560, 880, 22)):  # four-point sparkles
        out.append(f'  <path d="M{x} {y-k} Q{x} {y} {x+k} {y} Q{x} {y} {x} {y+k} Q{x} {y} {x-k} {y} Q{x} {y} {x} {y-k} Z" fill="#fff"/>')
        out.append(f'  <circle cx="{x}" cy="{y}" r="{k*0.6:.0f}" fill="#fff" fill-opacity="0.5" filter="url(#twinkle)"/>')
    return out


def cosmos(seed=7, stars=140, bold=False, flat=False):
    rnd = random.Random(seed)
    if bold:  # for small sizes: brighter sky, few big stars with sparkles, no sun
        return bold_cosmos(rnd, flat)
    out = ['  <rect x="0" y="0" width="1024" height="1024" fill="url(#space)"/>',
           '  <ellipse cx="760" cy="300" rx="420" ry="260" fill="url(#nebM)"/>',
           '  <ellipse cx="300" cy="820" rx="420" ry="240" fill="url(#nebB)"/>']
    for _ in range(stars):
        x, y = rnd.uniform(90, 934), rnd.uniform(90, 934)
        r, o = rnd.choice([0.9, 1.2, 1.6, 2.2, 3]), rnd.uniform(0.35, 1)
        out.append(f'  <circle cx="{x:.0f}" cy="{y:.0f}" r="{r}" fill="#fff" fill-opacity="{o:.2f}"/>')
    for x, y in ((850, 200), (640, 860), (900, 640)):
        out.append(f'  <circle cx="{x}" cy="{y}" r="7" fill="#fff" filter="url(#twinkle)"/><circle cx="{x}" cy="{y}" r="2.6" fill="#fff"/>')
    out.append('  <circle cx="150" cy="170" r="260" fill="url(#sun)"/>')
    return out


def mac_screen(w, h, grad, uid, bold=False, flat=False):
    """A macOS desktop drawn around (0,0): wallpaper, menu bar, two windows, a Dock, night side, rim light."""
    x, y, r = -w / 2, -h / 2, w * 0.075
    if bold:  # one big window reads better at small sizes
        windows = (f'      <rect x="{x + w*0.18:.1f}" y="{y + h*0.2:.1f}" width="{w*0.64:.1f}" height="{h*0.5:.1f}" rx="{w*0.035:.1f}" fill="#fff" fill-opacity="0.92"/>'
                   f'<rect x="{x + w*0.18:.1f}" y="{y + h*0.2:.1f}" width="{w*0.64:.1f}" height="{h*0.09:.1f}" fill="#000" fill-opacity="0.1"/>')
    else:
        windows = f'''      <rect x="{x + w*0.12:.1f}" y="{y + h*0.18:.1f}" width="{w*0.46:.1f}" height="{h*0.42:.1f}" rx="{w*0.025:.1f}" fill="#fff" fill-opacity="0.9"/>
      <rect x="{x + w*0.12:.1f}" y="{y + h*0.18:.1f}" width="{w*0.46:.1f}" height="{h*0.07:.1f}" fill="#000" fill-opacity="0.08"/>
      <rect x="{x + w*0.44:.1f}" y="{y + h*0.34:.1f}" width="{w*0.42:.1f}" height="{h*0.36:.1f}" rx="{w*0.025:.1f}" fill="#fff" fill-opacity="0.75"/>'''
    return f'''<clipPath id="k{uid}"><rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}"/></clipPath>
    <g filter="url(#cast)"><rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}" fill="url(#{grad})"/></g>
    <g clip-path="url(#k{uid})">
      <ellipse cx="{x + w*0.25:.1f}" cy="{y + h*1.02:.1f}" rx="{w*0.6:.1f}" ry="{h*0.42:.1f}" fill="#fff" fill-opacity="0.16"/>
      <rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h*0.07:.1f}" fill="#fff" fill-opacity="0.5"/>
{windows}
      <rect x="{x + w*0.27:.1f}" y="{y + h*0.83:.1f}" width="{w*0.46:.1f}" height="{h*0.1:.1f}" rx="{h*0.04:.1f}" fill="#fff" fill-opacity="0.45"/>
      <rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" fill="url(#night)" opacity="{0.25 if flat else 0.6 if bold else 1}"/>
    </g>
    <rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}" fill="none" stroke="url(#rimLight)" stroke-width="{max(3, w/(60 if bold else 110)):.1f}"/>'''


def parallel_row(name, tilt, n=11, ratio=0.7, w0=470, f=None, x0=340, y0=650, slope=0.62, stars=140, bold_sky=False, palette=None, backdrop=None):
    """Desktops in a row, big and close at the lower left, shrinking toward the upper right."""
    order = [4, 3, 5, 1, 0, 2, 4, 3, 5, 1, 0]  # wallpaper per desktop, front first
    if palette:  # recolour: sky top/bottom, two nebula tints, one wallpaper per desktop front first
        cd = COSMOS_DEFS
        for old, new in zip(("#2B1C78", "#0C0A30", "#D0307A", "#3A5BFF"), palette["sky"] + palette["neb"]):
            cd = cd.replace(old, new)
        defs = [cd, "\n".join(lg(f"w{i}", a, b) for i, (a, b) in enumerate(palette["worlds"]))]
        order = list(range(len(palette["worlds"])))
    else:
        defs = [COSMOS_DEFS, world_grads("w")]
    body = cosmos(stars=stars, bold=bold_sky)
    if backdrop:  # (defs, svg) drawn between the sky and the desktops
        defs.append(backdrop[0]); body.append(backdrop[1])
    scales, s = [], 1.0
    for _ in range(n):
        scales.append(s); s *= ratio
    f = f or (0.36 if tilt else 0.42)
    xs, x = [], x0
    for i, sc in enumerate(scales):
        xs.append(x)
        if i + 1 < len(scales):
            x += (w0 * sc / 2 + w0 * scales[i + 1] / 2) * f
    for i in reversed(range(len(scales))):
        sc, cx = scales[i], xs[i]
        cy = y0 - (cx - x0) * slope
        w, h = w0 * sc, w0 * sc * 0.64
        t = f"translate({cx:.1f} {cy:.1f})" + (" skewY(-14) scale(0.8 1)" if tilt else "")
        body.append(f'  <g transform="{t}">' + mac_screen(w, h, f"w{order[i]}", f"{name}{i}", bold=n < 8) + '</g>')
    icon(name, "\n".join(defs), "#05040F", "\n".join(body), sheen=False)


G3 = dict(tilt=False, n=6, ratio=0.6, w0=560, f=0.42, x0=425, y0=650, slope=0.8, bold_sky=True)
BLUE, GREEN, VIOLET, ORANGE, PINK, AMBER = WORLDS[4], WORLDS[3], WORLDS[5], WORLDS[1], WORLDS[0], WORLDS[2]
TEAL = ("#6FF0E0", "#14A3A0")
PALETTES = {  # name: sky (top, bottom), nebulae, wallpapers front first
    "1-kosmos": dict(sky=("#2B1C78", "#0C0A30"), neb=("#D0307A", "#3A5BFF"), worlds=[BLUE, GREEN, VIOLET, ORANGE, PINK, AMBER]),
    "2-zorza": dict(sky=("#0B4352", "#03141C"), neb=("#2EE6A8", "#3A7BFF"), worlds=[VIOLET, PINK, ORANGE, AMBER, PINK, VIOLET]),
    "3-zachod": dict(sky=("#6A1E73", "#1A0624"), neb=("#FF7A3D", "#FF3D7F"), worlds=[BLUE, TEAL, VIOLET, BLUE, TEAL, VIOLET]),
    "4-polnoc": dict(sky=("#13235E", "#050A1E"), neb=("#4D7CFF", "#7A4DFF"),
                     worlds=[("#8FE0FF", "#1E8BE0"), ("#7FB8FF", "#2A63D8"), ("#8F9BFF", "#3F48C8"),
                             ("#A08BFF", "#5236C0"), ("#B07BFF", "#6A2FB8"), ("#C07BFF", "#7A2AA8")]),
    "5-swit": dict(sky=("#FF8E6E", "#5A35C8"), neb=("#FFD36E", "#FF5FA0"), worlds=[BLUE, VIOLET, TEAL, BLUE, VIOLET, TEAL]),
    "6-grafit": dict(sky=("#30333E", "#0B0C10"), neb=("#6E7BFF", "#B44DFF"), worlds=[BLUE, GREEN, VIOLET, ORANGE, PINK, AMBER]),
}

# ---- Round 4: an expanding universe, its cross sections are desktops --------------
def funnel(name, tube, glow, rotate=0, worlds=None, x0=165, x1=720, cy0=560, cy1=520, r1=300, k=1.9):
    """A flared tube growing out of a bright point; slices along it are macOS desktops."""
    worlds = worlds or [WORLDS[i] for i in (5, 3, 1, 4)]
    defs = [COSMOS_DEFS, "\n".join(lg(f"w{i}", a, b) for i, (a, b) in enumerate(worlds)),
            f'''  <linearGradient id="tube" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0" stop-color="{tube[0]}" stop-opacity="0.9"/><stop offset="1" stop-color="{tube[1]}" stop-opacity="0.75"/></linearGradient>
  <linearGradient id="tubeEdge" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0" stop-color="#fff" stop-opacity="0.2"/><stop offset="1" stop-color="#fff" stop-opacity="0.8"/></linearGradient>
  <radialGradient id="bang" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#fff"/><stop offset="0.18" stop-color="{glow[0]}"/>
    <stop offset="0.45" stop-color="{glow[1]}" stop-opacity="0.45"/><stop offset="1" stop-color="{glow[1]}" stop-opacity="0"/></radialGradient>''']

    def at(t):
        return x0 + (x1 - x0) * t, cy0 + (cy1 - cy0) * t, 14 + (r1 - 14) * t ** k

    top = [at(i / 60) for i in range(61)]
    path = "M" + " L".join(f"{x:.1f},{y - r:.1f}" for x, y, r in top)
    xe, ye, re = top[-1]
    path += f" A {re*0.3:.1f} {re:.1f} 0 0 1 {xe:.1f},{ye + re:.1f}"
    path += " L" + " L".join(f"{x:.1f},{y + r:.1f}" for x, y, r in reversed(top)) + " Z"

    art = [f'  <path d="{path}" fill="url(#tube)"/>']
    for i in range(1, 14):  # faint rings around the tube
        x, y, r = at(i / 14)
        art.append(f'  <ellipse cx="{x:.1f}" cy="{y:.1f}" rx="{r*0.3:.1f}" ry="{r:.1f}" fill="none" stroke="#fff" stroke-opacity="0.16" stroke-width="2.5"/>')
    for j, t in enumerate((0.42, 0.7, 1.0)):
        x, y, r = at(t)
        h = 2 * r * 0.66
        # a desktop turned away from us: squeezed and sheared so its top edge slants into depth
        art.append(f'  <g transform="translate({x:.1f} {y:.1f}) skewY(-16) scale(0.42 1)">' + mac_screen(h * 1.6, h, f"w{j}", f"{name}{j}", bold=True) + '</g>')
    art.append(f'  <path d="{path}" fill="none" stroke="url(#tubeEdge)" stroke-width="4"/>')
    art.append(f'  <circle cx="{x0}" cy="{cy0}" r="120" fill="url(#bang)"/>')
    art.append(f'  <circle cx="{x0}" cy="{cy0}" r="16" fill="#fff"/>')
    g = f'  <g transform="rotate({rotate} 512 512)">' + "\n".join(art) + '</g>'
    icon(name, "\n".join(defs), "#05040F", "\n".join(cosmos(bold=True)) + "\n" + g, sheen=False)


def cone_toward_us(tube, glow, bang=(880, 270), mouth=(250, 790), r0=8, r1=400, k=1.35):
    """A cone from a bright point far away, widening toward the viewer: (defs, svg)."""
    import math
    (bx, by), (mx, my) = bang, mouth
    L = math.hypot(mx - bx, my - by)
    ux, uy = (mx - bx) / L, (my - by) / L
    nx, ny = -uy, ux

    def at(t):
        r = r0 + (r1 - r0) * t ** k
        return bx + ux * L * t, by + uy * L * t, r

    pts = [at(i / 60) for i in range(61)]
    edge = lambda sgn: [(x + sgn * nx * r, y + sgn * ny * r) for x, y, r in pts]
    path = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in edge(1))
    path += " L" + " L".join(f"{x:.1f},{y:.1f}" for x, y in reversed(edge(-1))) + " Z"
    ang = math.degrees(math.atan2(ny, nx))
    defs = f'''  <linearGradient id="cone" gradientUnits="userSpaceOnUse" x1="{bx}" y1="{by}" x2="{mx}" y2="{my}">
    <stop offset="0" stop-color="{tube[0]}" stop-opacity="0.95"/><stop offset="1" stop-color="{tube[1]}" stop-opacity="0.55"/></linearGradient>
  <radialGradient id="bang" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#fff"/><stop offset="0.18" stop-color="{glow[0]}"/>
    <stop offset="0.45" stop-color="{glow[1]}" stop-opacity="0.45"/><stop offset="1" stop-color="{glow[1]}" stop-opacity="0"/></radialGradient>'''
    svg = [f'  <path d="{path}" fill="url(#cone)"/>']
    for i in range(1, 12):  # rings across the cone, seen slightly from the side
        x, y, r = at((i / 12) ** 0.8)
        svg.append(f'  <ellipse cx="{x:.1f}" cy="{y:.1f}" rx="{r:.1f}" ry="{r*0.28:.1f}" transform="rotate({ang:.1f} {x:.1f} {y:.1f})" fill="none" stroke="#fff" stroke-opacity="0.18" stroke-width="2.5"/>')
    svg.append(f'  <path d="{path}" fill="none" stroke="#fff" stroke-opacity="0.55" stroke-width="4"/>')
    svg.append(f'  <circle cx="{bx}" cy="{by}" r="130" fill="url(#bang)"/><circle cx="{bx}" cy="{by}" r="16" fill="#fff"/>')
    return defs, "\n".join(svg)


# ---- Round 6: the cone seen from the side, desktops inside it facing us -----------
def cone_side(name, style, angle=0, xb=140, yb=530, D=790, a=0.36, k=1.0, c_h=1.2, aspect=1.5, gap=12, last_d=575, overlap=0.0, worlds=None, bang=True, front_w=None, ratio=None, flat=False, bend=0):
    """style "lines": two rays from the bang; "tube": a filled flaring tube with rings.
    Desktops stay upright and frontal; only their positions follow the (possibly rotated) cone."""
    import math
    R = a * D
    off = lambda d: bend * (max(d, 0) / D) ** 2  # axis rises toward the mouth, like a trumpet
    rad = lambda d: 10 + R * (max(d, 0) / D) ** k
    w_of = lambda d: aspect * c_h * rad(d)
    ds = [last_d]
    if ratio:  # desktop sizes step down by `ratio`, independent of the cone; each peeks out from behind the one before
        ws = [front_w * ratio ** i for i in range(6)]
        for i in range(5):
            ds.append(ds[-1] - (ws[i] + ws[i + 1]) / 2 * (1 - overlap))
        w_of = lambda d: ws[ds.index(d)]
    while not ratio:  # place desktops from the mouth back toward the bang, side by side
        d = ds[-1]
        prev = d * 0.5
        for _ in range(30):
            prev = d - (w_of(d) + w_of(prev)) / 2 * (1 - overlap) - gap
        if prev <= 0 or w_of(prev) < 26 or len(ds) >= 6:  # at most one desktop per wallpaper
            break
        ds.append(prev)
    ds.reverse()
    if ratio:
        ws.reverse()
        w_of = lambda d: ws[ds.index(d)]
    ca, sa = math.cos(math.radians(angle)), math.sin(math.radians(angle))
    rot = lambda x, y: (512 + (x - 512) * ca - (y - 512) * sa, 512 + (x - 512) * sa + (y - 512) * ca)
    bx, by = rot(xb, yb)
    ex, ey = rot(xb + D, yb + off(D))
    top = [rot(xb + D * i / 60, yb + off(D * i / 60) - rad(D * i / 60)) for i in range(61)]
    bot = [rot(xb + D * i / 60, yb + off(D * i / 60) + rad(D * i / 60)) for i in range(61)]
    defs = [COSMOS_DEFS, "\n".join(lg(f"w{i}", a_, b_) for i, (a_, b_) in enumerate((worlds or [WORLDS[2], WORLDS[0], WORLDS[1], WORLDS[3], WORLDS[5], WORLDS[4]])[-len(ds):])),
            f'''  <linearGradient id="cone" gradientUnits="userSpaceOnUse" x1="{bx:.0f}" y1="{by:.0f}" x2="{ex:.0f}" y2="{ey:.0f}">
    <stop offset="0" stop-color="#C79BFF" stop-opacity="0.95"/><stop offset="1" stop-color="#6A3CE0" stop-opacity="0.6"/></linearGradient>
  <linearGradient id="ray" gradientUnits="userSpaceOnUse" x1="{bx:.0f}" y1="{by:.0f}" x2="{ex:.0f}" y2="{ey:.0f}">
    <stop offset="0" stop-color="#fff" stop-opacity="0.95"/><stop offset="1" stop-color="#fff" stop-opacity="0.55"/></linearGradient>
  <radialGradient id="bang" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#fff"/><stop offset="0.18" stop-color="#FFD27A"/>
    <stop offset="0.45" stop-color="#FF7A3D" stop-opacity="0.45"/><stop offset="1" stop-color="#FF7A3D" stop-opacity="0"/></radialGradient>
  <filter id="soft"><feGaussianBlur stdDeviation="6"/></filter>''']
    poly = lambda pts: " L".join(f"{x:.1f},{y:.1f}" for x, y in pts)
    art = []
    if style == "glass":  # clear glass: barely tinted body, white rim and rings
        art.append(f'  <path d="M{poly(top)} L{poly(reversed(bot))} Z" fill="#fff" fill-opacity="0.07"/>')
        for d in ds + [D]:
            cx, cy = rot(xb + d, yb + off(d))
            art.append(f'  <ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{rad(d)*0.22:.1f}" ry="{rad(d):.1f}" transform="rotate({angle} {cx:.1f} {cy:.1f})" fill="none" stroke="#fff" stroke-opacity="0.22" stroke-width="3"/>')
        for pts in (top, bot):
            art.append(f'  <path d="M{poly(pts)}" fill="none" stroke="#fff" stroke-opacity="0.6" stroke-width="4"/>')
    elif style == "tube":
        art.append(f'  <path d="M{poly(top)} L{poly(reversed(bot))} Z" fill="url(#cone)"/>')
        for d in ds + [D]:  # side view of each cross section: a thin ellipse
            cx, cy = rot(xb + d, yb + off(d))
            art.append(f'  <ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{rad(d)*0.22:.1f}" ry="{rad(d):.1f}" transform="rotate({angle} {cx:.1f} {cy:.1f})" fill="#fff" fill-opacity="0.07" stroke="#fff" stroke-opacity="0.35" stroke-width="3"/>')
        art.append(f'  <path d="M{poly(top)}" fill="none" stroke="url(#ray)" stroke-width="4"/>')
        art.append(f'  <path d="M{poly(bot)}" fill="none" stroke="url(#ray)" stroke-width="4"/>')
    else:
        art.append(f'  <path d="M{poly(top)} L{poly(reversed(bot))} Z" fill="#B07BFF" fill-opacity="0.16"/>')
        for pts in (top, bot):
            art.append(f'  <path d="M{poly(pts)}" fill="none" stroke="#C79BFF" stroke-width="18" stroke-opacity="0.5" filter="url(#soft)"/>')
            art.append(f'  <path d="M{poly(pts)}" fill="none" stroke="url(#ray)" stroke-width="7" stroke-linecap="round"/>')
    if bang:
        art.append(f'  <circle cx="{bx:.1f}" cy="{by:.1f}" r="125" fill="url(#bang)"/><circle cx="{bx:.1f}" cy="{by:.1f}" r="16" fill="#fff"/>')
    for i, d in enumerate(ds):
        cx, cy = rot(xb + d, yb + off(d))
        h = w_of(d) / aspect
        art.append(f'  <g transform="translate({cx:.1f} {cy:.1f})">' + mac_screen(aspect * h, h, f"w{i}", f"{name}{i}", bold=True, flat=flat) + '</g>')
    icon(name, "\n".join(defs), "#05040F", "\n".join(cosmos(bold=True, flat=flat)) + "\n" + "\n".join(art), sheen=False)


if __name__ == "__main__":
    parallel_row("G-parallel", **G3)
    for name, pal in PALETTES.items():
        parallel_row(f"G3-{name}", palette=pal, **G3)
    parallel_row("H-parallel-tilt", tilt=True)
    CONE = dict(G3, w0=430, x0=440, y0=620, f=0.45, slope=0.82)
    parallel_row("L-cone-violet", backdrop=cone_toward_us(("#B07BFF", "#7A4DFF"), ("#FFD27A", "#FF7A3D")), **CONE)
    parallel_row("M-cone-cyan", backdrop=cone_toward_us(("#5FE0F0", "#1E8BE0"), ("#BFF6FF", "#3AC8FF")), **CONE)
    funnel("I-funnel-violet", tube=("#7A4DFF", "#B07BFF"), glow=("#FFD27A", "#FF7A3D"))
    funnel("J-funnel-cyan", tube=("#1E8BE0", "#5FE0F0"), glow=("#BFF6FF", "#3AC8FF"), worlds=[WORLDS[i] for i in (5, 0, 1, 2)])
    funnel("K-funnel-diagonal", tube=("#7A4DFF", "#B07BFF"), glow=("#FFD27A", "#FF7A3D"), rotate=-30, x0=190, x1=700, r1=250, cy0=600, cy1=560)
    cone_side("N-side-rays", "lines", xb=150, last_d=530)
    cone_side("O-side-tube", "tube", k=1.5, a=0.4, last_d=545, xb=140)
    cone_side("P-side-diagonal", "tube", angle=-28, k=1.5, a=0.38, last_d=555, xb=125, yb=540)
    G3_WORLDS = [WORLDS[2], WORLDS[0], WORLDS[1], WORLDS[5], WORLDS[3], WORLDS[4]]  # small to big, as in G3-1
    cone_side("Q-tube-g3-row", "tube", k=1.5, a=0.5, c_h=1.35, last_d=500, xb=125, overlap=0.5, gap=0, worlds=G3_WORLDS)
    cone_side("Q-mirror", "tube", k=1.0, a=0.36, D=1000, last_d=674, angle=180, xb=-80, yb=494, overlap=0.45, front_w=470, ratio=0.62, bang=False, gap=0, worlds=G3_WORLDS)
    GLASS = dict(k=1.0, a=0.36, D=1000, last_d=674, angle=180, xb=-80, yb=494, overlap=0.45, front_w=470, ratio=0.62, bang=False, gap=0, flat=True)
    PALETTES_Q = {  # small to big, front desktop last
        "1-system": [("#C77DFF", "#B05CF0"), ("#FF6B8A", "#F2506F"), ("#FFB340", "#F59E1F"), ("#FFD84D", "#F5C72A"), ("#4CD98A", "#34C26F"), ("#4FB8FF", "#3A9EF0")],
        "2-szklo": [("#FFFFFF", "#E6E9F5")] * 5 + [("#FFFFFF", "#EEF1FA")],
        "3-cieple": [("#9B8CFF", "#8574F0"), ("#FF8FB3", "#F5739C"), ("#FFC58A", "#F5B06C"), ("#FFE08A", "#F5D06A"), ("#FF9C7A", "#F5835F"), ("#FF6F61", "#F25446")],
    }
    for nm, pal in PALETTES_Q.items():
        cone_side(f"Q-glass-{nm}", "glass", worlds=pal, **GLASS)
    Q_WORLDS = list(PALETTES_Q["1-system"])
    Q_WORLDS[3] = ("#FF5A52", "#F23B33")  # third desktop from the front: red
    cone_side("Q-curved", "glass", worlds=Q_WORLDS, **dict(GLASS, D=900, xb=80, last_d=514, ratio=0.63, overlap=0.42, bend=0, yb=512, a=0.3, k=0.6))
