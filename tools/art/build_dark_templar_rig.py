"""Articulate the repaired, textured Dark Templar in +X game coordinates."""
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image

from build_ghost_rig import contour_split, limit
from build_vanguard_display import read_array
from build_vanguard_rig import branches, joint_liner, split
from dark_templar_grip import closed_hand
from liberator_forms import texture_coordinates
from rigid_glb import Rig, labels, matrix
from viking_panels import join


DIR = Path(__file__).resolve().parents[2] / "assets/models/dark_templar"
# Align the face with +X despite the diagonal stance.
ANGLE = np.deg2rad(21.)
AXES = np.array([[-np.sin(ANGLE),0.,np.cos(ANGLE)], [0.,1.,0.],
                 [-np.cos(ANGLE),0.,-np.sin(ANGLE)]])
UP = np.array([0., 1., 0.])


def armor_page(picture, index):
    """Set aside one strip of the battle texture for the exposed ribbed suit."""
    n = picture.width
    y, x = np.mgrid[:n,:n//8]
    a = 2*np.pi*(y+.68*x)*30/n
    ridge = np.maximum(np.cos(a), 0.)**8
    scale = .59 + .14*np.sin(a) + .51*ridge + .17*np.cos(a*.29)
    if index == 1:
        layer = [8.,14.,24.] + scale[:,:,None]*np.array([20.,48.,70.])
    elif index == 2:
        layer = np.stack([np.full_like(a,255.), 114.-ridge*35., 102.+ridge*36.], 2)
    else:
        layer = np.stack([128.+8.*np.sin(a), 128.+24.*np.sin(a), 253.-np.sin(a)**2*2.], 2)
    page = Image.new("RGB", (n,n))
    page.paste(picture.resize((n*7//8,n),Image.Resampling.LANCZOS))
    page.paste(Image.fromarray(layer.astype("uint8")), (n*7//8,0))
    return page


def unit(a):
    return a / np.maximum(np.linalg.norm(a,axis=-1,keepdims=True),1e-12)


def underlay(faces):
    """Project the hidden cloth to a continuous diagonal weave in bind space.
    Normal mapping needs nondegenerate UVs even on the small closure faces."""
    p = faces[:,:,:3]
    # Two oblique axes preserve the ribs continuously over each socket.
    u = .934 + p @ [.0661, .0033, .0138]
    v = .280 + p @ [.0711, .3823, .0749]
    return np.stack([u,v], axis=2)


def read_model():
    data = (DIR / "dark_templar.glb").read_bytes()
    size, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20 + size])
    blob = data[28 + size:]
    groups, centers, src, uv = {}, {}, [], []
    for node in doc["nodes"]:
        if "mesh" not in node:
            continue
        prim, = doc["meshes"][node["mesh"]]["primitives"]
        ids = read_array(doc, blob, prim["indices"]).reshape(-1, 3)
        pos, normal, tex = [read_array(doc, blob, prim["attributes"][k])
                            for k in ("POSITION", "NORMAL", "TEXCOORD_0")]
        center = AXES @ node.get("translation", [0.,0.,0.])
        face = np.column_stack([pos @ AXES.T + center, normal @ AXES.T])[ids]
        offset = sum(map(len, src))
        groups[node["name"]] = face, np.arange(offset, offset + len(face))
        centers[node["name"]] = center
        src.append(face)
        uv.append(tex[ids])
    if set(groups) != {"Body", "Veil", "CapeStreamer"} or sum(map(len, src)) != 9006:
        raise ValueError("Recalibrate against the replacement model before generating the rig")

    # The two original material slots are shared by all the corresponding joints.
    # Preserve the fine pattern on the veil while reducing the large armour textures.
    images = []
    for idx, img in enumerate(doc["images"]):
        view = doc["bufferViews"][img["bufferView"]]
        start = view.get("byteOffset", 0)
        raw = blob[start:start+view["byteLength"]]
        if idx != 3:
            picture = Image.open(BytesIO(raw)).convert("RGB")
            size = 1024 if idx == 1 else 512
            picture = picture.resize((size,size), Image.Resampling.LANCZOS)
            picture = armor_page(picture, idx)
            encoded = BytesIO()
            picture.save(encoded, format="JPEG", quality=94, subsampling=0)
            raw = encoded.getvalue()
            img["mimeType"] = "image/jpeg"
        images.append(raw)
    return doc, images, groups, centers, np.concatenate(src), np.concatenate(uv)


def separate(group, point, direction, seed, radius=None):
    """Bisect only the branch containing the seed on the positive side of a plane.

    On the scanned pose the far end of the scythe crosses the cloak in projection.
    Follow the connected shell through the grip, leaving nearby clothing untouched.
    The same operation separates each leg without cutting through the cape tails.
    """
    faces, tags = group
    xyz, indices = np.unique(faces[:,:,:3].reshape(-1,3), axis=0, return_inverse=True)
    tri = indices.reshape(-1,3)
    pos = ((xyz - point) @ direction) > 0.
    edges = np.column_stack([tri.ravel(), tri[:,[1,2,0]].ravel()])
    cuts = pos[edges[:,0]] != pos[edges[:,1]]
    if radius is not None:
        # Both sickle tips curve behind the wrist plane. Keep them connected
        # to the haft by restricting the cutting disk to the glove.
        a, b = xyz[edges[cuts]].transpose(1,0,2)
        u = ((point - a) @ direction) / ((b - a) @ direction)
        center = a + u[:,None]*(b-a)
        cuts[cuts] = np.linalg.norm(center-point,axis=1) < radius
    island = labels(xyz, edges[~cuts])
    key = np.argmin(np.linalg.norm(xyz - seed, axis=1))
    if not pos[key]:
        raise ValueError("The selected branch is on the other side of the joint")
    mask = (island[tri] == island[key])
    outer, inner = mask.all(1), (~mask).all(1)
    crossing = ~(outer | inner)
    first, second = split((faces[crossing],tags[crossing]), point, direction)
    return join((faces[outer],tags[outer]),first), join((faces[inner],tags[inner]),second)


def left_arm(x,y,z):
    return np.minimum.reduce((x-.098+.54*(1.14-y), -z-.275+.75*(x-.213),
                              1.238-y+.051*x, x-.286+1.03*(y-.993)))


def right_arm(x,y,z):
    return np.minimum.reduce((z-.074+.14*(x+.2)+.065*(1.265-y),
                              -.176-x+.22*(z-.1), 1.237-y-.05*x, x+.394, y-.94))


def mantle(x,y,z):
    # Keep the shorter inside ribbons with the broad outside panel.
    back = limit(y, [(.74,-.22),(.793,-.317),(.88,-.255),(1.13,-.253),
                     (1.22,-.271),(1.34,-.215),(1.4,-.199)])
    return np.minimum(1.356-y, back+.46*np.maximum(-z-.174,0)-x)


def articulate(groups, centers):
    parts, joints = {}, {}
    def put(name, parent, position, group=None, seal=None):
        joints[name] = parent, np.asarray(position)
        if seal is not None:
            group = join(group, joint_liner(np.asarray(position), np.asarray(seal)))
        if group is not None:
            parts[name] = group

    # The raised boot is a separate island, as is the high crescent.
    torso, boot, high = sorted(branches(groups["Body"]), key=lambda v: -len(v[0]))
    wrist_r = [-.315,1.024,.224]
    carried, torso = separate(torso, wrist_r, [-.428,-.630,.592], [.3,.68,.68], radius=.115)
    leg_l, torso = separate(torso, [0.,.793,0.], -UP, [.5,.02,-.255])
    leg_r, torso = separate(torso, [0.,.793,0.], -UP, [-.154,.42,.13])
    left, torso = contour_split(torso, left_arm)
    right, torso = contour_split(torso, right_arm)
    cape, torso = contour_split(torso, mantle)
    guard_l, torso = contour_split(torso, lambda x,y,z: np.minimum.reduce(
        (-.304-z+.28*x, y-1.186+.21*x, 1.592-y, .22+x-.26*(z+.3))))
    guard_r, torso = contour_split(torso, lambda x,y,z: np.minimum.reduce(
        (z-.145-.232*x, y-1.14, 1.6-y, x+.303-.32*(z-.24))))
    head, torso = split(torso, [0.,1.412,0.], [.25,1.,0.])
    chest, pelvis = split(torso, [0.,1.019,0.], UP)

    put("Pelvis","DarkTemplar",[-.046,.854,-.137],pelvis)
    chest = join(chest, joint_liner(np.array([-.128,1.144,-.042]),np.array([.182,.179,.133])))
    put("Chest","Pelvis",[-.053,1.019,-.138],chest,[.217,.121,.193])
    put("Head","Chest",[.042,1.374,-.115],head,[.129,.113,.121])
    put("Veil","Head",centers["Veil"],groups["Veil"])
    put("Cape","Chest",[-.254,1.298,-.147],cape)
    put("CapeStreamer","Chest",centers["CapeStreamer"],groups["CapeStreamer"])

    shoulder_l, elbow_l, wrist_l = [.042,1.29,-.376], [.318,1.092,-.368], [.563,1.044,-.316]
    shoulder_r, elbow_r = [-.174,1.306,.139], [-.260,1.148,.162]
    glove_l, left = split(left, wrist_l, [1,.11,.09])
    forearm_l, upper_l = split(left, elbow_l, [1,-.41,.09])
    upper_r, forearm_r = split(right, elbow_r, [.21,1.,-.39])
    put("GuardL","Chest",shoulder_l,guard_l)
    put("GuardR","Chest",shoulder_r,guard_r)
    put("ShoulderL","Chest",shoulder_l,upper_l,[.132,.130,.102])
    put("ShoulderR","Chest",shoulder_r,upper_r,[.123,.118,.112])
    put("ElbowL","ShoulderL",elbow_l,forearm_l,[.087,.090,.096])
    put("ElbowR","ShoulderR",elbow_r,forearm_r,[.092,.083,.087])
    put("WristL","ElbowL",wrist_l,glove_l,[.078,.068,.069])
    put("WristR","ElbowR",wrist_r,joint_liner(np.array(wrist_r),np.array([.079,.076,.073])))
    put("Scythe","WristR",[-.349,.976,.281],join(carried,high))
    # Each edge curves back towards the grip. Use a third sample on the arc
    # so the trail follows the silhouette rather than the chord of the crescent.
    put("BladeBaseA","Scythe",[.246,.651,.73])
    put("BladeMidA","Scythe",[-.141,.437,.969])
    put("BladeTipA","Scythe",[-.579,.599,.965])
    put("BladeBaseB","Scythe",[-.914,1.34,-.154])
    put("BladeMidB","Scythe",[-.719,1.46,-.32])
    put("BladeTipB","Scythe",[-.222,1.499,-.454])

    knee_l, ankle_l = [.219,.545,-.235],[.304,.235,-.242]
    knee_r, ankle_r = [-.157,.523,.093],[-.256,.222,-.033]
    # Isolate the reaching boot first. Keep both rounded knee plates intact
    # above the calf so a stride cannot peel the plate into two crescents.
    leg_l, foot_l = split(leg_l,[.267,.273,-.242],[-.91,1,0])
    thigh_l, shin_l = split(leg_l,[.219,.483,-.235],[.95,1,0])
    thigh_r, shin_r = contour_split(leg_r,lambda x,y,z: y-.51+.86*np.maximum(z-.093,0))
    cuff, foot_r = split(boot,ankle_r,[-.22,1,-.1])
    put("HipL","Pelvis",[.098,.820,-.198],thigh_l,[.151,.108,.146])
    put("HipR","Pelvis",[-.162,.820,-.065],thigh_r,[.147,.103,.149])
    put("KneeL","HipL",knee_l,shin_l,[.1,.107,.091])
    put("KneeR","HipR",knee_r,join(shin_r,cuff),[.108,.092,.112])
    put("AnkleL","KneeL",ankle_l,foot_l,[.088,.091,.084])
    put("AnkleR","KneeR",ankle_r,foot_r,[.080,.097,.083])
    put("SoleL","AnkleL",[.475,0.,-.251])
    put("SoleR","AnkleR",[-.215,.081,.036])
    return parts, joints


def build():
    doc, images, groups, centers, original, original_uv = read_model()
    parts, joints = articulate(groups, centers)
    rig = Rig([], "DarkTemplar")
    rig.node("DarkTemplar", None, np.eye(4))
    for name, (parent, position) in joints.items():
        rig.node(name, parent, matrix(position))

    def mesh(name, shell, vertices):
        vertices, indices = np.unique(vertices.reshape(-1,8).astype("<f4"), axis=0, return_inverse=True)
        assert len(vertices) < 65536
        attrs = {k:rig.accessor(v,typ,5126,34962,k == "POSITION")
                 for k,v,typ in (("POSITION",vertices[:,:3],"VEC3"),
                                 ("NORMAL",vertices[:,3:6],"VEC3"),
                                 ("TEXCOORD_0",vertices[:,6:],"VEC2"))}
        node = rig.node(shell, name, rig.frames[name])
        rig.nodes[node]["mesh"] = len(rig.meshes)
        prim = {"attributes": attrs, "material": int(name == "Veil"),
                "indices": rig.accessor(indices.ravel().astype("<u2"),"SCALAR",5123,34963)}
        rig.meshes.append({"name":shell,"primitives":[prim]})

    for name, (faces,tags) in parts.items():
        uv = np.empty((len(faces),3,2))
        outer = tags >= 0
        uv[outer] = texture_coordinates(faces[outer], tags[outer], original, original_uv)
        if name != "Veil":
            uv[outer,:,0] *= .875
            # Round the shading at the inside of the exposed armour lips.
            # Leave the incoming scan and the elliptic seals untouched.
            flat = (~outer) & (np.linalg.norm(faces[:,0,3:] - faces[:,1,3:],axis=1) < 1e-6)
            if np.any(flat):
                cap = faces[flat]
                direction = cap[:,:,3:]
                falloff = unit(cap[:,:,:3] - faces[:,:,:3].mean((0,1)))
                faces[flat,:,3:] = unit(direction+.81*falloff)
            uv[~outer] = underlay(faces[~outer])
        vertices = np.concatenate([faces[:,:,:3] - joints[name][1], faces[:,:,3:], uv], axis=2)
        mesh(name, name + "Shell", vertices)
    # The animation picks either the spread fingers or the matching closed grip.
    mesh("WristL", "GripL", closed_hand())
    for image, blob in zip(doc["images"], images):
        image["bufferView"] = rig.view(blob)
    doc["asset"]["generator"] = "FightParty Dark Templar rig"
    doc.update(scenes=[{"name":"DarkTemplarRig","nodes":[0]}],nodes=rig.nodes,meshes=rig.meshes,
               accessors=rig.accessors,bufferViews=rig.views,buffers=[{"byteLength":len(rig.blob)}])
    desc = json.dumps(doc,separators=(",",":")).encode()
    desc += b" " * (-len(desc) % 4)
    rig.blob.extend(bytes(-len(rig.blob) % 4))
    header = struct.pack("<4sIII4s",b"glTF",2,28+len(desc)+len(rig.blob),len(desc),b"JSON")
    (DIR/"dark_templar_rig.glb").write_bytes(header + desc + struct.pack("<I4s",len(rig.blob),b"BIN\0") + rig.blob)


if __name__ == "__main__":
    build()
