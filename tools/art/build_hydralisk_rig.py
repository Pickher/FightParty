"""Articulate the uploaded +Z-facing hydralisk, including its coiled tail."""
import numpy as np

from swarm_skin import build


def ramp(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def bind(rig, xyz):
    # Smooth weights along welded edges only. The right blade passes the
    # face at almost the same height as the fangs without being attached.
    points, ids = np.unique(xyz, axis=0, return_inverse=True)
    ids = ids.ravel()
    faces = ids[rig.triangles]
    a, b = faces.ravel(), faces[:, [1, 2, 0]].ravel()
    degree = np.maximum(np.bincount(a, minlength=len(points)), 1)
    x, y, z = points.T
    parts = {}
    left = x < 0
    reach = np.abs(x)
    inside = np.where(left, .242, .205) - .06*ramp(.31, .44, z)
    cutoff = .91 - .52*np.maximum(-z, 0)
    arms = ramp(inside, inside+.059, reach)*ramp(cutoff+.036, cutoff-.099, y)
    arms *= ramp(-.117, -.036, z)*ramp(.293, .405, y+z*.4)
    trunk = 1 - arms

    # The last raised tail spur is behind the waist. Split out this low
    # strip before binding the central spine from the ground upwards.
    tail = trunk*ramp(.154, -.021, z)*ramp(.476, .333, y)
    trunk -= tail
    abdomen = trunk*ramp(.194, .45, y)
    chest = abdomen*ramp(.393, .672, y)
    skull = chest*ramp(.824, 1.057, y+z*.32)
    skull = np.maximum(skull, chest*ramp(.188, .342, z))
    hood = skull*ramp(.942, 1.06, y)*ramp(.081, .182, np.abs(x+.04))
    jaw = (skull-hood)*ramp(.78, .674, y)*ramp(.295, .43, z)
    parts["Base"] = (None, (.02, .19, .126), trunk-abdomen)
    parts["Waist"] = ("Base", (.011, .317, .178), abdomen-chest)
    parts["Thorax"] = ("Waist", (.0, .59, .075), chest-skull)
    parts["Skull"] = ("Thorax", (-.026, .909, .042), skull-hood-jaw)
    parts["Jaw"] = ("Skull", (-.022, .731, .398), jaw)

    for name, s, shoulder, elbow, wrist in [
        ("L", -1, (-.284, .84, .031), (-.35, .475, .059), (-.38, .56, .431)),
        ("R",  1, (.229, .843, .025), (.373, .535, .170), (.298, .74, .452))
    ]:
        side = s*x > 0
        arm = arms*side
        bend = z-.59*(y-elbow[1])
        fore = arm*ramp(elbow[2]-.091, elbow[2]+.087, bend)
        blade = fore*ramp(.336, .478, z)
        parts[name+"Arm"] = ("Thorax", shoulder, arm-fore)
        parts[name+"Fore"] = (name+"Arm", elbow, fore-blade)
        parts[name+"Blade"] = (name+"Fore", wrist, blade)
        parts[name+"Hood"] = ("Skull", (-.04+s*.13, .982, .15), hood*side)

    parent = "Base"
    for i, center in enumerate([(.022, .165, .055), (.043, .164, -.113),
                                (.051, .217, -.313), (.01, .196, -.509),
                                (-.073, .138, -.679), (-.124, .081, -.812)]):
        rear = tail*ramp(center[2]-.043, center[2]-.252, z) if i < 5 else 0
        parts[f"Tail{i}"] = (parent, center, tail-rear)
        parent = f"Tail{i}"
        tail = rear
    for name, (parent, center, weights) in parts.items():
        for _ in range(2):
            weights = .68*weights + .32*np.bincount(a, weights[b], minlength=len(points))/degree
        rig.bone(name, parent, center, weights[ids])


if __name__ == "__main__":
    build("hydralisk", bind)
