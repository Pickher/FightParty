"""Articulate the painted Ghost in a two-handed field pose. Run from any directory with Python, NumPy, SciPy and Pillow."""
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt
from scipy.spatial.transform import Rotation

from build_vanguard_display import read_array
from build_vanguard_rig import GAME_AXES, branches, joint_liner, split
from liberator_forms import texture_coordinates
from rigid_glb import Rig, matrix
from viking_panels import join


DIR = Path(__file__).resolve().parents[2] / "assets/models/ghost"
ORIGIN = np.array([.029, 0., -.157])
X, Y, Z = np.eye(3)


def source_skin():
    blob = (DIR / "ghost_display.glb").read_bytes()
    size, = struct.unpack_from("<I", blob, 12)
    doc = json.loads(blob[20:20+size])
    bin_data = blob[28+size:]
    prim, = doc["meshes"][0]["primitives"]
    indices = read_array(doc, bin_data, prim["indices"]).reshape(-1, 3)
    attr = prim["attributes"]
    surface = np.column_stack([read_array(doc, bin_data, attr[k]) for k in ("POSITION","NORMAL")])[indices]
    uv = read_array(doc, bin_data, attr["TEXCOORD_0"])[indices]
    images = []
    for img in doc["images"]:
        view = doc["bufferViews"][img["bufferView"]]
        off = view.get("byteOffset", 0)
        images.append(bin_data[off:off + view["byteLength"]])
    # Caps and rounded joint seals reuse a padded, matte patch of the original undersuit.
    color = np.asarray(Image.open(BytesIO(images[0])).convert("RGB"), dtype=float)
    error = np.linalg.norm(color - [50,65,80], axis=2)
    iy, ix = np.unravel_index(distance_transform_edt(error < 7).argmax(), error.shape)
    return surface.astype(float), uv, doc, images, [(ix+.5)/color.shape[1], (iy+.5)/color.shape[0]]


def contour_split(group, field):
    """Clip the fused scan at an anatomical seam that bends around adjacent equipment."""
    faces, tags = group
    dist = field(*faces[:, :, :3].transpose(2, 0, 1))
    positive, negative = np.all(dist >= 0, axis=1), np.all(dist < 0, axis=1)
    soups = [list(faces[positive]), list(faces[negative])]
    labels = [list(tags[positive]), list(tags[negative])]
    edges = []
    for idx in np.flatnonzero(~(positive | negative)):
        polygons = [[], []]
        cut = []
        for k in range(3):
            a, b = faces[idx, k-1], faces[idx, k]
            da, db = dist[idx, k-1], dist[idx, k]
            if (da >= 0) != (db >= 0):
                point = a + da/(da-db) * (b-a)
                point[3:] /= max(np.linalg.norm(point[3:]), 1e-9)
                cut.append(point[:3])
                for polygon in polygons:
                    polygon.append(point)
            polygons[int(db < 0)].append(b)
        if len(cut) == 2:
            edges.append(cut)
        for side, polygon in enumerate(polygons):
            for i in range(2,len(polygon)):
                soups[side].append([polygon[0],polygon[i-1],polygon[i]])
                labels[side].append(tags[idx])
    # A single, dark recessed cap per cut loop, including the back of the stock.
    adjacent = {}
    for start, end in edges:
        a, b = tuple(start.round(8)), tuple(end.round(8))
        if a != b:
            adjacent.setdefault(a,set()).add(b)
            adjacent.setdefault(b,set()).add(a)
    while adjacent:
        current = next(iter(adjacent))
        loop = []
        while current in adjacent:
            loop.append(current)
            following = adjacent[current].pop()
            if not adjacent[current]:
                del adjacent[current]
            adjacent[following].remove(current)
            if not adjacent[following]:
                del adjacent[following]
            current = following
        if len(loop) < 3:
            continue
        ring = np.array(loop)
        center = ring.mean(0)
        # The field gradient points into the positive volume.
        grad = np.array([field(*(center+.001*axis)) - field(*(center-.001*axis)) for axis in np.eye(3)])
        grad /= max(np.linalg.norm(grad),1e-8)
        for a,b in zip(ring,np.roll(ring,-1,axis=0)):
            tri = np.array([a,b,center])
            if np.dot(np.cross(b-a,center-a),grad) < 0:
                tri = tri[::-1]
            for side in range(2):
                face = tri if side else tri[::-1]
                normal = grad if side else -grad
                soups[side].append(np.column_stack([face,np.broadcast_to(normal,face.shape)]))
                labels[side].append(-1)
    return tuple((np.asarray(p),np.asarray(t)) for p,t in zip(soups,labels))


def limit(y, samples):
    heights, values = np.asarray(samples).T
    return np.interp(y, heights, values)


def rifle_contour(x, y, z):
    # Underneath the barrel the stock hangs across the upper left sleeve and
    # the box magazine overhangs the helmet. A horizontal cut would fuse them.
    depth = limit(y, [(.71,-.035),(.75,-.045),(.785,.018),(.90,.046),(.95,.017),
                      (.975,-.12),(1.009,-.30),(1.026,-.45),(1.07,-.48)])
    front_stock = z - .42*(x-.19) - depth
    helmet = x + .79*z - limit(y,[(.72,.105),(.94,.115),(1.010,.174),(1.045,.177),(1.21,.125),(1.37,-.5)])
    return np.minimum(np.minimum(front_stock,helmet),y-.713)


def split_body(src):
    gun, body = contour_split(src, rifle_contour)
    # The raised stock overlaps the left sleeve, whose free hand hangs by the thigh.
    # Trace the armholes in XZ, pulling the separation inwards only at the armpits.
    def left(x,y,z):
        cut = limit(y,[(.365,.205),(.397,.223),(.427,.239),(.48,.247),(.55,.253),(.75,.244),
                       (.825,.190),(.91,.151),(.985,.129),(1.045,.183)])
        return np.minimum.reduce([x-cut-.10*(z+.106), z+.24, y-.368, 1.056-y])
    def right(x,y,z):
        cut = limit(y,[(.498,-.17),(.57,-.165),(.71,-.151),(.81,-.128),(.91,-.106),
                       (.975,-.091),(1.049,-.147)])
        return np.minimum.reduce([cut-x-.32*(z+.205), z+.35, y-.498, 1.052-y])
    arms = {}
    arms["L"], body = contour_split(body,left)
    arms["R"], body = contour_split(body,right)
    head, body = contour_split(body,lambda x,y,z: np.minimum(y-(1.039-.12*(z+.13)),z+.232))
    chest, lower = split(body,[0,.684,-.14],[0,1,.14])
    legs, pelvis = split(lower,[0,.594,-.12],[0,-1,.09])
    left_leg, right_leg = split(legs,[.018,.46,-.12],[1,-.03,0])
    parts = {"Rifle":gun, "Head":head, "Chest":chest, "Pelvis":pelvis}
    joints = {}
    # Source X grows towards the model's left. The leading left hand supports
    # the forward housing while the right hand folds back to the trigger.
    for side, shoulder, elbow, wrist, hip, knee, ankle, sole, leg in [
            ("L",[.200,.951,-.104],[.314,.769,-.078],[.333,.553,-.073],
             [.113,.605,-.109],[.133,.425,-.077],[.209,.115,-.138],[.221,.022,-.100],left_leg),
            ("R",[-.126,.957,-.237],[-.155,.801,-.286],[-.225,.587,-.241],
             [-.072,.606,-.141],[-.145,.432,-.095],[-.264,.112,-.106],[-.301,.026,-.079],right_leg)]:
        shoulder, elbow, wrist, hip, knee, ankle, sole = map(np.array,(shoulder,elbow,wrist,hip,knee,ankle,sole))
        upper, fore = split(arms[side],elbow,shoulder-wrist)
        lower_arm, hand = split(fore,wrist,elbow-wrist)
        thigh, calf = split(leg,knee,hip-ankle)
        calf, boot = split(calf,ankle,knee-ankle)
        for name, group, center, liner in [
            ("Shoulder",upper,shoulder,[.058,.069,.060]),("Elbow",lower_arm,elbow,[.047,.047,.050]),
            ("Wrist",hand,wrist,[.031,.038,.034]),("Hip",thigh,hip,[.071,.067,.071]),
            ("Knee",calf,knee,[.055,.055,.060]),("Ankle",boot,ankle,None)]:
            parts[name+side] = join(group,joint_liner(center,np.asarray(liner))) if liner else group
            joints[name+side] = center
        joints["Sole"+side] = sole
    joints.update(Pelvis=np.array([.023,.601,-.14]),Chest=np.array([.028,.70,-.144]),
                  Head=np.array([.030,1.045,-.127]))
    # Reunite pieces that hang across neighbouring parts in the scan: the
    # bent stock below the belt, the edge of the backpack behind the raised
    # arm, and two ends of the coat. They should not travel as loose shards.
    transferred = []
    for part_name in ["Rifle", "Chest", "Pelvis", "ElbowL", "WristR", "HipR"]:
        groups = sorted(branches(parts[part_name]), key=lambda g: -np.sum(g[1] >= 0))
        exterior = [g for g in groups if np.any(g[1] >= 0)]
        liners = [g for g in groups if np.all(g[1] < 0)]
        parts[part_name] = join(exterior[0], *liners)
        for group in exterior[1:]:
            x,y,z = group[0][:,:,:3].mean(axis=(0,1))
            if part_name == "Rifle":
                owner = "Chest"
            elif part_name == "Chest":
                owner = ("ElbowR" if z < -.30 else "Rifle" if y < .80 else "ShoulderL")
            elif part_name == "Pelvis":
                owner = "ElbowR"
            else:
                owner = "Pelvis"
            transferred.append((owner,group))
    for owner,group in transferred:
        parts[owner] = join(parts[owner],group)
    return parts,joints


def normalized(v):
    return v / np.linalg.norm(v)


def turn(old,new):
    """Shortest spin taking one articulated limb axis onto the solved segment."""
    a,b = normalized(old),normalized(new)
    axis = np.cross(a,b)
    return Rotation.from_rotvec(normalized(axis)*np.arctan2(np.linalg.norm(axis),np.dot(a,b))).as_matrix()


def elbows(a,b,l1,l2,pole):
    axis = normalized(b-a)
    span = np.linalg.norm(b-a)
    reach = (l1*l1-l2*l2+span*span)/(2*span)
    outward = normalized(pole - axis*np.dot(pole,axis))
    return a + axis*reach + outward*np.sqrt(max(0.,l1*l1-reach*reach))


def combat_pose(joints):
    original = {name: GAME_AXES @ (p-ORIGIN) for name,p in joints.items()}
    rest = {k:v.copy() for k,v in original.items()}
    rotations = {name:np.eye(3) for name in joints}
    # Set the stock down against the rear shoulder. Align the actual slanted
    # muzzle axis with game +X and roll the box magazine below the receiver.
    bore = normalized(np.array([-.153,.914,.374]))
    beneath = np.array([-.46,.0,.83])
    down = normalized(beneath - bore * np.dot(beneath,bore))
    rifle_basis = np.vstack([bore,-down,np.cross(bore,-down)]) @ GAME_AXES.T
    rifle_scale = .79
    receiver = np.array([.237,1.107,.071])
    original["Rifle"] = GAME_AXES @ (receiver-ORIGIN)
    rest["Rifle"] = np.array([.183,.912,.090])
    rotations["Rifle"] = rifle_basis*rifle_scale
    rest["Muzzle"] = rest["Rifle"] + rifle_scale * rifle_basis @ GAME_AXES @ (np.array([.092,1.893,.385])-receiver)
    rest["Grip"] = rest["Rifle"] + np.array([.016,-.068,.006])
    rest["ForeGrip"] = rest["Rifle"] + np.array([.200,-.021,-.030])
    for side, target in [("L",rest["ForeGrip"]),("R",rest["Grip"])]:
        s,e,w = [name+side for name in ("Shoulder","Elbow","Wrist")]
        pole = np.array([-.05,-1., -.50 if side=="L" else .87])
        rest[w] = target.copy()
        rest[e] = elbows(rest[s],rest[w],np.linalg.norm(original[e]-original[s]),
                         np.linalg.norm(original[w]-original[e]),pole)
        for start,end in ((s,e),(e,w)):
            rotations[start] = turn(original[end]-original[start], rest[end]-rest[start])
        if side == "R":
            # Bring the closed trigger glove up from its hanging bind pose.
            rotations[w] = turn(original[w]-original[e],np.array([.29,.48,-.76]))
    # A small, staggered stance brings the center of gravity over the back
    # boot while leaving a gentle bend in each knee. Match both solved bone
    # lengths before the foot is attached, so the procedural gait can layer on.
    lower = np.array([0.,-.032,0.])
    for name in rest:
        if not name.startswith(("Knee","Ankle","Sole")):
            rest[name] += lower
    for side, step in [("L",np.array([.083,0.,.018])),("R",np.array([-.053,0.,-.016]))]:
        h,k,a,sole = [prefix+side for prefix in ("Hip","Knee","Ankle","Sole")]
        rest[a] += step
        rest[sole] += step
        rest[k] = elbows(rest[h],rest[a],np.linalg.norm(original[k]-original[h]),
                         np.linalg.norm(original[a]-original[k]),np.array([1.,.12,0.]))
        for start,end in [(h,k),(k,a)]:
            rotations[start] = turn(original[end]-original[start],rest[end]-rest[start])
    # The scan looks twenty degrees across its chest. Turn the visor onto the
    # level optic while keeping the neck centered inside the collar.
    rotations["Head"] = Rotation.from_euler("y",21,degrees=True).as_matrix()
    return original,rest,rotations


def build():
    surface, uvs, doc, images, seal = source_skin()
    parts, joints = split_body((surface,np.arange(len(surface))))
    original, rest, rotations = combat_pose(joints)
    rig = Rig([], "Ghost")
    rig.node("Ghost",None,matrix([0,0,0]))
    def node(name,parent):
        rig.node(name,parent,matrix(rest[name]))
    node("Pelvis","Ghost")
    node("Chest","Pelvis")
    node("Head","Chest")
    for side in "LR":
        for chain in (("Pelvis","Hip","Knee","Ankle","Sole"),("Chest","Shoulder","Elbow","Wrist")):
            names=[chain[0], *(name+side for name in chain[1:])]
            for parent,child in zip(names,names[1:]):
                node(child,parent)
    node("Rifle","Chest")
    for name in ["Muzzle","Grip","ForeGrip"]:
        node(name,"Rifle")
    for name,group in parts.items():
        bind_origin, transform = original[name], rotations[name]
        # The scan's support hand is open around its dangling sling and the
        # adjacent shoulder plate has a stock welded onto it. Use the matching
        # closed glove and clean pauldron from the same uniform on this side.
        if name in ("ShoulderL","WristL"):
            twin = name[:-1]+"R"
            group = parts[twin]
            bind_origin = original[twin]
            mirror = np.diag([1.,1.,-1.])
            if name == "ShoulderL":
                axis = mirror @ (original["ElbowR"]-original["ShoulderR"])
                goal = rest["ElbowL"]-rest[name]
                direction = normalized(axis)
                scale = np.eye(3) + np.outer(direction,direction)*(np.linalg.norm(goal)/np.linalg.norm(axis)-1)
                transform = turn(axis,goal) @ scale @ mirror
            else:
                axis = mirror @ (original["WristR"]-original["ElbowR"])
                transform = turn(axis,np.array([.60,.66,.39])) @ mirror
        faces,tags = group
        if np.linalg.det(transform) < 0:
            faces = faces[:,::-1]
        visible = tags >= 0
        uv = np.broadcast_to(seal,(len(faces),3,2)).copy()
        uv[visible] = texture_coordinates(faces[visible],tags[visible],surface,uvs)
        local = (faces[:,:,:3]-ORIGIN) @ GAME_AXES.T - bind_origin
        xyz = local @ transform.T
        norm = faces[:,:,3:] @ GAME_AXES.T @ np.linalg.inv(transform)
        norm /= np.maximum(1e-14,np.linalg.norm(norm,axis=2,keepdims=True))
        stream = np.concatenate([xyz,norm,uv],axis=2).reshape(-1,8).astype("<f4")
        vertices,ids = np.unique(stream,axis=0,return_inverse=True)
        attributes = {key:rig.accessor(values,width,5126,34962,key=="POSITION")
                      for key,values,width in [("POSITION",vertices[:,:3],"VEC3"),("NORMAL",vertices[:,3:6],"VEC3"),
                                              ("TEXCOORD_0",vertices[:,6:],"VEC2")]}
        shell = name+"Shell"
        holder = rig.node(shell,name,rig.frames[name])
        rig.nodes[holder]["mesh"] = len(rig.meshes)
        rig.meshes.append({"name":shell,"primitives":[{"attributes":attributes,"material":0,
                          "indices":rig.accessor(ids.astype("<u2"),"SCALAR",5123,34963)}]})
    for image,payload in zip(doc["images"],images):
        image["bufferView"] = rig.view(payload)
    doc.update(scenes=[{"name":"GhostFieldRig","nodes":[0]}],nodes=rig.nodes,meshes=rig.meshes,
               accessors=rig.accessors,bufferViews=rig.views,buffers=[{"byteLength":len(rig.blob)}])
    desc = json.dumps(doc,separators=(",",":")).encode()
    desc += b" "*(-len(desc)%4)
    rig.blob.extend(bytes(-len(rig.blob)%4))
    (DIR/"ghost_rig.glb").write_bytes(struct.pack("<4sIII4s",b"glTF",2,28+len(desc)+len(rig.blob),len(desc),b"JSON")
                                      +desc+struct.pack("<I4s",len(rig.blob),b"BIN\0")+rig.blob)


if __name__ == "__main__":
    build()
