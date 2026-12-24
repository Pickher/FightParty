"""Bind the four short legs, sickle guards, jaws and brood sac of locust.glb."""
import numpy as np
from scipy.spatial import cKDTree

from rigid_glb import labels
from swarm_skin import build


def ramp(x, start, end):
    t = np.clip((x - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def plates(xyz):
    x, y, z = xyz.T
    # Separate each sickle, the skull, the two cheeks and the back plates.
    side = (x > 0).astype(int)
    return np.select([(z > .37) & (abs(x) > .21), z > .39,
                      z < -.44, z < -.12, abs(x) > .22],
                     [side, 2, 3, 4 + side, 6 + side], default=8)


def bind(rig, xyz):
    # The scan is one connected surface. Share weights across UV seams and
    # diffuse along triangle edges so the forelegs can pass below the guards.
    points, lookup = np.unique(xyz.round(5), axis=0, return_inverse=True)
    lookup = lookup.ravel()
    faces = lookup[rig.triangles]
    a, b = faces.ravel(), faces[:, (1, 2, 0)].ravel()
    x, y, z = points.T
    free = np.ones_like(y)
    parts = {}

    def take(mask):
        w = free * mask
        free[:] -= w
        return w

    # Below the shells the right foreleg and its sickle are separated by
    # a clean gap. Transfer this boundary to the fused left knee by reflection.
    region = (x > .31) & (z > .065) & (y < .046)
    edge = region[a] & region[b]
    island = labels(points, np.column_stack((a[edge], b[edge])))
    fore = points[island == island[np.argmin(np.where(region, y, 1))]]
    guard = points[island == island[x.argmax()]]
    if len(fore) < 50 or len(guard) < 180:
        raise ValueError('Check the right foreleg and guard boundaries')
    reflected = np.column_stack((abs(x), y, z))
    near_leg = cKDTree(fore).query(reflected)[0]
    near_guard = cKDTree(guard).query(reflected)[0]
    claw = ramp(near_leg-near_guard, -.033, .035)
    for prefix, side in [('L', -1), ('R', 1)]:
        lateral = x * side
        cut = .294 - .167*ramp(z, .639, .85)
        claw_weight = take(claw * ramp(lateral, cut-.045, cut+.039)
                           * ramp(z, .047, .092) * ramp(y, .098, .018))
        parts[prefix + 'Sickle'] = ('Thorax', (.227*side, -.259, .406), claw_weight)
        for front in (True, False):
            if front:
                region = (z > .14) & (z < .41) & (y < -.134)
                hip, knee = (.28*side, -.241, .252), (.517*side, -.270, .287)
                zone = ramp(lateral, .275, .391)
                hinge = ramp(-y + lateral*.37, .391, .56)
            else:
                region = (z < .02) & (z > -.15 + y*.5) & (y < -.11)
                hip, knee = (.357*side, -.167, -.107), (.573*side, -.271, -.12)
                zone = ramp(lateral, .354, .444)
                hinge = ramp(-y + lateral*.38, .411, .591)
            leg = take(region * zone)
            name = prefix + ('Fore' if front else 'Hind')
            parts[name + 'Hip'] = ('Thorax', hip, leg*(1-hinge))
            parts[name + 'Knee'] = (name + 'Hip', knee, leg*hinge)

    head = take(ramp(z, .205, .446) * ramp(abs(x), .292, .237))
    jaw = ramp(-y - .18*z, .136, .226) * ramp(z, .42, .582)
    parts['Head'] = ('Thorax', (0, -.168, .301), head*(1-jaw))
    parts['Jaw'] = ('Head', (0, -.31, .466), head*jaw)
    parts['Sac'] = ('Thorax', (0, -.014, -.135), take(ramp(-z, .062, .361)))
    joints = {'Thorax': (None, (0, -.08, 0), free), **parts}
    degree = np.maximum(1, np.bincount(a, minlength=len(points)))
    for key, (parent, pivot, w) in joints.items():
        for _ in range(2):
            w = .63*w + .37*np.bincount(a, w[b], minlength=len(points))/degree
        rig.bone(key, parent, pivot, w[lookup])


if __name__ == '__main__':
    build('locust', bind, plates)
