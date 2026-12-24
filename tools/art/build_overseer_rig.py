"""Bind the original floating sensor, its curved claws and three trailing tendrils."""
import json
import struct

import numpy as np

from swarm_skin import MODELS, build


def ramp(lo, hi, x):
    a = np.clip((x-lo)/(hi-lo), 0., 1.)
    return a*a*(3.-2.*a)


def bind(rig, xyz):
    if rig.triangles.shape != (7980, 3):
        raise ValueError("Overseer scan changed. Recalibrate the asymmetric ventral claws.")
    # Diffuse each cut over connected triangles only, across welded UV seams.
    points, ids = np.unique(xyz, axis=0, return_inverse=True)
    ids = ids.ravel()
    f = ids[rig.triangles]
    a, b = f.ravel(), f[:, [1, 2, 0]].ravel()
    degree = np.maximum(1, np.bincount(a, minlength=len(points)))
    x, y, z = points.T
    w = abs(x)
    torso = np.ones(len(x))
    parts = []

    def take(amount):
        mask = torso * amount
        torso[:] -= mask
        return mask

    def bone(name, parent, pivot, mass):
        for _ in range(2):
            mass = .53*mass + .47*np.bincount(a, weights=mass[b], minlength=len(points))/degree
        parts.append((name, parent, pivot, mass[ids]))

    # The right talon curls across the centre line below the left feeler.
    claws = take(ramp(.04, .13, z)*ramp(.55, .46, z)*ramp(1.26, 1.01, y))
    whiskers = claws * ((w < .255) & (y > .73))
    claws -= whiskers
    fringe = take(ramp(1.37, 1.075, y)*ramp(.36, .47, w))
    rope = take(ramp(1.18, .94, y)*ramp(.08, -.03, z)*ramp(-.52, -.39, z+.63*np.maximum(.91-y, 0)))
    tail = take(ramp(-.08, -.48, z)*ramp(1.65, 1.45, y))
    brow = take(ramp(.424, .606, z)*ramp(1.56, 1.31, y))
    antenna = take(ramp(1.73, 1.79, y)*ramp(.19, .275, w))
    crest = take(ramp(-.11, -.39, z)*ramp(1.42, 1.62, y)*ramp(.12, .23, w))
    lens = take(ramp(.32, .574, w)*ramp(1.22, 1.53, y))
    crown = take(ramp(1.46, 1.69, y))
    bone("Abdomen", "Mantle", (0, 1.33, -.207), tail)
    bone("Head", "Mantle", (0, 1.33, .49), brow)
    bone("Crown", "Mantle", (0, 1.5, .07), crown)
    for side, sign in (("L", -1), ("R", 1)):
        s = (x < 0) if sign < 0 else (x >= 0)
        bone(side+"Eye", "Mantle", (sign*.39, 1.53, .08), lens*s)
        bone(side+"Aerial", "Mantle", (sign*.29, 1.72, .45), antenna*s)
        bone(side+"Spur", "Mantle", (sign*.256, 1.63, -.22), crest*s)
        bone(side+"Fin", "Mantle", (sign*.39, 1.26, -.13), fringe*s)
        bone(side+"Feeler", "Mantle", (sign*.19, 1.06, .354), whiskers*s)
        left = (x < -.188) | ((x < 0) & (y > .65))
        claw = claws * (left if sign < 0 else ~left)
        elbow = claw*ramp(.96, .68, y)
        wrist = elbow*ramp(.64, .421, y)
        bone(side+"Arm", "Mantle", (sign*.307, 1.127, .262), claw-elbow)
        bone(side+"Hook", side+"Arm", (-.46 if sign < 0 else .322, .795, .29), elbow-wrist)
        bone(side+"Tip", side+"Hook", (-.496 if sign < 0 else .227, .461, .327), wrist)

    for side, sign in (("L", -1), ("M", 0), ("R", 1)):
        chain = rope*((x*sign > .135) if sign else (w <= .135))
        mid = chain*ramp(.91, .515, y)
        tip = mid*ramp(.527, .23, y)
        bone(side+"Root", "Mantle", (.218*sign, 1.115, -.151 if sign else -.291), chain-mid)
        bone(side+"Stem", side+"Root", (.24*sign, .727, -.234 if sign else -.424), mid-tip)
        bone(side+"End", side+"Stem", (.27*sign, .36, -.373 if sign else -.52), tip)

    bone("Mantle", None, (0, 1.37, .0), torso)
    rig.bone(*parts.pop())
    for definition in parts:
        rig.bone(*definition)


def plates(centers):
    x, y, z = centers.T
    s = (x > 0).astype(int)
    group = np.where(z < -.27, 2, np.where(z > .302, 4, 0)) + s
    group = np.where(abs(x) > .462, 6+s, group)
    group = np.where((z > .47) & (y < 1.36), 8, group)
    group = np.where((z < .08) & (y < 1.08), 10 + (x > .13).astype(int) - (x < -.13).astype(int), group)
    group = np.where((z > .08) & (z < .5) & (y < 1.09), 12 + (x > -.188), group)
    group = np.where((y > 1.74) & (abs(x) > .215), 14+s, group)
    return group


def relight():
    # The source uses an emissive-only shaded scan. Reuse the same embedded
    # 1K atlas as diffuse pigment with low self-light, including in GLB viewers.
    out = MODELS / "overseer/overseer_rig.glb"
    data = out.read_bytes()
    length, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20+length])
    mat, = doc["materials"]
    mat["emissiveFactor"] = [.13, .13, .13]
    mat["pbrMetallicRoughness"].update(baseColorTexture=mat["emissiveTexture"],
        baseColorFactor=[.84, .84, .84, 1.], roughnessFactor=.59)
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    binary = data[20+length:]
    out.write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 20+len(text)+len(binary),
                                len(text), b"JSON") + text + binary)


if __name__ == "__main__":
    build("overseer", bind, plates)
    relight()
