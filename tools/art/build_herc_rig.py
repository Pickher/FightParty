"""Bind the uploaded HERC. Keep the drill chuck rigid and spin only the cutter."""
import numpy as np

from swarm_skin import build


def ramp(lo, hi, v):
    t = np.clip((v-lo)/(hi-lo), 0., 1.)
    return t*t*(3.-2.*t)


def regions(xyz, triangles):
    x, y, z = xyz.T
    # The tips of both boot plates curl in behind the wrists. Grow arm
    # weights along the mesh from the armor, not across this narrow gap.
    # Weld UV seams for the flood but preserve the original output topology.
    points, weld = np.unique(np.round(xyz, 5), axis=0, return_inverse=True)
    weld = weld.reshape(-1)
    a, b, c = weld[triangles].T
    src = np.concatenate([a, b, b, c, c, a])
    dst = np.concatenate([b, a, c, b, a, c])
    size = len(points)
    xx, yy, zz = points.T
    dist = abs(xx)
    arms = (dist > .574) | ((zz > .16) & (xx < -.35))
    center = ((dist < .345) & (zz < .25)) | (yy < -.757) | (yy > .592)
    center |= (zz < -.45) & (dist < .648) & (yy > .24)
    arms &= ~center
    w = np.full(size, .5)
    w[arms] = 1.
    w[center] = 0.
    degree = np.bincount(src, minlength=size)
    for _ in range(64):
        w = np.bincount(src, weights=w[dst], minlength=size)/degree
        w[arms] = 1.
        w[center] = 0.
    upper = ramp(.10, .90, w[weld])
    drill = upper*(x < 0.)
    gun = upper*(x > 0.)
    torso = 1.-drill-gun
    legs = torso*ramp(-.14, -.34, y)
    return drill, gun, torso-legs, legs


def bind(rig, xyz):
    x, y, z = xyz.T
    drill, gun, torso, legs = regions(xyz, rig.triangles)
    chest = torso*ramp(-.20, -.025, y)
    head = chest*ramp(.02, .158, y)*ramp(.185, .094, abs(x))*ramp(-.197, -.089, z)
    rig.bone("Hips", None, (0, -.226, -.27), torso-chest)
    rig.bone("Chest", "Hips", (0, -.09, -.299), chest-head)
    rig.bone("Helm", "Chest", (0, .221, -.068), head)
    for side, s, depth in (("Right", -1., -.21), ("Left", 1., -.402)):
        limb = legs*(s*x > 0.)
        shin = limb*ramp(-.437, -.613, y)
        boot = shin*ramp(-.676, -.818, y)
        rig.bone(side+"Hip", "Hips", (.207*s, -.239, -.274), limb-shin)
        rig.bone(side+"Knee", side+"Hip", (.268*s, -.508, depth+.073), shin-boot)
        rig.bone(side+"Foot", side+"Knee", (.264*s, -.745, depth), boot)

    fore = drill*ramp(.191, -.062, y-.42*(z+.241))
    tip = fore*ramp(.484, .535, z-.36*(y+.485)+.18*(x+.528))
    rig.bone("DrillArm", "Chest", (-.412, .30, -.224), drill-fore)
    rig.bone("Chuck", "DrillArm", (-.609, .018, -.258), fore-tip)
    rig.bone("Bit", "Chuck", (-.523, -.487, .515), tip)
    fore = gun*ramp(.116, -.073, y)
    rig.bone("GunArm", "Chest", (.402, .285, -.222), gun-fore)
    rig.bone("Launcher", "GunArm", (.692, .003, -.217), fore)


def pieces(xyz):
    x, y, z = xyz.T
    drill = (-x > .48) | (z > .33)
    gun = x > .50
    legs = y < -.21
    return np.select([drill, gun, legs, z < -.44],
                     [10+(z > .22), 20+(y < .04), 30+(x > 0.), 40+(x > 0.)+2*(y > .5)],
                     50+(x > 0.)+2*(y > .2))


if __name__ == "__main__":
    build("herc", bind, pieces)
