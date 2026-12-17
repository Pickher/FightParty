"""Bind the uploaded zergling in its asymmetric +Z stance."""
import numpy as np
from rigid_glb import labels
from swarm_skin import build


def ramp(x, start, end):
    t = np.clip((x - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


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
    parts["Crest"] = ("Thorax", (0, .635, .065),
                      take(ramp(y, .60, .71) * ramp(z, .17, -.13) * ramp(abs(x), .21, .14)))
    head = take(ramp(z, .31, .438) * ramp(abs(x), .237, .14) * ramp(y, .232, .32))
    jaw = ramp(y, .451, .389) * ramp(z, .413, .498)
    parts["Skull"] = ("Thorax", (0, .47, .346), head * (1 - jaw))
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
    build("zergling", bind)
