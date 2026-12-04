"""Paint the uploaded Vanguard using its own UVs and turn its forward axis to +X."""
import io
import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

ROOT = Path(__file__).resolve().parents[2] / "assets/models/vanguard"
SIZE = 768

# Display sRGB, metalness, roughness, emission intensity.
FINISH = {
    "gold": ("C49450", .61, .39, 0), "bright": ("EDCE88", .58, .34, 0),
    "bronze": ("906038", .63, .45, 0), "trim": ("F3DC9E", .61, .35, 0),
    "joint": ("3C3852", .14, .61, 0), "skin": ("66537C", .10, .55, 0),
    "cobalt": ("304C81", .48, .36, 0), "sapphire": ("346CBC", .37, .31, .07),
    "crystal": ("46BDF6", .17, .28, .46), "ice": ("A9EEFF", .09, .24, .86),
}


def finishes(point, normal):
    # The uploaded stance is asymmetric. Its right (+X) pauldron is higher
    # and its right fist is lower and farther back than the left one.
    x, y, z = point.T
    nx, ny, nz = normal.T
    a = abs(x - .026)
    right = x > 0
    arm = a > .41 + .13 * np.clip(1.20-y, 0, 1)
    wrist_y = y + np.where(right, .07, -.025)
    foot_x = np.where(right, .38, -.405)
    leg = abs(x - foot_x)
    ids = {key: n for n, key in enumerate(FINISH)}
    mat = np.full(len(x), ids["gold"], dtype=np.uint8)

    def paint(mask, name):
        mat[mask] = ids[name]

    # Under-suit behind the segmented cuirass, articulated waist and greaves.
    paint((ny < -.42) | ((nz < -.43) & (y < 1.38)), "bronze")
    paint((y < 1.10) & (a < .48), "joint")
    paint((y > .50) & (y < .99) & (leg < .153) & (z > -.06) & (nz > -.18), "bright")
    paint((y > .48) & (y < .74) & (leg < .115) & (nz > .12), "gold")
    paint((y < .45) & (leg < .19) & (abs(nx) < .77) & (nz > -.1), "gold")
    paint((y < .222) & (leg < .24), "bright")
    paint((y < .075) & (leg < .24), "bronze")
    paint((y > .31) & (y < .58) & (leg < .09) & (nz > .25), "cobalt")
    # Central hanging armour plate and the tapered, blue enamel inset.
    plate_width = .047 + np.clip(y-.62, 0, .38)*.23
    tabard = (a < plate_width+.024) & (y > .61) & (y < 1.087) & (z > .135)
    paint(tabard, "bronze")
    paint(tabard & (a < plate_width), "bright")
    paint(tabard & (a < .56*plate_width) & (y > .65), "cobalt")

    # Cuirass catches a pale reflection on the outer shell. Inlaid channels
    # follow the raised V, with a set sapphire between the breastplates.
    chest = (a < .36) & (y > 1.10) & (y < 1.51) & (z > -.09)
    paint(chest & ((ny > .18) | (nz > .43)), "bright")
    groove = abs(y - (1.145 + .71*a))
    paint(chest & (nz > .20) & (groove < .016), "bronze")
    gem = a/.059 + abs(y-1.345)/.092
    paint(chest & (z > .17) & (gem < 1.23), "bronze")
    paint(chest & (z > .17) & (gem < 1), "sapphire")
    paint(chest & (z > .17) & (gem < .65), "crystal")

    # Each shoulder has a curved outer guard above an inset enamel boss.
    shell = (a > .23) & (y > 1.30)
    paint(shell & (ny > .12), "bright")
    shoulder_y = 1.500 + np.where(right, .033, 0)
    shoulder_x = np.where(right, .449, -.393)
    badge = ((x-shoulder_x)/.15)**2 + ((y-shoulder_y)/.102)**2 + ((z-.012)/.30)**2
    paint(shell & (badge < 1.28), "bronze")
    paint(shell & (badge < 1.0), "cobalt")
    paint(shell & (badge < .49) & (ny > -.22), "sapphire")
    paint(shell & (a > .31) & (y < 1.399) & (ny < .08), "bronze")

    paint(arm & (y < 1.30) & (wrist_y > 1.135), "skin")
    bracer = arm & (wrist_y > .81) & (wrist_y <= 1.147)
    paint(bracer, "gold")
    paint(bracer & (ny > .20), "bright")
    paint(bracer & (wrist_y < .851), "bronze")
    # Blade tips and their barbs angle out and forward from the wrist.
    # Using signed distance along the tips keeps their emitters on the cuffs.
    blade_axis = (.81 - wrist_y)*.69 + (z - np.where(right,.105,.205))*.53 + (a-.62)*.48
    blade = arm & (wrist_y < .99) & (blade_axis > .016) & (a > .546)
    paint(arm & (wrist_y < .838), "joint")
    paint(blade, "bronze")
    paint(blade & (blade_axis > .047), "sapphire")
    energy = blade & (blade_axis > .087)
    paint(energy, "crystal")
    paint(energy & ((ny > .44) | ((nz > .8) & (blade_axis > .24))), "ice")

    # Rear nerve bundle with metal bands; narrow, angular eyes under the brow.
    tail = (a < .16) & (z < -.245) & (y > .59)
    paint(tail, "joint")
    for height in (.73, .94, 1.13, 1.35):
        paint(tail & (abs(y-height) < .014), "bronze")
    head = (a < .154) & (y > 1.50)
    paint(head, "skin")
    cheek = head & (z > .005) & (y < 1.664)
    paint(cheek, "joint")
    brow = 1.645 + .36*a
    eye = cheek & (z > .108) & (a > .018) & (a < .116) & (abs(y-brow) < .015)
    paint(eye, "ice")
    paint(head & (y > brow+.019) & (a < .04+.30*(y-1.64)), "bright")
    paint(head & (y > brow+.019) & (a < .015), "trim")
    # Collar plates sit outside the face and catch the same gold as the shoulders.
    paint((a > .122) & (a < .252) & (y > 1.49) & (y < 1.64) & (z > .007), "gold")
    return mat


def read_array(doc, blob, index):
    accessor = doc["accessors"][index]
    view = doc["bufferViews"][accessor["bufferView"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[accessor["type"]]
    dtype = {5123: "<u2", 5125: "<u4", 5126: "<f4"}[accessor["componentType"]]
    offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    return np.frombuffer(blob, dtype, accessor["count"]*width, offset).reshape(-1, width)


def atlas(doc, blob):
    primitive = doc["meshes"][0]["primitives"][0]
    attrs = primitive["attributes"]
    indices = read_array(doc, blob, primitive["indices"]).reshape(-1, 3)
    xyz, normals, uv = (read_array(doc, blob, attrs[k])[indices] for k in ("POSITION", "NORMAL", "TEXCOORD_0"))
    surface = np.zeros((SIZE, SIZE), np.uint8)
    covered = np.zeros(surface.shape, bool)
    # Rasterize original UV islands once. Every shading decision is evaluated
    # in model coordinates so a motif continues across a UV seam.
    samples, values, locations = [], [], []
    for tri, pos, nrm in zip(uv*SIZE-.5, xyz, normals):
        lo = np.maximum(0, np.ceil(tri.min(axis=0)).astype(int))
        hi = np.minimum(SIZE-1, np.floor(tri.max(axis=0)).astype(int))
        if (hi < lo).any():
            continue
        v1, v2 = tri[1]-tri[0], tri[2]-tri[0]
        det = v1[0]*v2[1] - v1[1]*v2[0]
        if abs(det) < 1e-8:
            continue
        yy, xx = np.mgrid[lo[1]:hi[1]+1, lo[0]:hi[0]+1]
        dx, dy = xx - tri[0,0], yy - tri[0,1]
        u, v = (dx*v2[1] - dy*v2[0])/det, (v1[0]*dy - v1[1]*dx)/det
        inside = (u >= 0) & (v >= 0) & (u+v <= 1)
        u, v = u[inside], v[inside]
        weights = np.column_stack((1-u-v, u, v))
        samples.append(weights @ pos)
        values.append(weights @ nrm)
        locations.append(yy[inside]*SIZE+xx[inside])
    points, normal = np.concatenate(samples), np.concatenate(values)
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
    indices = np.concatenate(locations)
    surface.ravel()[indices] = finishes(points, normal)
    covered.ravel()[indices] = True
    # Inset sampler and padded borders support linear filtering and mipmaps.
    nearest = distance_transform_edt(~covered, return_distances=False, return_indices=True)
    return surface[tuple(nearest)]


def build():
    source = (ROOT / "vanguard.glb").read_bytes()
    length = struct.unpack_from("<I", source, 12)[0]
    doc = json.loads(source[20:20+length])
    blob = bytearray(source[28+length:])
    mask = atlas(doc, blob)
    entries = list(FINISH.values())
    color = np.array([list(bytes.fromhex(key)) for key, *_ in entries])
    metal_rough = np.rint(np.array([[1, rough, metal] for _, metal, rough, _ in entries])*255)
    emission = color * np.array([gain for _, _, _, gain in entries])[:, None]**(1/2.2)
    doc["images"], doc["textures"] = [], []
    for name, palette in (("Enamel and armour",color),("Surface finish",metal_rough),("Psi energy",emission)):
        buffer = io.BytesIO()
        Image.fromarray(palette.astype(np.uint8)[mask]).save(buffer, format="PNG", optimize=True)
        payload = buffer.getvalue()
        blob.extend(bytes(-len(blob) % 4))
        doc["images"].append({"name": name,"bufferView": len(doc["bufferViews"]),"mimeType": "image/png"})
        doc["textures"].append({"source": len(doc["images"])-1})
        doc["bufferViews"].append({"buffer": 0,"byteOffset": len(blob),"byteLength": len(payload)})
        blob.extend(payload)
    doc["materials"] = [{"name":"Vanguard armour and psi blades","pbrMetallicRoughness":{
        "baseColorTexture":{"index":0},"metallicRoughnessTexture":{"index":1}},
        "emissiveFactor":[1,1,1],"emissiveTexture":{"index":2},"doubleSided":True}]
    doc["nodes"][0].update(name="Vanguard", rotation=[0,2**-.5,0,2**-.5])
    doc["scenes"][0]["name"] = "VanguardDisplay"
    doc["buffers"][0]["byteLength"] = len(blob)
    blob.extend(bytes(-len(blob) % 4))
    desc = json.dumps(doc,separators=(",",":")).encode()
    desc += b" " * (-len(desc) % 4)
    output = struct.pack("<4sIII4s",b"glTF",2,28+len(blob)+len(desc),len(desc),b"JSON")
    (ROOT/"vanguard_display.glb").write_bytes(output+desc+struct.pack("<I4s",len(blob),b"BIN\0")+blob)


if __name__ == "__main__":
    build()
