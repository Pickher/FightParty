"""Skin FightParty's +Z-facing piercer scan. Rebuild with NumPy, SciPy and Pillow."""
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image

from build_vanguard_display import read_array
from rigid_glb import Rig, matrix

ROOT = Path(__file__).resolve().parents[2] / "assets/models/piercer"


def ramp(a, b, v):
    w = np.clip((v-a)/(b-a), 0, 1)
    return w*w*(3-2*w)


def bind(rig, xyz):
    x, y, z = xyz.T
    a = abs(x)
    weights = []

    def bone(label, parent, origin, influence):
        rig.node(label, parent, matrix(origin))
        weights.append(influence)

    # The spines on the face overlap the front walking legs in plan view.
    # First isolate the five load-bearing limbs under the armored hood.
    stern = ramp(.46, .608, -z) * ramp(.24, .146, a)
    sides = ramp(.30, .423, a) * ramp(.66, .53, y) * ramp(.22, .09, z)
    aft = ramp(.145, .295, -z)
    walking = sides * (1-aft)
    hind = sides * aft
    # Forward claws are asymmetric in this scan, including the shorter left tip.
    claw = (1-sides)*ramp(.165, .255, a)*ramp(.115, .222, z)*ramp(.742, .626, y)
    trunk = 1-stern-sides-claw
    head = trunk*ramp(-.105, .20, z+.33*(y-.46))
    jaws = head*ramp(.38, .545, z)*ramp(.486, .37, y)
    crown = (head-jaws)*ramp(.595, .775, y)
    horn = (head-jaws-crown)*ramp(.472, .64, z)*ramp(.22, .12, a)
    fins = crown*ramp(.142, .32, a)
    bone("Thorax", None, (0, .362, -.14), trunk-head)
    bone("Neck", "Thorax", (0, .423, .07), head-jaws-horn-crown)
    bone("Mandible", "Neck", (0, .415, .39), jaws)
    bone("Tusk", "Neck", (0, .50, .508), horn)
    bone("Crown", "Neck", (0, .645, .255), crown-fins)
    for name, sign in (("L", -1), ("R", 1)):
        part = (x*sign > 0)
        bone(name+"Fan", "Crown", (.17*sign, .775, .208), part*fins)
        tip = ramp(.33, .472, z)
        bone(name+"Rake", "Neck", (.216*sign, .536, .218), part*claw*(1-tip))
        bone(name+"Hook", name+"Rake", (.324*sign, .565, .429), part*claw*tip)

    def leg(name, hip, knee, mesh, u):
        shin = ramp(-.075, .084, u)
        bone(name+"Hip", "Thorax", hip, mesh*(1-shin))
        bone(name+"Knee", name+"Hip", knee, mesh*shin)

    for name, sign, dz, rear in (("L", -1, -.009, -.422), ("R", 1, .018, -.468)):
        part = (x*sign > 0)
        leg(name+"Fore", (.285*sign, .35, -.034), (.533*sign, .444, dz), part*walking, a-.531)
        leg(name+"Hind", (.226*sign, .343, -.294), (.437*sign, .447, rear),
            part*hind, (a-.444)*.84-(z-rear)*.54)
    leg("Keel", (0, .342, -.392), (0, .45, -.67), stern, -z-.67)
    values = np.column_stack(weights)
    assert np.allclose(values.sum(1), 1) and values.min() > -1e-5
    joints = np.argsort(-values, axis=1, kind="stable")[:, :4]
    values = np.maximum(0, np.take_along_axis(values, joints, axis=1))
    return joints.astype("u1"), (values/values.sum(axis=1, keepdims=True)).astype("<f4")


def build():
    data = (ROOT / "piercer.glb").read_bytes()
    length, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20+length])
    blob = data[28+length:]
    prim, = doc["meshes"][0]["primitives"]
    attrs = prim["attributes"]
    xyz = read_array(doc, blob, attrs["POSITION"])
    if xyz.shape != (7444, 3) or doc["accessors"][prim["indices"]]["count"] != 23658:
        raise ValueError("The piercer mesh changed. Recalibrate the limb pivots first.")
    rig = Rig([], "Piercer")
    joints, weights = bind(rig, xyz)
    # Copy the source geometry and UV islands verbatim. Reduce texture memory
    # in the playable variant while keeping all three material maps.
    first = min(i["bufferView"] for i in doc["images"])
    rig.views = doc["bufferViews"][:first]
    rig.blob.extend(blob[:doc["bufferViews"][first]["byteOffset"]])
    rig.accessors = doc["accessors"]
    for image in doc["images"]:
        view = doc["bufferViews"][image["bufferView"]]
        start = view["byteOffset"]
        out = BytesIO()
        with Image.open(BytesIO(blob[start:start+view["byteLength"]])) as source:
            source.convert("RGB").resize((1024, 1024), Image.Resampling.LANCZOS).save(
                out, "JPEG", quality=96, subsampling=0, optimize=True)
        image.update(name="piercer_"+image["name"], mimeType="image/jpeg", bufferView=rig.view(out.getvalue()))
    attrs["JOINTS_0"] = rig.accessor(joints, "VEC4", 5121, 34962)
    attrs["WEIGHTS_0"] = rig.accessor(weights, "VEC4", 5126, 34962)
    inverse = np.array([np.linalg.inv(m).T for m in rig.frames.values()], dtype="<f4")
    skin = {"name": "PiercerSkin", "skeleton": 0, "joints": list(range(len(rig.nodes))),
            "inverseBindMatrices": rig.accessor(inverse, "MAT4", 5126, None)}
    rig.nodes.append({"name":"Carapace", "mesh":0, "skin":0})
    doc.update(nodes=rig.nodes, skins=[skin], scenes=[{"nodes":[0, len(rig.nodes)-1]}],
               scene=0, accessors=rig.accessors, bufferViews=rig.views,
               buffers=[{"byteLength":len(rig.blob)}])
    meta = json.dumps(doc, separators=(",", ":")).encode()
    meta += b" " * (-len(meta) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28+len(meta)+len(rig.blob), len(meta), b"JSON")
    out = ROOT / "piercer_rig.glb"
    out.write_bytes(header + meta + struct.pack("<I4s", len(rig.blob), b"BIN\0") + rig.blob)
    print(f"{out.name}  {len(inverse)} bones  {out.stat().st_size:,} bytes")


if __name__ == "__main__":
    build()
