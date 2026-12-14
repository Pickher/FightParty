"""Paint the tower's shared organic PBR atlas in the growth axes of its shells."""

from io import BytesIO

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates

# Base, middle and edge pigmentation. Each horizontal loop wraps a section
# of the model; the vertical coordinate runs from the root to the tip.
PIGMENTS = {
    "shell": ("251625", "613046", "bd725d"),
    "plate": ("1c1529", "452448", "9d4e65"),
    "horn": ("633333", "e5ae71", "ffefcf"),
    "web": ("211524", "75333c", "d57e5d"),
    "sinew": ("441429", "a33946", "cf7862"),
    "talon": ("28162d", "633749", "efac6e"),
    "shadow": ("100e1b", "352036", "5e3747"),
    "edge": ("572b35", "ae5b4e", "e1a46b"),
    "bile": ("254723", "89ca2c", "d6fa52"),
    "light": ("9a2c14", "ff862d", "ffdf73"),
    "pit": ("102217", "316425", "96cd28"),
    "sap": ("3b8c22", "b3ef2d", "faff9e"),
    "root": ("221425", "5a2236", "2f1f32"),
    "spine": ("722c36", "ebc18f", "ffedd1"),
    "groove": ("451929", "af4230", "fc973d"),
    "crown": ("21132f", "612950", "df8965"),
}
GRID = 4
SIZE = 256
BORDER = 9


def uv_for(name, uv):
    slot = tuple(PIGMENTS).index(name)
    offset = np.array([slot % GRID, slot // GRID])
    return (offset + (BORDER + uv * (SIZE - 2 * BORDER)) / SIZE) / GRID


def _paint(name, seed):
    rng = np.random.default_rng(seed)
    coords = np.clip((np.arange(SIZE) + 0.5 - BORDER) / (SIZE - 2 * BORDER), 0.0, 1.0)
    u, v = np.meshgrid(coords, coords)
    angle = (u - 0.5) * 2 * np.pi

    def noise(sx, sy):
        table = rng.normal(size=(sy, sx))
        return map_coordinates(table, [v * sy, u * sx], order=3, mode="grid-wrap")

    def wave(x):
        return 0.5 + 0.5 * np.sin(2 * np.pi * x)

    broad = noise(7, 5)
    grain = noise(48, 52)
    lines = noise(66, 7)
    pores = noise(162, 103)
    fleck = noise(19, 18)
    y = v + 0.014 * broad + 0.005 * fleck
    rough = 0.41
    pigment = np.clip(0.24 + 0.52 * v + 0.065 * broad + 0.025 * grain, 0, 1)
    lift = 0.1 * grain + 0.11 * fleck
    glow = 0
    if name in ("shell", "plate", "shadow", "edge", "talon", "crown"):
        # Concentric growth lines, dark scooped recesses and a rubbed outer lip.
        q = y + 0.135 * np.cos(angle * 2) + 0.05 * np.cos(angle * 4)
        bands = wave(7 * q) ** 8
        brush = np.maximum(0, lines) ** 2
        ridge = np.exp(-((np.sin(angle) * 7) ** 2))
        chips = np.clip(1.1 * noise(26, 11) - 0.50, 0, 1)
        tip = np.clip((y - 0.73) * 4.5, 0, 1)
        pigment = (
            0.31
            + 0.19 * v
            + 0.13 * broad
            + 0.052 * fleck
            + 0.028 * grain
            + 0.074 * ridge
            - 0.067 * bands
            + 0.055 * lines
            + 0.25 * tip
            + 0.15 * chips * tip
        )
        if name in ("plate", "shell", "crown"):
            pigment += 0.09 * np.cos(angle * 4) + 0.11 * wave(y * 1.5) - 0.26 * (1 - v) ** 6
        if name == "talon":
            pigment += 0.28 * tip**0.65
        lift = 0.8 * ridge - 0.24 * bands + 0.12 * lines + 0.11 * broad - 0.065 * brush
        rough = 0.32 + 0.055 * grain + 0.055 * fleck
        if name == "crown":
            # Copper chevrons either side of the purple dorsal keel.
            dist = np.abs(angle) / np.pi
            v_cut = y - 0.34 * dist
            chevron = np.exp(-((np.sin(4 * np.pi * v_cut) * 4) ** 2)) * (dist < 0.45)
            gold = np.exp(-(((dist - 0.175 - 0.091 * wave(3 * v_cut)) * 17) ** 2))
            pigment += 0.23 * gold + 0.14 * chevron - 0.07
            lift += 0.54 * gold - 0.34 * chevron
            glow = 0.32 * gold
        if name == "edge":
            pigment += 0.11
            glow = 0.18
    elif name in ("horn", "spine"):
        # Translucent keratin near the cutting edge. Narrower growth marks at the root.
        rings = wave(y * 19 + 0.052 * fleck + 0.08 * lines) ** 5
        pigment = 0.065 + 0.92 * np.power(v, 0.62) + 0.073 * lines + 0.05 * broad - 0.18 * rings * (1 - v)
        if name == "spine":
            pigment -= 0.25 * np.maximum(0, 1 - v * 1.72)
            pigment += 0.065 * np.cos(angle * 6)
        lift = 0.137 * lines + 0.04 * grain - 0.12 * rings
        rough = 0.34 + 0.033 * lines
    elif name in ("web", "root", "sinew", "groove"):
        strand = wave(u * 19 + v * 0.63 + broad * 0.065 + lines * 0.014)
        bands = wave(13 * y - 0.11 * np.cos(angle * 3))
        pigment = 0.38 + 0.12 * strand + 0.075 * lines + 0.055 * broad + 0.065 * grain + 0.03 * pores
        if name in ("root", "sinew"):
            pigment += 0.23 * bands - 0.19
        else:
            pigment += 0.15 * v - 0.115 * bands
        if name == "groove":
            glow = np.clip(0.6 * bands + 0.18, 0.0, 1.0) * 0.32
        rough = 0.37 + 0.056 * grain
        lift = 0.28 * strand + 0.22 * bands + 0.14 * lines
    else:
        # Branching capillaries over the glowing membrane. Distances wrap around the sac.
        x = u + 0.012 * broad + 0.002 * grain
        cells = []
        for i in range(10):
            for j in range(6):
                du = np.abs(x - (i + rng.random()) / 10)
                cells.append((np.minimum(du, 1 - du) * 1.65) ** 2 + (y - (j + rng.random()) / 6) ** 2)
        nearest = np.sqrt(np.partition(cells, 1, axis=0)[:2])
        veins = np.exp(-(((nearest[1] - nearest[0]) * 165) ** 2))
        pigment = 0.50 + 0.40 * v + 0.085 * broad + 0.05 * fleck + 0.035 * grain - 0.17 * veins
        glow = np.clip(0.18 + 0.42 * v + 0.09 * broad, 0.0, 1.0)
        if name == "bile":
            pigment -= 0.085 + 0.19 * veins
            glow *= 0.79
        elif name == "sap":
            glow = 0.90
        elif name == "light":
            glow = 0.86
        elif name == "pit":
            pigment = 0.026 + 0.482 * np.sin(np.pi * v) ** 6 + 0.064 * broad
            glow = 0
        rough = 0.24
        lift = 0.18 * veins + 0.08 * fleck

    def rgb(value):
        return np.frombuffer(bytes.fromhex(value), dtype=np.uint8).astype(float)

    lo, mid, hi = map(rgb, PIGMENTS[name])
    t = np.clip(pigment, 0, 1)[:, :, None] * 2
    paint = lo + (mid - lo) * np.minimum(t, 1) + (hi - mid) * np.maximum(0, t - 1)
    emit = paint * np.broadcast_to(glow, u.shape)[:, :, None]
    dy, dx = np.gradient(gaussian_filter(lift + 0.024 * pores, 0.8))
    # glTF v increases downwards. Normal green points toward decreasing v.
    n = np.stack((-dx * 1.65, dy * 1.65, np.ones_like(dx)), axis=-1)
    normal = 127.5 * (1 + n / np.linalg.norm(n, axis=-1, keepdims=True))
    orm = np.stack([np.ones_like(dx), np.broadcast_to(rough, dx.shape), np.zeros_like(dx)], axis=-1) * 255
    return tuple(np.clip(np.rint(t), 0, 255).astype(np.uint8) for t in (paint, normal, orm, emit))


def textures():
    tiles = [_paint(name, 51371 + i) for i, name in enumerate(PIGMENTS)]
    for j, name in enumerate(("Carapace", "Relief", "Finish", "Luminescence")):
        sheet = np.vstack([np.hstack([x[j] for x in tiles[i : i + GRID]]) for i in range(0, len(tiles), GRID)])
        im = Image.fromarray(sheet)
        stream = BytesIO()
        if j in (2, 3):
            im.resize((512, 512), Image.Resampling.LANCZOS).save(stream, "PNG", optimize=True)
            yield name, "image/png", stream.getvalue()
        else:
            im.save(stream, "JPEG", quality=94, subsampling=0, optimize=True)
            yield name, "image/jpeg", stream.getvalue()
