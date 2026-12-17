"""Skin the four walking legs, mouth hooks and expandable poison bladder."""
import numpy as np

from swarm_skin import build


def ramp(a, b, x):
    t = np.clip((x - a) / (b - a), 0., 1.)
    return t * t * (3. - 2. * t)


def regions(xyz):
    x, y, z = xyz.T
    a = np.abs(x)
    # Keep the low, folded arm joints clear of the much wider shell above.
    reach = a + .55 * np.maximum(.31 - y, 0.) - .34 * np.maximum(y - .4, 0.)
    fore = ramp(.243, .408, reach) * ramp(.111, .256, z)
    fore *= ramp(.256, .335, a) + ramp(.335, .256, a) * ramp(.53, .395, z)
    hind = ramp(.26, .427, reach) * ramp(.134, -.02, z)
    hind *= ramp(.303, .498, a - .47 * np.maximum(-z - .197, 0.) + .63 * np.maximum(z + .235, 0.))
    hind *= ramp(.538, .397, y)
    jaw = ramp(.467, .608, z) * ramp(.068, .148, a + .21 * ramp(.69, .795, z)) * ramp(.349, .286, a)
    jaw *= ramp(.489, .373, y) * ramp(.71, .821, z) + ramp(.39, .275, y) * ramp(.821, .71, z)
    return fore, hind, jaw * (1. - fore)


def bind(rig, xyz):
    x, y, z = xyz.T
    a = np.abs(x)
    fore, hind, jaw = regions(xyz)
    middle = np.maximum(1. - fore - hind - jaw, 0.)
    sac = ramp(-.117, -.479, z + .19 * (y - .52)) * middle
    head = ramp(.236, .515, z - .21 * (y - .46)) * middle
    rig.bone("Thorax", None, (0., .352, 0.), middle - sac - head)
    rig.bone("Bladder", "Thorax", (0., .496, -.47), sac)
    rig.bone("Head", "Thorax", (0., .384, .318), head)
    # The upload has the left foreleg drawn back and right foreleg extended.
    for name, sign, knee in (("L", -1, (-.517, .438, .436)), ("R", 1, (.545, .425, .618))):
        side = (x * sign > 0)
        rig.bone(name + "Hook", "Head", (.20 * sign, .298, .493), jaw * side)
        for kind, hip, joint, area, direction in (
            ("Fore", (.286 * sign, .287, .236), knee, fore, 1.),
            ("Hind", (.289 * sign, .288, -.036), (.553 * sign, .313, -.211), hind, -1.),
        ):
            limb = name + kind
            blend = ramp(-.137, .046, .84 * (a - abs(joint[0])) + .62 * direction * (z - joint[2])
                         - .36 * (y - joint[1]))
            rig.bone(limb + "Hip", "Thorax", hip, area * side * (1. - blend))
            rig.bone(limb + "Knee", limb + "Hip", joint, area * side * blend)


def plates(centers):
    """Fracture at the neck, mandibles, leg sockets and dorsal seams."""
    x, y, z = centers.T
    fore, hind, jaw = regions(centers)
    seam = z + .15 * (.46 - y) + .19 * np.abs(x)
    row = np.digitize(seam, [-.541, -.339, -.086, .282, .562])
    piece = np.select([fore > .5, hind > .5, jaw > .5], [6, 7, 8], default=row)
    return 2 * piece + (x > .0)


if __name__ == "__main__":
    build("baneling", bind, plates)
