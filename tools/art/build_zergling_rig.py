"""Bind the uploaded zergling in its asymmetric +Z stance."""
import numpy as np
from rigid_glb import labels
from swarm_skin import build


def ramp(x, start, end):
    t = np.clip((x - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def wings(x, y, z):
    # The upper pair fold together above the abdomen, offset to the left
    # of the spine. Smaller lateral membranes sit beneath the main pair.
    offset = x + .038
    upper = ramp(-z, .025, .155) * ramp(y, .558, .595) * ramp(abs(offset), .16, .132)
    lower = ramp(-z, .086, .188) * ramp(y, .432, .482) * ramp(abs(offset), .114, .18)
    return upper, lower


def plates(xyz):
    """Fracture the mesh at the wing roots, legs, scythes, neck and tail."""
    x, y, z = xyz.T
    upper, lower = wings(x, y, z)
    right = (x > 0).astype(int)
    offset = (x > -.038).astype(int)
    scythe = (y > .566) & (z > .208) & ((abs(x) > .114) | (z > .435))
    tip = (y + z > np.where(right, 1.235, 1.108)).astype(int)
    fore = (z > np.where(right, .118, .048)).astype(int)
    # Two rows of thoracic plates remain after separating the appendages.
    return np.select([upper > .5, lower > .5, scythe, (z < -.227) & (x > 0),
                      z > .415, y < .326],
                     [offset, 2 + offset, 4 + 2 * tip + right,
                      np.where(z < -.525, 8, 9), np.where(y > .417, 10, 11),
                      12 + 2 * fore + right],
                     default=16 + 2 * (z > .06) + right)


def bind(rig, xyz):
    # Weld UV seams for island detection and weight diffusion only. Each
    # raised claw is a separate island which overlaps the thorax at its base.
    points, lookup = np.unique(xyz.round(5), axis=0, return_inverse=True)
    lookup = lookup.ravel()
    faces = lookup[rig.triangles].reshape(-1, 3)
    a, b = faces.ravel(), faces[:, (1, 2, 0)].ravel()
    island = labels(points, np.column_stack((a, b)))
    x, y, z = points.T
    free = np.ones_like(y)
    parts = {}

    def take(mask):
        weight = free * mask
        free[:] -= weight
        return weight

    for prefix, tip, shoulder, elbow in [
        ("L", y.argmax(), (-.160, .58, .245), (-.213, .78, .277)),
        ("R", z.argmax(), ( .138, .57, .322), ( .168, .75, .462)),
    ]:
        blade = take(island == island[tip])
        hinge = ramp(y - elbow[1] + z - elbow[2], -.07, .07)
        parts[prefix + "Scythe"] = ("Thorax", shoulder, blade * (1 - hinge))
        parts[prefix + "Hook"] = (prefix + "Scythe", elbow, blade * hinge)

    tail = take(ramp(-z, .12, .33) * ramp(x, -.03, .04) * ramp(y, .51, .43))
    barb = ramp(-z, .39, .62)
    parts["Tail"] = ("Thorax", (.095, .425, -.17), tail * (1 - barb))
    parts["Barb"] = ("Tail", (.326, .26, -.526), tail * barb)
    upper, lower = wings(x, y, z)
    for prefix, sign in [("L", -1), ("R", 1)]:
        side = (x + .038) * sign > 0
        wing = take(upper * side)
        tip = ramp(-z, .26, .58)
        parts[prefix + "Wing"] = ("Thorax", (sign*.112-.038, .666, -.077), wing * (1-tip))
        parts[prefix + "Tip"] = (prefix + "Wing", (sign*.09-.038, .77, -.414), wing * tip)
        parts[prefix + "Fan"] = ("Thorax", (sign*.19-.026, .567, -.123), take(lower * side))
    head = take(ramp(z, .31, .438) * ramp(abs(x), .237, .14) * ramp(y, .232, .32))
    # The tusks sweep upward beyond the teeth. Keep their tips on the
    # mandible while pinning the short upper teeth to the skull.
    lip = .397 + .083 * ramp(abs(x), .049, .089)
    tusk = ramp(z, .603, .621) * ramp(y, .48, .46)
    jaw = np.maximum(ramp(y, lip+.012, lip-.013), tusk) * ramp(z, .419, .482)
    # The scan's mouth is sealed. Recess a narrow strip along the bite
    # seam to form an interior rather than elongating the front teeth.
    seam = .396 + .025 * ramp(abs(x), .012, .071)
    throat = ramp(abs(y-seam), .023, .007) * ramp(z, .476, .546) * ramp(z, .625, .611)
    throat *= ramp(abs(x), .086, .062)
    throat *= head
    head -= throat
    parts["Skull"] = ("Thorax", (0, .47, .346), head * (1 - jaw))
    parts["Gullet"] = ("Skull", (0, .405, .54), throat)
    parts["Jaw"] = ("Skull", (0, .418, .445), head * jaw)

    # Front feet are narrow spurs, the rear hooves much larger. The right
    # hind leg in the scan is already mid-stride, nearly under the belly.
    for name, hip, knee in [
        ("LFore", (-.179, .345, .125), (-.192, .211, .346)),
        ("RFore", ( .186, .344, .154), ( .145, .225, .364)),
        ("LHind", (-.170, .383,-.023), (-.205, .278,-.235)),
        ("RHind", ( .165, .391, .102), ( .134, .311,-.102)),
    ]:
        side = np.sign(hip[0])
        fore = name.endswith("Fore")
        cut = .044 if side < 0 else .113 + .58 * np.maximum(.22 - y, 0)
        half = ramp(z - cut, -.025, .025)
        side_mask = ramp(x * side, .04, .135) + ramp(y, .30, .17) * (
            ramp(x * side, .0, .03) - ramp(x * side, .04, .135))
        leg = take(side_mask * (half if fore else 1 - half) * ramp(y, hip[1]+.042, hip[1]-.064))
        bend = ramp(y - knee[1] + (-.65 if fore else .52) * (z - knee[2]), .061, -.06)
        parts[name + "Hip"] = ("Thorax", hip, leg * (1 - bend))
        shin = leg * bend
        if not fore:
            ankle = (-.196, .118, -.274) if side < 0 else (.139, .133, -.008)
            hoof = shin * ramp(y, ankle[1]+.032, ankle[1]-.042)
            shin = shin - hoof
        parts[name + "Knee"] = (name + "Hip", knee, shin)
        if not fore:
            parts[name + "Hoof"] = (name + "Knee", ankle, hoof)

    joints = {"Thorax": (None, (0, .47, .045), free), **parts}
    # Smooth along the mesh rather than across nearby folds or other limbs.
    degree = np.maximum(np.bincount(a, minlength=len(points)), 1)
    for key, (parent, pivot, weight) in joints.items():
        for _ in range(2):
            weight = .68 * weight + .32 * np.bincount(a, weight[b], minlength=len(points)) / degree
        rig.bone(key, parent, pivot, weight[lookup])


if __name__ == "__main__":
    build("zergling", bind, plates)
