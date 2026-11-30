#!/usr/bin/env python3
"""Menu bar icon sketches: monochrome template images, 18x18 pt drawn on a 36x36 (@2x) grid.

Black on transparent; macOS tints template images for light and dark menu bars.
"""
from pathlib import Path

OUT = Path(__file__).parent
# convex cone, apex on the right, opening to the left (same shape as the app icon)
CONE = '<path d="M34 18 Q15 2.5 1.5 2.5 M34 18 Q15 33.5 1.5 33.5" fill="none" stroke="#000" stroke-width="2" stroke-linecap="round"/>'


def screen(x, y, w, h, r):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="#000"/>'


SKETCHES = {
    # cone with three desktops shrinking toward the apex
    "A-lejek": CONE + screen(3, 11.5, 13, 9, 2) + screen(18, 14, 7, 5, 1.3) + screen(26.5, 16.2, 3.6, 2.6, 0.8),
    # cone with one big desktop that has a window cut out of it
    "C-lejek-okno": CONE + '<mask id="w"><rect width="36" height="36" fill="#fff"/>'
                    '<rect x="6.5" y="14" width="10" height="5" rx="1" fill="#000"/></mask>'
                    + f'<g mask="url(#w)">{screen(3, 10.5, 17, 12, 2.5)}</g>',
}


def b_row():
    """B: three desktops side by side, big on the left; a 1.5 px gap is cut around each one in front."""
    back = [(26, 15, 8.5, 6, 1.4), (16.5, 12.5, 13, 9.5, 2)]
    front = (1.5, 10, 18.5, 14, 2.8)
    gap = 1.5
    m1 = (f'<mask id="m1"><rect width="36" height="36" fill="#fff"/>'
          f'<rect x="{back[1][0]-gap}" y="{back[1][1]-gap}" width="{back[1][2]+2*gap}" height="{back[1][3]+2*gap}" rx="{back[1][4]+gap}" fill="#000"/></mask>')
    m2 = (f'<mask id="m2"><rect width="36" height="36" fill="#fff"/>'
          f'<rect x="{front[0]-gap}" y="{front[1]-gap}" width="{front[2]+2*gap}" height="{front[3]+2*gap}" rx="{front[4]+gap}" fill="#000"/></mask>')
    return (m1 + m2 + f'<g mask="url(#m1)">{screen(*back[0])}</g>'
            + f'<g mask="url(#m2)">{screen(*back[1])}</g>' + screen(*front))


SKETCHES["B-rzad"] = b_row()

if __name__ == "__main__":
    for name, body in SKETCHES.items():
        (OUT / f"menubar-{name}.svg").write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 36 36">{body}</svg>\n')
