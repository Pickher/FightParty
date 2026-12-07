"""Paint the uploaded Ghost on its original UV islands.

python tools/art/paint_ghost.py
blender -b -t 3 -P tools/art/paint_ghost.py -- sprite
"""
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "assets/models/ghost"


def finish(mesh, xyz, normal, albedo, orm, emission):
    x, y, z = xyz.T
    nx, ny, nz = normal.T
    # The operator stands slightly behind the GLB origin. The rifle leans toward
    # +Z; its magazine crosses the head in front view but does not touch it.
    side = x - .029
    lat = abs(side)
    grain = np.sin(280 * x + 83 * z) * np.sin(242 * y - 44 * x)
    albedo[:] = [51, 66, 80]
    orm[:] = [255, 188, 19]
    emission[:] = 0

    def coat(mask, rgb, rough, metallic, glow=None):
        albedo[mask] = rgb
        orm[mask, 1:] = [rough, metallic]
        emission[mask] = [0, 0, 0] if glow is None else glow

    # Stretch weave follows the undersuit and remains selectively visible at the
    # groin, elbows, knees and neck between harder painted panels.
    weave = 1. + .06 * grain + .035 * np.sin(158 * (x + y + z))
    albedo *= weave[:, None]
    rail = ([53, 65, 76], 138, 170)
    gasket = ([29, 42, 54], 185, 41)
    ceramic = ([175, 188, 193], 119, 113)
    rim = ([201, 213, 211], 99, 145)
    blue = ([46, 82, 134], 124, 129)
    blue_lit = ([71, 114, 160], 121, 125)
    steel = ([108, 128, 139], 113, 158)

    # Raised pectoral arcs meet above the flexible ribbed midriff.
    torso = (lat < .193) & (y > .69) & (y < 1.047) & (z > -.245)
    chest = torso & (y > .824 + .17 * lat) & (z > -.155)
    coat(chest, *ceramic)
    coat(chest & (nz < -.25), *steel)
    contour = y - (.842 + .29 * lat)
    coat(chest & (contour < .018), *gasket)
    coat(chest & (contour >= .018) & (contour < .03), *rim)
    inset = (lat < .112) & (abs(y - (.898 + .38 * lat)) < .018)
    coat(chest & inset, *blue)
    coat(torso & (y < .80) & (np.cos((y + .18 * lat) * 177) > .70), *rail)
    # Equipment belt and its clasp break up the silhouette at the hips.
    belt = (lat < .203) & (abs(y - (.676 + lat * .10)) < .035)
    coat(belt, *rail)
    coat(belt & (lat < .045) & (z > -.047), *rim)
    coat(belt & (lat < .029) & (z > -.044), *blue)

    # The raised right arm makes its shoulder higher than the lowered left.
    outer = np.where(side < 0, -.139, .187)
    shoulder = (((x - outer) / .098)**2 + ((z + .168) / .151)**2 < 1.40) & (y > .891) & (y < 1.041)
    coat(shoulder, *ceramic)
    pauldron_trim = y + .13 * (z + .18) - .095 * abs(x - outer)
    coat(shoulder & (pauldron_trim < .919), *rail)
    coat(shoulder & (pauldron_trim > .928) & (pauldron_trim < .968), *blue)
    coat(shoulder & (abs(pauldron_trim - .968) < .0045), *rim)
    bracer = (lat > .198) & (y > .546) & (y < .759) & (z < .025)
    coat(bracer, *steel)
    coat(bracer & (y > .593) & (abs(nx) > .16), *blue)
    coat(bracer & (abs(y - .706) < .012), *rim)
    # Mirrored greaves follow the actual diverging stance, not the world X axis.
    leg = x - np.where(side < 0, -.302 + .314 * y, .200 - .224 * y)
    shin = (y < .425) & (y > .124) & (abs(leg) < .135) & (z > -.255)
    coat(shin, *ceramic)
    coat(shin & ((nz < -.32) | (abs(leg) > .086)), *rail)
    coat(shin & (abs(leg) < .067 - .09 * y) & (z > -.13) & (nz > -.2), *blue)
    coat(shin & (abs(abs(leg) - (.066 - .09 * y)) < .006) & (z > -.126), *rim)
    boot = y < .128
    coat(boot, *rail)
    coat(boot & (y > .042) & (z > -.142), *steel)
    coat(boot & (y > .058) & (y < .076) & (nz > .24), *ceramic)
    thigh = (y > .448) & (y < .635) & (abs(leg) < .076) & (nz > .18)
    coat(thigh, *steel)
    coat(thigh & (abs(leg) < .048) & (y > .481), *blue)

    # The cloak pack has two dark structural rails, a removable central cover,
    # a narrow battery readout and crowned cooling louvres on the back.
    pack = (lat < .161) & (z < -.286) & (y > .67) & (y < 1.012)
    coat(pack, *rail)
    coat(pack & (lat < .103) & (y > .707), *steel)
    cover = pack & (lat < .081) & (y > .738) & (y < .969)
    coat(cover, *blue)
    coat(cover & (abs(side + .058) < .006), *rim)
    louvre = cover & (lat < .051) & (y > .785) & (y < .880)
    coat(louvre & (np.sin((y - .78) * 242) > 0.), *gasket)
    coat(cover & (abs(y - .919) < .006) & (lat < .036),
         [72, 180, 204], 80, 22, [13, 81, 111])

    # Anatomical face coordinates follow the turned brow, so the pair of
    # oculars encircle the visor without bleeding onto the rifle stock.
    lateral = .926 * (x - .030) + .377 * (z + .114)
    front = -.377 * (x - .030) + .926 * (z + .114)
    head = (y > 1.029) & (y < 1.25) & (lat < .102) & (z < -.001) & (z > -.217)
    coat(head, *gasket)
    helmet = head & (y > 1.129 + .10 * np.maximum(front, 0))
    coat(helmet, *ceramic)
    coat(helmet & (abs(lateral) < .042), *blue)
    coat(helmet & (abs(abs(lateral) - .045) < .005), *rim)
    coat(head & (front < -.038) & (y < 1.139), *rail)
    brow = 1.126 - .110 * abs(lateral)
    goggles = head & (front > .029) & (abs(y - brow) < .0235)
    coat(goggles, *rail)
    lens = ((abs(lateral) - .040) / .031)**2 + ((y - brow) / .0175)**2
    coat(goggles & (lens < 1.12), [23, 93, 137], 76, 94)
    coat(goggles & (lens < .74), [80, 201, 246], 66, 42, [48, 153, 224])
    coat(goggles & (lens < .34), [187, 244, 255], 55, 24, [149, 221, 252])
    respirator = head & (front > .034) & (y > 1.041) & (y < 1.091)
    coat(respirator, *steel)
    coat(respirator & (abs(lateral) < .038) & (np.cos((lateral + y * .16) * 384) > -.11), *gasket)

    # Section the solid rifle using its oblique barrel axis. Long graphite
    # surfaces separate it from the light suit; heat collars and witness marks
    # remain visible where the original mesh narrows and flares.
    weapon = (y > 1.236) | ((z > .117) & (y > 1.02))
    weapon |= (x > .136) & (y > 1.03) & (z > -.17)
    weapon |= (x > .239) & (y > .927) & (z > -.190) & (z < .042)
    coat(weapon, *rail)
    receiver = weapon & (y > 1.045) & (y < 1.366)
    coat(receiver & ((nx < -.2) | (nz > .35)), *steel)
    recess = receiver & (np.abs(y - (1.106 + .36 * (z + .13))) < .028)
    coat(recess, *gasket)
    coat(receiver & (z > .227) & (y < 1.218), *blue)
    barrel = weapon & (y > 1.374)
    coat(barrel, *gasket)
    coat(barrel & ((y < 1.404) | ((y > 1.574) & (y < 1.79))), *steel)
    collar = barrel & ((abs(y - 1.571) < .011) | (abs(y - 1.80) < .012))
    coat(collar, *blue_lit)
    coat(barrel & (y > 1.854), *rail)
    witness = receiver & (y > 1.22) & (y < 1.232) & (z > .048) & (z < .12)
    coat(witness, [214, 160, 87], 131, 109)
    # Very small machining contrast inside hard surfaces. Painted boundaries,
    # optic whites, and terrain-distance colors remain dominant in mip levels.
    variation = 1. + .018 * grain + .024 * np.sin(18. * x + 22. * y + 31. * z)
    albedo[:] = np.clip(albedo * variation[:, None], 0, 255)


def sprite():
    # Keep the uploaded rifle's raised silhouette readable against the body.
    import bpy
    sys.path.insert(0, str(ROOT / "tools/art/recruit_portraits"))
    from studio import render
    out = ROOT / "assets/units/ghost"
    out.mkdir(exist_ok=True, parents=True)
    def load():
        bpy.ops.import_scene.gltf(filepath=str(MODELS / "ghost_display.glb"))
    render("idle", load, (-.74, -.85, 1.49), out)


if __name__ == "__main__":
    if "--" in sys.argv and "sprite" in sys.argv[sys.argv.index("--") + 1:]:
        sprite()
    else:
        from unit_texture_uv import bake_surface
        bake_surface(MODELS / "ghost.glb", MODELS / "ghost_display.glb", finish, size=1024)
