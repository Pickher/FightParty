"""Separate the uploaded crescent ship and its textured storm sphere. Run with Python, Pillow, NumPy and SciPy."""
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image

from build_vanguard_display import read_array
from hellbat_mech_joints import split_joint
from liberator_forms import texture_coordinates
from rigid_glb import Rig, labels, matrix


DIR = Path(__file__).resolve().parents[2] / "assets/models/tempest"
# The scan faces +Z; all battle actors face +X at heading zero.
GAME_AXES = np.array([[0, 0, 1], [0, 1, 0], [-1, 0, 0]])


def split_shell(rig, source, uv, group, name, parent, pivot, material):
    faces, tags = group
    rig.node(name, parent, matrix(pivot))
    exterior = tags >= 0
    texcoords = np.zeros((len(faces), 3, 2), dtype=float)
    texcoords[exterior] = texture_coordinates(faces[exterior], tags[exterior], source, uv)
    normals = faces[:, :, 3:6]
    normals = normals / np.maximum(np.linalg.norm(normals, axis=2, keepdims=True), 1.e-12)
    streams = np.concatenate((faces[:, :, :3] - pivot, normals, texcoords), axis=2)
    primitives = []
    for mask, mat in ((exterior, material), (~exterior, 2)):
        if not np.any(mask):
            continue
        vertices, indices = np.unique(streams[mask].reshape(-1, 8).astype("<f4"), axis=0, return_inverse=True)
        attrs = {attr: rig.accessor(values, width, 5126, 34962, attr == "POSITION") for attr, width, values in (
            ("POSITION", "VEC3", vertices[:, :3]), ("NORMAL", "VEC3", vertices[:, 3:6]),
            ("TEXCOORD_0", "VEC2", vertices[:, 6:]))}
        primitives.append({"attributes": attrs, "material": mat,
                           "indices": rig.accessor(indices.ravel().astype("<u2"), "SCALAR", 5123, 34963)})
    mesh = rig.node(name + "Shell", name, matrix(pivot))
    rig.nodes[mesh]["mesh"] = len(rig.meshes)
    rig.meshes.append({"name": name + "Shell", "primitives": primitives})


def build():
    data = (DIR / "tempest.glb").read_bytes()
    size, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20+size])
    blob = data[28+size:]
    primitive, = doc["meshes"][0]["primitives"]
    attr = primitive["attributes"]
    pos = read_array(doc, blob, attr["POSITION"]) @ GAME_AXES.T
    normal = read_array(doc, blob, attr["NORMAL"]) @ GAME_AXES.T
    faces = read_array(doc, blob, primitive["indices"]).reshape(-1, 3)
    source = np.column_stack((pos, normal))[faces]
    uv = read_array(doc, blob, attr["TEXCOORD_0"])[faces]
    geo, index = np.unique(pos.round(5), axis=0, return_inverse=True)
    welded = index[faces]
    edges = np.column_stack((welded.ravel(), welded[:, [1, 2, 0]].ravel()))
    islands = labels(geo, edges)[welded[:, 0]]
    hull, orb, tether = np.argsort(-np.bincount(islands))
    if [np.count_nonzero(islands == i) for i in (hull, orb, tether)] != [5912, 1264, 40]:
        raise ValueError("Source topology changed; identify the sphere and the feed again")
    stream = lambda island: (source[islands == island], np.flatnonzero(islands == island))
    rig = Rig([], "Tempest")
    rig.node("TempestField", None, np.eye(4))
    hull_group = stream(hull)
    offcuts = []
    for side, sign in (("L", -1), ("R", 1)):
        # Partition on the gold collar behind each crescent and ahead of each engine.
        # The narrow centre keel stays continuous from the stern to the feed.
        lateral, hull_group = split_joint(*hull_group, [0, 0, sign*.092], [0, 0, sign])
        crescent, root = split_joint(*lateral, [.042, 0, 0], [1, 0, sign*.50])
        strut, engine = split_joint(*root, [-.275, 0, 0], [1, 0, sign*.06])
        offcuts.append(strut)
        split_shell(rig, source, uv, crescent, "Crescent"+side, "TempestField", [.004, .23, sign*.315], 0)
        split_shell(rig, source, uv, engine, "Drive"+side, "TempestField", [-.464, .18, sign*.225], 0)
        rig.node("DrivePort"+side, "Drive"+side, matrix([-.460, .333, sign*.251]))
        rig.node("KeelPort"+side, "Drive"+side, matrix([-.706, .275, sign*.124]))
    mid = tuple(np.concatenate(items) for items in zip(hull_group, *offcuts))
    split_shell(rig, source, uv, mid, "Hull", "TempestField", [-.158, .218, 0], 0)
    split_shell(rig, source, uv, stream(tether), "ChargeFeed", "Hull", [.057, .248, 0], 0)
    sphere = source[islands == orb, :, :3].reshape(-1, 3)
    center = (sphere.min(0) + sphere.max(0)) / 2
    rig.node("ChargeSocket", "Hull", matrix(center))
    split_shell(rig, source, uv, stream(orb), "ChargeOrb", "ChargeSocket", center, 1)

    # Convert the shaded scan to a lit hull with selective emission on the plasma
    # channels. Both materials retain the uploaded UVs and painted reflections.
    v = doc["bufferViews"][doc["images"][0]["bufferView"]]
    start = v.get("byteOffset", 0)
    image = Image.open(BytesIO(blob[start:start+v["byteLength"]])).convert("RGB")
    base = image.resize((1024, 1024), Image.Resampling.LANCZOS)
    rgb = np.asarray(base, dtype=float) / 255.
    r, g, b = rgb.transpose(2, 0, 1)
    light = np.clip((b-r+.06)*1.7, 0., 1.) * np.clip((b-.25)*1.6, 0., 1.)
    glow = Image.fromarray(np.uint8(np.round(rgb * light[:, :, None] * 255)))
    images = []
    for name, im in (("TempestInlay", base), ("TempestConduction", glow)):
        streamout = BytesIO()
        im.save(streamout, "JPEG", quality=94, subsampling=0)
        images.append({"name": name, "mimeType": "image/jpeg", "bufferView": rig.view(streamout.getvalue())})
    hull_mat = {"name": "Electrum and charged inlay",
                "pbrMetallicRoughness":{"baseColorTexture":{"index":0},"metallicFactor":.18,"roughnessFactor":.60},
                "emissiveTexture":{"index":1}, "emissiveFactor":[.30,.40,.58]}
    orb_mat = {"name": "Storm sphere", "pbrMetallicRoughness":{"baseColorTexture":{"index":0},
               "baseColorFactor":[.31,.74,1,1],"metallicFactor":0,"roughnessFactor":.38},
               "emissiveTexture":{"index":0},"emissiveFactor":[.12,.43,.68]}
    seal = {"name":"Exposed dark alloy", "pbrMetallicRoughness":{
        "baseColorFactor":[.095,.115,.142,1],"metallicFactor":.46,"roughnessFactor":.66},"doubleSided":True}
    doc.update(asset={"version":"2.0","generator":"FightParty Tempest field rig"}, scene=0,
        scenes=[{"name":"TempestFieldScene","nodes":[0]}], nodes=rig.nodes, meshes=rig.meshes,
        accessors=rig.accessors, bufferViews=rig.views, buffers=[{"byteLength":len(rig.blob)}], images=images,
        materials=[hull_mat, orb_mat, seal], textures=[{"source":0,"sampler":0},{"source":1,"sampler":0}])
    desc = json.dumps(doc, separators=(",", ":")).encode()
    desc += b" " * (-len(desc) % 4)
    rig.blob.extend(bytes(-len(rig.blob) % 4))
    (DIR/"tempest_rig.glb").write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28+len(desc)+len(rig.blob), len(desc), b"JSON")
        + desc + struct.pack("<I4s", len(rig.blob), b"BIN\0") + rig.blob)


if __name__ == "__main__":
    build()
