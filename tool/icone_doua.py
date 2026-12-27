"""Génère assets/fonts/GdcIcons.ttf : icône « mains levées » (catégorie Dou^a).

Usage : python3 tool/icone_doua.py   (pip install fonttools)
Dessin sur une grille 24x24 (y vers le bas), main droite puis miroir.
"""
import math
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

U = 1000 / 24  # unités par case
ASC = 1000


def capsule(x1, y1, x2, y2, r, n=12):
    """Bâton arrondi de (x1,y1) à (x2,y2)."""
    a = math.atan2(y2 - y1, x2 - x1)
    pts = []
    for cx, cy, start in ((x2, y2, a - math.pi / 2), (x1, y1, a + math.pi / 2)):
        for i in range(n + 1):
            t = start + math.pi * i / n
            pts.append((cx + r * math.cos(t), cy + r * math.sin(t)))
    return pts


def rounded(pts, r=0.9, n=6):
    """Polygone aux coins arrondis."""
    out = []
    for i, p in enumerate(pts):
        a, b = pts[i - 1], pts[(i + 1) % len(pts)]
        da = math.dist(p, a); db = math.dist(p, b)
        k = min(r, da / 2, db / 2)
        p1 = (p[0] + (a[0] - p[0]) * k / da, p[1] + (a[1] - p[1]) * k / da)
        p2 = (p[0] + (b[0] - p[0]) * k / db, p[1] + (b[1] - p[1]) * k / db)
        for j in range(n + 1):
            t = j / n
            out.append(((1 - t) ** 2 * p1[0] + 2 * t * (1 - t) * p[0] + t * t * p2[0],
                        (1 - t) ** 2 * p1[1] + 2 * t * (1 - t) * p[1] + t * t * p2[1]))
    return out


# Main droite (paume vers nous) : auriculaire au centre, pouce à l'extérieur.
R = 0.86
hand = [
    capsule(13.35, 13, 13.15, 7.6, R),   # auriculaire
    capsule(15.25, 13, 15.25, 4.9, R),   # annulaire
    capsule(17.15, 13, 17.35, 4.1, R),   # majeur
    capsule(19.0, 13, 19.45, 5.4, R),    # index
    capsule(19.0, 17.6, 21.8, 11.9, 0.95),  # pouce
    rounded([(12.45, 11.5), (19.85, 11.5), (20.3, 15.8), (19.2, 18.6), (18.1, 19.8), (18.1, 22.5),
             (13.3, 22.5), (13.3, 19.8), (12.6, 18.2), (12.45, 16.5)], r=1.2),  # paume + poignet
]
contours = hand + [[(24 - x, y) for x, y in c] for c in hand]


def area(c):
    return sum(c[i - 1][0] * c[i][1] - c[i][0] * c[i - 1][1] for i in range(len(c))) / 2


pen = TTGlyphPen(None)
for c in contours:
    pts = [(round(x * U), round(ASC - 80 - y * U)) for x, y in c]  # y vers le haut
    if area(pts) > 0:  # TrueType : contours extérieurs dans le sens horaire
        pts.reverse()
    pen.moveTo(pts[0])
    for p in pts[1:]:
        pen.lineTo(p)
    pen.closePath()

fb = FontBuilder(1000, isTTF=True)
fb.setupGlyphOrder([".notdef", "doua"])
fb.setupCharacterMap({0xE001: "doua"})
fb.setupGlyf({".notdef": TTGlyphPen(None).glyph(), "doua": pen.glyph()})
fb.setupHorizontalMetrics({".notdef": (1000, 0), "doua": (1000, 0)})
fb.setupHorizontalHeader(ascent=ASC - 80, descent=-80)
fb.setupNameTable({"familyName": "GdcIcons", "styleName": "Regular"})
fb.setupOS2(sTypoAscender=ASC - 80, sTypoDescender=-80, usWinAscent=ASC - 80, usWinDescent=80)
fb.setupPost()
fb.save("assets/fonts/GdcIcons.ttf")
print("assets/fonts/GdcIcons.ttf")
