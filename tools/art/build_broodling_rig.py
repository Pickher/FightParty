"""Bind the uploaded broodling in +Z, with its original triangles and UVs."""
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image

from build_vanguard_display import read_array
from rigid_glb import Rig, matrix

ROOT = Path(__file__).resolve().parents[2] / "assets/models/broodling"


def bind(rig, xyz):
    # Coincident UV seam vertices and the separate tail spikes share the
    # same lengthwise weights. Keep the original asymmetry of the forearms.
    x, y, z = xyz.T
    a = abs(x)
    channels = []

    def ramp(start, end, v):
        t = np.clip((v-start)/(end-start), 0, 1)
        return t*t*(3-2*t)

    def bone(name, parent, center, weight):
        rig.node(name, parent, matrix(center))
        channels.append(weight)

    # The hooked carapace overlaps the flexed forearms in plan view.
    # Below the shoulder use height to separate them, then follow the wrist
    # forward as it rises above the mandible.
    arm = ramp(.21, .29, a) * ramp(.58, .49, a) * ramp(-.04, .16, z)
    arm *= np.maximum(ramp(.37, .23, y), ramp(.20, .34, z))
    wing = (1-arm) * ramp(.245, .46, a) * ramp(-.255, -.10, z)
    trunk = 1-arm-wing
    tail = trunk*ramp(.105, .27, -z)
    head = trunk*ramp(.085, .305, z)
    jaw = head*ramp(.34, .44, z)*ramp(.084, .125, a)*ramp(.46, .385, y)
    bone("Thorax", None, (0, .31, .055), trunk-tail-head)
    bone("Head", "Thorax", (0, .397, .21), head-jaw)
    parent = "Thorax"
    for i, (yp, zp) in enumerate([(.249, .16), (.222, .35), (.216, .54), (.266, .72)]):
        following = tail*ramp(zp+.115, zp+.27, -z) if i < 3 else 0
        name = f"Tail{i}"
        bone(name, parent, (0, yp, -zp), tail-following)
        tail, parent = following, name

    for side, sign in [("L", -1), ("R", 1)]:
        mask = (x*sign > 0)
        tip = ramp(.59, .71, a)
        bone(side+"Wing", "Thorax", (sign*.314, .362, .105), mask*wing*(1-tip))
        bone(side+"Hook", side+"Wing", (sign*.668, .412, .06), mask*wing*tip)
        bone(side+"Jaw", "Head", (sign*.169, .346, .36), mask*jaw)
        elbow, wrist = ((.414,.16,.397), (.334,.304,.673)) if sign < 0 else ((.402,.098,.309), (.369,.251,.584))
        forearm = ramp(elbow[2]-.068, elbow[2]+.069, z)
        claw = ramp(wrist[2]-.06, wrist[2]+.045, z)
        bone(side+"Arm", "Thorax", (sign*.365, .292, .088), mask*arm*(1-forearm))
        bone(side+"Elbow", side+"Arm", (sign*elbow[0], *elbow[1:]), mask*arm*(forearm-claw))
        bone(side+"Claw", side+"Elbow", (sign*wrist[0], *wrist[1:]), mask*arm*claw)

    weights = np.column_stack(channels)
    joints = np.argsort(-weights, axis=1, kind="stable")[:, :4]
    selected = np.take_along_axis(weights, joints, axis=1)
    selected /= selected.sum(axis=1, keepdims=True)
    return joints.astype("u1"), selected.astype("<f4")


def fracture(xyz, triangles):
    # Keep the paired hooks, claws, head and sections of tail intact. Adjacent
    # plates share positions and skin weights but have different UV2 pivots.
    x, y, z = xyz[triangles].mean(axis=1).T
    a = abs(x)
    arm = (a > .265) & (a < .535) & (z > .105) & ((y < .285) | (z > .325))
    plate = np.select([z < -.55, z < -.22, arm & (z > .43), arm, a > .52,
                       a > .31, z > .24, z > .025], np.arange(8), default=8)
    plate = plate * 2 + ((x > 0) & (plate >= 2) & (plate != 6))
    keys = np.column_stack([triangles.ravel(), plate.repeat(3)])
    split, new_ids = np.unique(keys, axis=0, return_inverse=True)
    # Store horizontal pivots in [0, 1]. The live material only uses UV0.
    centers = np.zeros((18, 2))
    for i in np.unique(plate):
        centers[i] = xyz[triangles[plate == i]].mean(axis=(0, 1))[[0, 2]]
    uv2 = .5 + .5 * centers[split[:, 1]]
    return split[:, 0], new_ids.reshape(-1).astype("<u2"), uv2.astype("<f4")


def build():
    source = (ROOT / "broodling.glb").read_bytes()
    length, = struct.unpack_from("<I", source, 12)
    doc = json.loads(source[20:20+length])
    blob = source[28+length:]
    prim, = doc["meshes"][0]["primitives"]
    attrs = prim["attributes"]
    xyz = read_array(doc, blob, attrs["POSITION"])
    if xyz.shape != (6224, 3) or doc["accessors"][prim["indices"]]["count"] != 22170:
        raise ValueError("Broodling topology changed, recalibrate its joints")
    rig = Rig([], "Broodling")
    joints, weights = bind(rig, xyz)
    triangles = read_array(doc, blob, prim["indices"]).reshape(-1, 3)
    source_ids, indices, pivots = fracture(xyz, triangles)
    for name, accessor in attrs.items():
        data = read_array(doc, blob, accessor)[source_ids]
        attrs[name] = rig.accessor(data, doc["accessors"][accessor]["type"], 5126, 34962, name == "POSITION")
    attrs["TEXCOORD_1"] = rig.accessor(pivots, "VEC2", 5126, 34962)
    prim["indices"] = rig.accessor(indices, "SCALAR", 5123, 34963)
    # The only image is an already shaded scan. Share it across all summons.
    image, = doc["images"]
    view = doc["bufferViews"][image["bufferView"]]
    offset = view["byteOffset"]
    texture = BytesIO()
    with Image.open(BytesIO(blob[offset:offset+view["byteLength"]])) as atlas:
        atlas.thumbnail((1024, 1024), Image.Resampling.LANCZOS)
        atlas.save(texture, "JPEG", quality=93, subsampling=0, optimize=True)
    image.update(name="broodling_shell", mimeType="image/jpeg", bufferView=rig.view(texture.getvalue()))
    mat, = doc["materials"]
    mat["name"] = "BroodlingShell"
    mat["emissiveFactor"] = [.52, .52, .52]
    mat["pbrMetallicRoughness"].update(baseColorTexture=mat["emissiveTexture"],
        baseColorFactor=[.31, .31, .31, 1], roughnessFactor=.73)

    attrs["JOINTS_0"] = rig.accessor(joints[source_ids], "VEC4", 5121, 34962)
    attrs["WEIGHTS_0"] = rig.accessor(weights[source_ids], "VEC4", 5126, 34962)
    inverse = np.array([np.linalg.inv(m).T for m in rig.frames.values()], dtype="<f4")
    skin = {"name": "BroodlingSkin", "skeleton": 0, "joints": list(range(len(rig.nodes))),
            "inverseBindMatrices": rig.accessor(inverse, "MAT4", 5126, None)}
    rig.nodes.append({"name":"Carapace", "mesh":0, "skin":0})
    doc.update(nodes=rig.nodes, skins=[skin], scenes=[{"nodes":[0, len(rig.nodes)-1]}],
               scene=0, accessors=rig.accessors, bufferViews=rig.views,
               buffers=[{"byteLength":len(rig.blob)}])
    metadata = json.dumps(doc, separators=(",", ":")).encode()
    metadata += b" " * (-len(metadata) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28+len(metadata)+len(rig.blob), len(metadata), b"JSON")
    out = ROOT / "broodling_rig.glb"
    out.write_bytes(header + metadata + struct.pack("<I4s", len(rig.blob), b"BIN\0") + rig.blob)
    print(f"{out.name}  {len(inverse)} bones  {out.stat().st_size:,} bytes")


if __name__ == "__main__":
    build()
