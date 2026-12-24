"""Skin the host's asymmetrical stance, six dorsal cysts and mandibles."""
import numpy as np

from swarm_skin import build

# The scan has one forelimb extended and the opposite one tucked in.
# Bind them in place, then centre the stride at playback.
LIMBS = [
    ("LFore", (-.193, -.205, .255), (-.366, -.011, .562)),
    ("RFore", (.183, -.205, .242), (.393, -.022, .467)),
    ("LHind", (-.321, -.126, -.308), (-.462, -.270, -.206)),
    ("RHind", (.344, -.148, -.373), (.520, -.283, -.270)),
]
CYSTS = [
    ("LPort", (-.235, .329, -.554), .136),
    ("RPort", (.324, .337, -.430), .136),
    ("LCyst", (-.210, .405, -.187), .082),
    ("RCyst", (.150, .419, -.094), .082),
    ("Crown", (.016, .475, -.332), .108),
    ("Tail", (.108, .272, -.734), .108),
]


def ramp(a, b, v):
    return np.clip((v-a)/(b-a), 0, 1)


def bind(rig, xyz):
    # Rejoin UV seams for diffusion so folded claws stay attached.
    points, inv = np.unique(xyz.round(5), axis=0, return_inverse=True)
    inv = inv.ravel()
    x, y, z = points.T
    tri = inv[rig.triangles]
    a, b = tri.ravel(), tri[:, [1, 2, 0]].ravel()
    degree = np.maximum(1, np.bincount(a))

    def smooth(weights, count=2):
        for _ in range(count):
            weights = .55*weights+.45*np.bincount(a, weights[b])/degree
        return weights

    legs = []
    for i, (name, hip, knee) in enumerate(LIMBS):
        side = x*np.sign(hip[0])
        if i < 2:
            toe = (y < -.30) & (z > .37)
            weight = ramp(.191, .351, z) * ramp(.131, .205, side)
            lower = np.maximum(toe, ramp(knee[2]-.065, knee[2]+.08, z))
            # The right armored glove folds back under its elbow.
            if i == 1:
                lower = np.maximum(lower, ramp(.282, .425, side))
        else:
            weight = ramp(-.105, -.275, y)*ramp(.33, .423, side)*ramp(.045, -.115, z)
            weight *= ramp(-.595, -.435, z)
            lower = ramp(-.22, -.34, y)
        legs.extend([(name, "Thorax", hip, weight*(1-lower)),
                     (name+"Knee", name, knee, weight*lower)])

    torso = 1-sum(part[3] for part in legs)
    hood = ramp(-.12, .16, y+.32*(.16-z))*ramp(.355, .115, z)*torso
    head = ramp(.05, .25, z)*(torso-hood)
    bones = [("Thorax", None, (.0, -.204, -.012), torso-hood-head),
             ("Head", "Thorax", (0, -.248, .113), head)]
    for sign, name in [(-1, "LJaw"), (1, "RJaw")]:
        jaw = head*ramp(.397, .474, z)*ramp(.025, .055, x*sign)
        head -= jaw
        bones.append((name, "Head", (sign*.058, -.239, .397), jaw))
    for name, point, r in CYSTS:
        dx, dy, dz = (points-point).T
        dist = np.hypot(dx, dz)/r
        # Keep a narrow flexible collar beneath each bulb.
        weight = hood*ramp(1.34, .80, dist)*ramp(-.041, .03, dy)
        hood -= weight
        # Parent is inserted before the cysts below.
        bones.append((name, "Mantle", point, weight))
    bones.insert(1, ("Mantle", "Thorax", (0, -.122, -.202), hood))
    for name, parent, pivot, weight in bones+legs:
        rig.bone(name, parent, pivot, smooth(weight, 1 if parent == "Mantle" else 2)[inv])


def plates(centers):
    x, y, z = centers.T
    groups = np.where(y > -.054, 1+(x > .08)+2*(z > -.344), 0)
    return np.where(z > .30, 5+(x > .0), groups)


if __name__ == "__main__":
    build("tunneler", bind, plates)
