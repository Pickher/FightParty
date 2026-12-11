"""Articulate the uploaded Adept, preserving the UVs and 1K texture of the source scan."""
import json
import struct
from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

from build_ghost_rig import contour_split, limit
from build_vanguard_display import read_array
from build_vanguard_rig import branches, joint_liner, remove_seam, split
from liberator_forms import texture_coordinates
from rigid_glb import Rig, matrix
from viking_panels import join


FOLDER = Path(__file__).resolve().parents[2] / "assets/models/adept"
Y = np.array([0., 1., 0.])
ORIGIN = [0., -.5, 0.]   # The scan already faces +X; place its lowest boot on the floor.


def source():
    data = (FOLDER / "adept.glb").read_bytes()
    length, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20 + length])
    blob = data[28 + length:]
    prim, = doc["meshes"][0]["primitives"]
    faces = read_array(doc, blob, prim["indices"]).reshape(-1, 3)
    channels = [read_array(doc, blob, prim["attributes"][k]) for k in ("POSITION", "NORMAL", "TEXCOORD_0")]
    surface = np.column_stack(channels[:2])[faces].astype(float)
    image, = doc["images"]
    view = doc["bufferViews"][image["bufferView"]]
    start = view.get("byteOffset", 0)
    jpeg = blob[start:start + view["byteLength"]]
    # Newly exposed sockets sample a padded dark undersuit swatch of the original photograph.
    pixels = np.asarray(Image.open(BytesIO(jpeg)).convert("RGB"), dtype=float)
    dark = np.linalg.norm(pixels - [31, 34, 49], axis=2) < 26.
    row, col = np.unravel_index(distance_transform_edt(dark).argmax(), dark.shape)
    seal_uv = [(col + .5) / pixels.shape[1], (row + .5) / pixels.shape[0]]
    return doc, jpeg, surface, channels[2][faces], seal_uv


def upper_armhole(side, x, y, z):
    # Follow the armpit on the inner edge of each pauldron. The hanging left
    # bracer overlaps the hip in profile and the right glove is beside the belt.
    if side == "L":
        border = limit(y, [(-.083,.131),(-.050,.114),(-.008,.111),(.035,.102),
                           (.075,.102),(.131,.109),(.175,.104),(.212,.073),(.237,.082),(.265,.108)])
        return np.minimum(-z - border + .10*(x-.03), .272-y)
    border = limit(y, [(-.083,.185),(-.050,.183),(-.012,.173),(.025,.161),(.075,.150),
                       (.120,.132),(.180,.134),(.210,.112),(.238,.126),(.258,.149)])
    return np.minimum(z - border - .11*(x-.04), .263-y)


def parts_and_pivots(soup):
    parts, joints = {}, {}
    def attach(name, parent, at, group=None):
        joints[name] = parent, np.array(at)
        if group is not None:
            parts[name] = group

    # Below this cut the legs and red coat tails are distinct closed contours.
    # Identify them topologically so cloth behind a calf never gets cut with it.
    belt_y = -.082
    torso, below = split(soup, [0, belt_y, 0], Y)
    tails, legs, hands = {}, {}, {"L": [], "R": []}
    for group in branches(below):
        xyz = group[0][:, :, :3].reshape(-1, 3)
        side = "L" if xyz[:, 2].mean() < 0 else "R"
        if xyz[:, 1].min() > -.23:
            hands[side].append(remove_seam(group, 1, belt_y))
        elif xyz[:, 0].min() < -.18:
            tails[side] = group
        else:
            legs[side] = group
    if len(tails) != 2 or len(legs) != 2 or not all(hands.values()):
        raise ValueError("Recalibrate the cloth, legs and hands against the new Adept source")

    # At this height the golden arch has a narrow independent root at the back.
    high, middle = split(torso, [0,.150,0], Y)
    high_parts = sorted(branches(high), key=lambda g: g[0][:,:,0].min())
    crest, trunk = high_parts
    attach("Crest", "Chest", [-.12,.146,.027], crest)
    middle = join(remove_seam(trunk, 1, .150), middle)
    for side, sign in (("L",-1),("R",1)):
        arm, middle = contour_split(middle, lambda x,y,z: upper_armhole(side,x,y,z))
        arm = join(remove_seam(arm, 1, belt_y), *hands[side])
        if side == "L":
            shoulder, elbow, wrist = [.052,.198,-.129], [.024,.126,-.169], [.030,.060,-.195]
            bicep, forearm = split(arm, elbow, [-.06,1,.20])
            forearm, hand = split(forearm, wrist, [-.04,1,.26])
        else:
            shoulder, elbow, wrist = [.043,.194,.143], [.011,.081,.175], [.031,-.005,.200]
            bicep, forearm = split(arm, elbow, [.12,1,-.12])
            forearm, hand = split(forearm, wrist, [.14,1,-.12])
        attach("Shoulder"+side, "Chest", shoulder,
               join(bicep, joint_liner(np.array(shoulder), np.array([.040,.039,.036]))))
        attach("Elbow"+side, "Shoulder"+side, elbow,
               join(forearm, joint_liner(np.array(elbow), np.array([.034,.034,.034]))))
        attach("Wrist"+side, "Elbow"+side, wrist, hand)

        hip = [.025,-.086,.03+sign*.073]
        knee = [.019,-.278,-.096] if side == "L" else [.001,-.263,.137]
        ankle = [-.018,-.433,-.115] if side == "L" else [-.006,-.421,.166]
        sole = [.022,-.498,-.136] if side == "L" else [.042,-.481,.169]
        thigh, shin = split(legs[side], knee, [.12,1,0])
        # A long ornamental plate hangs in front of the left thigh and a
        # shorter greave protrudes over the right boot. Each forms its own
        # island below the joint; keep the entire plate on its upper segment.
        if side == "L":
            lower_parts = sorted(branches(shin), key=lambda g: g[0][:,:,1].min())
            shin, hanging_plate = lower_parts
            thigh = join(thigh, hanging_plate)
        shin, distal = split(shin, ankle, [-.14,1,0])
        distal_parts = sorted(branches(distal), key=lambda g: g[0][:,:,1].min())
        shoe = distal_parts[0]
        if len(distal_parts) > 1:
            shin = join(shin, *distal_parts[1:])
        attach("Hip"+side, "Pelvis", hip, join(thigh, joint_liner(np.array(hip),np.array([.047,.049,.046]))))
        attach("Knee"+side, "Hip"+side, knee, join(shin, joint_liner(np.array(knee),np.array([.044,.045,.045]))))
        attach("Ankle"+side,"Knee"+side,ankle,shoe)
        attach("Sole"+side,"Ankle"+side,sole)
        attach("Skirt"+side,"Pelvis",[-.032,belt_y,.027+sign*.124],tails[side])

    # At the neck opening the upturned shoulder trim is a separate island.
    # Keep it on the breastplate when the wearer turns her helmet.
    neck = np.array([.022,.282,.019])
    upper, body = split(middle, neck, [-.025,1,-.025])
    crown, *collar = sorted(branches(upper), key=lambda g: g[0][:,:,1].max(), reverse=True)
    body = join(body, *collar)
    head = join(crown, joint_liner(neck, np.array([.042,.032,.040])))
    chest, pelvis = split(body, [0,.008,0], [-.09,1,0])
    attach("Pelvis","Adept",[.023,-.065,.030],pelvis)
    attach("Chest","Pelvis",[.022,.013,.029],chest)
    attach("Head","Chest",neck,head)
    attach("MuzzleBase","WristL",[.043,.027,-.210])
    attach("Muzzle","WristL",[.096,-.215,-.269])
    return parts, joints


def build():
    doc, jpeg, surface, uvs, seal_uv = source()
    parts, joints = parts_and_pivots((surface, np.arange(len(surface))))
    rig = Rig([], "Adept")
    rig.node("Adept", None, np.eye(4))
    def register(name):
        if name in rig.index:
            return
        parent, at = joints[name]
        register(parent)
        rig.node(name, parent, matrix(at - ORIGIN))
    for name in joints:
        register(name)

    # In the scanned resting pose the helmet looks 42° across the breastplate.
    # X follows the sagittal plane through the forehead jewel. Z follows the
    # transverse brow, which slopes down 4° towards the wearer's right.
    yaw, roll = np.radians([42., 4.])
    forward = np.array([np.cos(yaw), 0., np.sin(yaw)])
    side = np.array([-np.sin(yaw)*np.cos(roll), -np.sin(roll), np.cos(yaw)*np.cos(roll)])
    gaze = matrix(np.array([.070,.339,.072]) - ORIGIN)
    gaze[:3,:3] = np.column_stack((forward, np.cross(side, forward), side))
    rig.node("EyeLine", "Head", gaze)
    for name, (faces, tags) in parts.items():
        tex = np.broadcast_to(seal_uv, (len(faces), 3, 2)).copy()
        outer = tags >= 0
        tex[outer] = texture_coordinates(faces[outer], tags[outer], surface, uvs)
        vertices = np.concatenate([faces[:,:,:3] - joints[name][1], faces[:,:,3:], tex], axis=2)
        vertices, index = np.unique(vertices.reshape(-1,8).astype("<f4"), axis=0, return_inverse=True)
        assert len(vertices) < 65536
        attrs = {key: rig.accessor(stream, typ, 5126, 34962, key == "POSITION")
                 for key, stream, typ in (("POSITION",vertices[:,:3],"VEC3"),
                                          ("NORMAL",vertices[:,3:6],"VEC3"),
                                          ("TEXCOORD_0",vertices[:,6:],"VEC2"))}
        shell = name + "Shell"
        node = rig.node(shell, name, rig.frames[name])
        rig.nodes[node]["mesh"] = len(rig.meshes)
        prim = {"attributes": attrs, "material": 0, "indices": rig.accessor(index.astype("<u2"),"SCALAR",5123,34963)}
        rig.meshes.append({"name":shell,"primitives":[prim]})
    doc["images"][0]["bufferView"] = rig.view(jpeg)
    doc.update(scenes=[{"name":"AdeptFieldRig","nodes":[0]}],nodes=rig.nodes,meshes=rig.meshes,
               accessors=rig.accessors,bufferViews=rig.views,buffers=[{"byteLength": len(rig.blob)}])
    desc = json.dumps(doc,separators=(",",":")).encode()
    desc += b" " * (-len(desc) % 4)
    rig.blob.extend(bytes(-len(rig.blob) % 4))
    header = struct.pack("<4sIII4s",b"glTF",2,28+len(desc)+len(rig.blob),len(desc),b"JSON")
    (FOLDER/"adept_rig.glb").write_bytes(header + desc + struct.pack("<I4s",len(rig.blob),b"BIN\0") + rig.blob)


if __name__ == "__main__":
    build()
