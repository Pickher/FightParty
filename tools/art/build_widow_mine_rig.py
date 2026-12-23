"""Bind the uploaded four-legged mine. +Z is the front (red sensor)."""
import numpy as np

from swarm_skin import build


def band(low, high, value):
    t = np.clip((value - low) / (high - low), 0., 1.)
    return t*t*(3. - 2.*t)


def bind(rig, xyz):
    if len(rig.triangles) != 8000 or not np.allclose(np.ptp(xyz, axis=0), [1.911, 1.632, 1.799], atol=.006):
        raise ValueError("Widow mine scan changed. Recalibrate the four hip joints and launch tube.")
    x, y, z = xyz.T
    # The scan is one continuous surface. Do not let the upper tip of a
    # foot move the hull above it, or the central skid move with the legs.
    radius = np.hypot(x, z)
    foot = band(.69, .79, radius)
    limb = band(.15, .26, np.minimum(abs(x), abs(z))) * np.maximum(
        foot, band(-.14, -.32, y) * band(.34, .485, radius))
    fin = band(.414, .516, y) * band(.205, .26, abs(x)) * band(-.18, -.26, z)
    tube = band(.27, .409, y) * band(.326, .224, np.hypot(x, z+.056)) * (1.-fin)
    rig.bone("Hull", None, (0., 0., 0.), 1.-limb-fin-tube)
    rig.bone("Tube", "Hull", (0., .315, -.056), tube)
    for name, s in (("L", -1), ("R", 1)):
        rig.bone("Fin"+name, "Hull", (.32*s, .414, -.32), fin*(s*x > 0))
        for row, t in (("F", 1), ("B", -1)):
            part = limb*(s*x > 0)*(t*z > 0)
            hip = "Hip"+row+name
            rig.bone(hip, "Hull", (.248*s, -.344, .224*t), part*(1.-foot))
            rig.bone("Claw"+row+name, hip, (.542*s, -.427, .492*t), part*foot)


def plates(centers):
    x, y, z = centers.T
    corner = (x > 0).astype(int) + 2*(z > 0)
    legs = (np.hypot(x, z) > .69) | ((y < -.25) & (np.minimum(abs(x), abs(z)) > .22))
    return corner + np.where(legs, 0, np.where(y > .177, 4, 8))


if __name__ == "__main__":
    build("widow_mine", bind, plates)
