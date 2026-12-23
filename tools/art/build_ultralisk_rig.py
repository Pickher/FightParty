"""Skin the uploaded Ultralisk in scan coordinates. +Z faces the target."""
import numpy as np

from rigid_glb import labels
from swarm_skin import build


def ramp(a, b, v):
    t = np.clip((v-a)/(b-a), 0, 1)
    return t*t*(3-2*t)


def bind(rig, xyz):
    # Weld for diffusion only. The source UV islands are retained by build().
    pts, inv = np.unique(xyz.round(5), axis=0, return_inverse=True)
    inv = inv.ravel()
    x, y, z = pts.T
    tri = inv[rig.triangles]
    a = tri.ravel()
    b = tri[:, [1, 2, 0]].ravel()
    degree = np.maximum(1, np.bincount(a))

    def blur(w, steps=3):
        for _ in range(steps):
            w = .52*w+.48*np.bincount(a, w[b])/degree
        return w

    # Separate the blades from the tips of the forefeet, which share
    # the same longitudinal range but lie on different surface patches.
    mask = (z > .085) & ((abs(x) > .222) | (z > .25)) & (y < .139)
    keep = mask[a] & mask[b]
    islands = labels(pts, np.column_stack((a[keep], b[keep])))
    tips = np.unique(islands[z > .91])
    assert len(tips) == 2
    sword = blur(np.isin(islands, tips)*ramp(.078, .253, z), 2)
    fore = blur(ramp(.108, .224, abs(x))*ramp(.05, -.21, y) *
                ramp(-.39, -.18, z)*ramp(.302, .132, z)*(1-sword))
    hind = blur(ramp(.1, .213, abs(x))*ramp(.03, -.315, y) *
                ramp(-.32, -.508, z))
    body = np.maximum(0., 1.-sword-fore-hind)
    neck = body*ramp(-.344, .091, z-.105*y)
    jaw = neck*ramp(.148, .32, z)*ramp(.169, -.02, y)
    tail = body*ramp(-.408, -.814, z)
    rig.bone("Thorax", None, (0, 0, -.27), (body-neck-tail)[inv])
    rig.bone("Haunch", "Thorax", (0, .05, -.44), tail[inv])
    rig.bone("Neck", "Thorax", (0, .072, -.13), (neck-jaw)[inv])
    rig.bone("Jaw", "Neck", (0, .064, .161), jaw[inv])
    for side, s in (("L", -1), ("R", 1)):
        on_side = x*s > 0
        rig.bone(side+"Blade", "Neck", (.329*s, -.119, .117), (sword*on_side)[inv])
        for limb, weights, hip, knee in (
            ("Fore", fore, (.258*s, -.072, -.074), (.309*s, -.279, -.135)),
            ("Hind", hind, (.25*s, -.09, -.601), (.324*s, -.304, -.522)),
        ):
            distal = ramp(-.195, -.375, y)
            part = side+limb
            rig.bone(part, "Thorax", hip, (on_side*weights*(1-distal))[inv])
            rig.bone(part+"Knee", part, knee, (on_side*weights*distal)[inv])


def plates(p):
    """Six heavy sections: paired blades, two flanks, crown and hindquarters."""
    x, y, z = p.T
    blade = (z > .173) & ((abs(x) > .18) | (z > .517) | ((z > .295) & (y < -.124)))
    flank = (abs(x) > .124) & (y < .016+.325*abs(x)) & (z < .202)
    return np.select([blade, z < -.435+.14*y, flank], [4+(x > 0), 1, 2+(x > 0)], 0)


if __name__ == "__main__":
    build("ultralisk", bind, plates)
