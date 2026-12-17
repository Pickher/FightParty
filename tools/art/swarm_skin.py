"""Bind the three uploaded insect meshes. Keep the scanned geometry and UVs."""
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image

from build_vanguard_display import read_array
from rigid_glb import Rig, matrix

MODELS = Path(__file__).resolve().parents[2] / "assets/models"


class Skin(Rig):
    def __init__(self, name, triangles):
        super().__init__([], name)
        self.triangles = triangles
        self.channels = []

    def bone(self, name, parent, center, weight):
        self.node(name, parent, matrix(center))
        self.channels.append(np.asarray(weight, dtype=float))

    def weights(self):
        layers = np.column_stack(self.channels)
        if not np.isfinite(layers).all() or layers.min() < -1e-5:
            raise ValueError("Invalid bone weights")
        joints = np.argsort(-layers, axis=1, kind="stable")[:, :4]
        selected = np.maximum(0, np.take_along_axis(layers, joints, axis=1))
        total = selected.sum(axis=1, keepdims=True)
        if total.min() <= 0:
            raise ValueError(f"Unbound vertices: {np.flatnonzero(total[:, 0] <= 0)[:20]}")
        return joints.astype("u1"), (selected / total).astype("<f4")


def _seams(xyz, triangles, plates):
    """Split boundary vertices only. UV2 stores a shared XZ pivot per piece."""
    groups = np.asarray(plates(xyz[triangles].mean(axis=1))).reshape(-1)
    pairs = np.column_stack((triangles.ravel(), groups.repeat(3)))
    keys, indices = np.unique(pairs, axis=0, return_inverse=True)
    pivots = np.zeros((len(keys), 2), dtype="<f4")
    for group in np.unique(groups):
        center = xyz[triangles[groups == group]].mean(axis=(0, 1))
        pivots[keys[:, 1] == group] = .5 + .5 * center[[0, 2]]
    return keys[:, 0].astype(int), indices.reshape(-1), pivots


def build(name, bind, plates=None):
    folder = MODELS / name
    data = (folder / f"{name}.glb").read_bytes()
    length, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20+length])
    blob = data[28+length:]
    prim, = doc["meshes"][0]["primitives"]
    attributes = prim["attributes"]
    positions = read_array(doc, blob, attributes["POSITION"])
    triangles = read_array(doc, blob, prim["indices"]).reshape(-1, 3)
    rig = Skin(name, triangles)
    bind(rig, positions)
    joints, weights = rig.weights()
    ids, indices = np.arange(len(positions)), triangles.ravel()
    if plates is not None:
        ids, indices, pivots = _seams(positions, triangles, plates)
        attributes["TEXCOORD_1"] = rig.accessor(pivots, "VEC2", 5126, 34962)
    if len(ids) > 65535 or len(rig.nodes) > 255:
        raise ValueError("Mesh exceeds the packed index range")
    for key in ("POSITION", "NORMAL", "TEXCOORD_0"):
        values = read_array(doc, blob, attributes[key])[ids]
        attributes[key] = rig.accessor(values, "VEC2" if key == "TEXCOORD_0" else "VEC3",
                                       5126, 34962, key == "POSITION")
    prim["indices"] = rig.accessor(indices.astype("<u2"), "SCALAR", 5123, 34963)
    attributes["JOINTS_0"] = rig.accessor(joints[ids], "VEC4", 5121, 34962)
    attributes["WEIGHTS_0"] = rig.accessor(weights[ids], "VEC4", 5126, 34962)
    inverse = np.array([np.linalg.inv(m).T for m in rig.frames.values()], dtype="<f4")
    skin = {"name": name + "_skin", "skeleton": 0, "joints": list(range(len(rig.nodes))),
            "inverseBindMatrices": rig.accessor(inverse, "MAT4", 5126, None)}
    rig.nodes.append({"name": "Carapace", "mesh": 0, "skin": 0})
    # These scans have three opaque PBR maps. Keep the normal and ORM
    # channels full resolution relative to each other, without chroma subsampling.
    for image in doc["images"]:
        view = doc["bufferViews"][image["bufferView"]]
        offset = view.get("byteOffset", 0)
        with Image.open(BytesIO(blob[offset:offset+view["byteLength"]])) as atlas:
            resized = atlas.convert("RGB")
            resized.thumbnail((1024, 1024), Image.Resampling.LANCZOS)
            out = BytesIO()
            resized.save(out, "JPEG", quality=94, subsampling=0, optimize=True)
        image.update(mimeType="image/jpeg", bufferView=rig.view(out.getvalue()))
    geometry = len(rig.nodes) - 1
    doc.update(nodes=rig.nodes, skins=[skin], scenes=[{"nodes": [0, geometry]}], scene=0,
               accessors=rig.accessors, bufferViews=rig.views, buffers=[{"byteLength": len(rig.blob)}])
    metadata = json.dumps(doc, separators=(",", ":")).encode()
    metadata += b" " * (-len(metadata) % 4)
    rig.blob.extend(bytes(-len(rig.blob) % 4))
    header = struct.pack("<4sIII4s", b"glTF", 2, 28+len(metadata)+len(rig.blob), len(metadata), b"JSON")
    path = folder / f"{name}_rig.glb"
    path.write_bytes(header + metadata + struct.pack("<I4s", len(rig.blob), b"BIN\0") + rig.blob)
    print(f"{path.name}  {geometry} bones  {len(triangles)} triangles  {path.stat().st_size:,} bytes")
