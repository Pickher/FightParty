"""Articulate the uploaded double-bladed Vanguard in its existing painted battle finish."""
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

from build_vanguard_display import FINISH, read_array
from hellbat_mech_joints import split_joint
from liberator_forms import texture_coordinates
from rigid_glb import Rig, labels, matrix
from viking_panels import join


DIR = Path(__file__).resolve().parents[2] / "assets/models/vanguard"
# Source +Z is the nose. Every joint gets an unrotated local frame in game axes.
GAME_AXES = np.array([[0, 0, 1], [0, 1, 0], [-1, 0, 0]])
UP = [0, 1, 0]


def joint_liner(center, radii):
    """A rounded bit of undersuit is revealed as adjacent hard plates pivot."""
    angles = np.arange(12) * (np.pi / 6)
    rings = []
    for tilt in np.linspace(-np.pi/2, np.pi/2, 7):
        unit = np.column_stack((np.cos(tilt)*np.cos(angles), np.full(12, np.sin(tilt)),
                                np.cos(tilt)*np.sin(angles)))
        normal = unit / radii
        normal /= np.linalg.norm(normal, axis=1, keepdims=True)
        rings.append(np.column_stack((center + radii*unit, normal)))
    parts = []
    for i, (a, b) in enumerate(zip(rings, rings[1:])):
        if i > 0:
            parts.append(np.stack((a, b, np.roll(a, -1, axis=0)), axis=1))
        if i < len(rings)-2:
            parts.append(np.stack((np.roll(a, -1, axis=0), b, np.roll(b, -1, axis=0)), axis=1))
    tris = np.concatenate(parts)
    return tris, np.full(len(tris), -1)


def split(group, point, normal):
    return split_joint(*group, point, normal)


def branches(group):
    """Find the pieces that separate underneath a belt or pair of pauldrons."""
    faces, tags = group
    xyz, inv = np.unique(faces[:, :, :3].reshape(-1, 3).round(6), axis=0, return_inverse=True)
    fv = inv.reshape(-1, 3)
    edges = np.column_stack((fv.ravel(), fv[:, [1, 2, 0]].ravel()))
    ids = labels(xyz, edges)[fv[:, 0]]
    return [(faces[ids == i], tags[ids == i]) for i in np.unique(ids)]


def remove_seam(group, axis, coordinate):
    # A horizontal cut was only used to trace which limb crosses the plane.
    # When its two sides belong to one contiguous shell, discard both lids.
    faces, tags = group
    seam = (tags < 0) & np.all(abs(faces[:, :, axis] - coordinate) < 1e-7, axis=1)
    return faces[~seam], tags[~seam]


def section(source):
    pieces = {}
    pivots = {}
    def store(name, parent, center, group=None):
        pivots[name] = (parent, np.asarray(center))
        if group is not None:
            pieces[name] = group

    upper, lower = split(source, [0, 1.24, 0], UP)
    by_span = sorted(branches(lower), key=lambda g: g[0][:, :, 0].min())
    if len(by_span) != 4:
        raise ValueError("The Vanguard arm / leg / nerve cord topology changed")
    arm_p, body, cord, arm_n = by_span
    # Distinguish the sensory braid hanging behind the back from the legs and
    # the tabard. Its end continues to turn with the back of the helmet.
    upper = remove_seam(upper, 1, 1.24)
    chest_lower, lower_body = split(body, [0, 1.053, 0], UP)
    chest_lower = remove_seam(chest_lower, 1, 1.24)
    shoulder_halves = {}
    for sign, side in ((-1, "P"), (1, "N")):
        boundary = -.26 if sign < 0 else .37
        shoulder_halves[side], upper = split(upper, [boundary, 1.24, 0], [sign, .30, -.03])
    nape, upper = split(upper, [0, 1.24, -.348], [0, .19, -1])
    head, upper = split(upper, [0, 1.589, .013], [0, 1, -.19])
    store("Chest", "Pelvis", [.026, 1.075, -.015], join(upper, chest_lower))
    store("Head", "Chest", [.023, 1.574, -.017], join(head, nape, remove_seam(cord, 1, 1.24)))

    belt, legs = split(lower_body, [0, .76, 0], UP)
    by_span = sorted(branches(legs), key=lambda g: g[0][:, :, 0].min())
    if len(by_span) != 3:
        raise ValueError("The feet or hanging waist plate no longer match the source stance")
    leg_p, tabard, leg_n = by_span
    belt = remove_seam(belt, 1, .76)
    for side, sign, arm_lower, leg_lower in (("P", -1, arm_p, leg_p), ("N", 1, arm_n, leg_n)):
        left = side == "P"
        shoulder = [-.347, 1.430, -.140] if left else [.422, 1.466, -.164]
        elbow = [-.468, 1.194, -.195] if left else [.535, 1.151, -.242]
        wrist = [-.563, .895, .153] if left else [.651, .827, .045]
        hip = [-.177, .913, -.068] if left else [.232, .914, .075]
        knee = [-.304, .546, -.031] if left else [.337, .571, .234]
        ankle = [-.397, .181, -.107] if left else [.386, .193, .291]
        sole = [-.401, .015, -.020] if left else [.376, .015, .353]
        arm = join(shoulder_halves[side], remove_seam(arm_lower, 1, 1.24))
        upper_arm, forearm = split(arm, elbow, [-sign*.10, .91, -.43])
        # The broad pauldron rides on an overlapping socket. It tilts a little
        # as the blue blade swings, while the biceps rotates underneath it.
        guard, upper_arm = split(upper_arm, [0, 1.364 if left else 1.376, 0], [sign*.10, 1, -.06])
        forearm, hand = split(forearm, wrist, [-sign*.19, .76, -.61])
        # The closed hand lies medial to the crystal even where their Z ranges
        # overlap. Clip at the cuff and then across the actual oblique emitter.
        outer, fist = split(hand, [.026+sign*.542, 0, 0], [sign, 0, 0])
        blade_base = [-.628, .830, .23] if left else [.709, .766, .135]
        blade, cuff = split(outer, blade_base, [sign*.45, -.71, .53])
        tip = blade[0][:, :, :3].reshape(-1, 3)
        tip = tip[np.argmin(tip[:, 1])]
        store("Shoulder"+side, "Chest", shoulder,
              join(upper_arm, joint_liner(np.asarray(shoulder), np.array([.105,.117,.112]))))
        store("Guard"+side, "Chest", shoulder, guard)
        store("Elbow"+side, "Shoulder"+side, elbow,
              join(forearm, joint_liner(np.asarray(elbow), np.array([.102,.082,.105]))))
        store("Wrist"+side, "Elbow"+side, wrist, join(fist, cuff))
        store("BladeBase"+side, "Wrist"+side, blade_base, blade)
        store("BladeTip"+side, "BladeBase"+side, tip)

        upper_leg, belt = split(belt, [.026+sign*.092, .76, 0], [sign, -.92, 0])
        leg = join(upper_leg, remove_seam(leg_lower, 1, .76))
        thigh, calf = split(leg, knee, [0, 1, .23])
        calf, foot = split(calf, ankle, [0, 1, -.15])
        store("Hip"+side, "Pelvis", hip, join(thigh, joint_liner(np.asarray(hip), np.array([.105,.112,.127]))))
        store("Knee"+side, "Hip"+side, knee, join(calf, joint_liner(np.asarray(knee), np.array([.125,.096,.141]))))
        store("Ankle"+side, "Knee"+side, ankle, foot)
        store("Sole"+side, "Ankle"+side, sole)
    store("Pelvis", "Vanguard", [.026, .940, .012], join(belt, remove_seam(tabard, 1, .76)))
    return pieces, pivots


def source_skin():
    data = (DIR / "vanguard_display.glb").read_bytes()
    length = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20+length])
    blob = data[28+length:]
    primitive = doc["meshes"][0]["primitives"][0]
    indices = read_array(doc, blob, primitive["indices"]).reshape(-1, 3)
    attrs = primitive["attributes"]
    surface = np.column_stack([read_array(doc, blob, attrs[k]) for k in ("POSITION", "NORMAL")])[indices]
    uv = read_array(doc, blob, attrs["TEXCOORD_0"])[indices]
    images = []
    for image in doc["images"]:
        view = doc["bufferViews"][image["bufferView"]]
        start = view.get("byteOffset", 0)
        images.append(blob[start:start+view["byteLength"]])
    # Use a padded constant swatch already present in the skin, allowing the
    # undersuit and all cut faces to share the exterior's single draw per limb.
    image = np.array(Image.open(BytesIO(images[0])).convert("RGB"))
    color = np.array(list(bytes.fromhex(FINISH["joint"][0])))
    inset = distance_transform_edt(np.all(image == color, axis=2))
    y, x = np.unravel_index(inset.argmax(), inset.shape)
    joint_uv = np.array([(x+.5)/image.shape[1], (y+.5)/image.shape[0]])
    return surface.astype(float), uv, doc, images, joint_uv


def build():
    surface, uv, doc, images, joint_uv = source_skin()
    pieces, pivots = section((surface, np.arange(len(surface))))
    rig = Rig([], "Vanguard")
    rig.node("Vanguard", None, np.eye(4))
    def part(name):
        if name in rig.index:
            return
        parent, center = pivots[name]
        part(parent)
        rig.node(name, parent, matrix(GAME_AXES @ center))
    for name in pivots:
        part(name)
    for name, (faces, tags) in pieces.items():
        center = pivots[name][1]
        exterior = tags >= 0
        tex = np.broadcast_to(joint_uv, (len(faces), 3, 2)).copy()
        tex[exterior] = texture_coordinates(faces[exterior], tags[exterior], surface, uv)
        xyz = (faces[:, :, :3] - center) @ GAME_AXES.T
        normals = faces[:, :, 3:6] @ GAME_AXES.T
        stream = np.concatenate((xyz, normals, tex), axis=2).reshape(-1, 8).astype("<f4")
        vertices, idx = np.unique(stream, axis=0, return_inverse=True)
        attrs = {key: rig.accessor(vals, typ, 5126, 34962, key == "POSITION") for key, vals, typ in (
            ("POSITION", vertices[:, :3], "VEC3"), ("NORMAL", vertices[:, 3:6], "VEC3"),
            ("TEXCOORD_0", vertices[:, 6:8], "VEC2"))}
        mesh_name = name.replace("BladeBase", "BladeShell") if name.startswith("BladeBase") else name+"Shell"
        node = rig.node(mesh_name, name, rig.frames[name])
        rig.nodes[node]["mesh"] = len(rig.meshes)
        rig.meshes.append({"name": mesh_name, "primitives": [{"attributes": attrs, "material": 0,
                           "indices": rig.accessor(idx.astype("<u2"), "SCALAR", 5123, 34963)}]})

    # Reuse the display resource's authored atlas and sampler byte-for-byte.
    for image, payload in zip(doc["images"], images):
        image["bufferView"] = rig.view(payload)
    doc.update(scenes=[{"name":"VanguardRig", "nodes":[0]}], nodes=rig.nodes, meshes=rig.meshes,
               accessors=rig.accessors, bufferViews=rig.views, buffers=[{"byteLength":len(rig.blob)}])
    desc = json.dumps(doc, separators=(",", ":")).encode()
    desc += b" " * (-len(desc) % 4)
    rig.blob.extend(bytes(-len(rig.blob) % 4))
    header = struct.pack("<4sIII4s", b"glTF", 2, 28+len(desc)+len(rig.blob), len(desc), b"JSON")
    (DIR/"vanguard_rig.glb").write_bytes(header+desc+struct.pack("<I4s",len(rig.blob),b"BIN\0")+rig.blob)


if __name__ == "__main__":
    build()
