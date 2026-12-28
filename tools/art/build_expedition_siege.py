"""Rebuild the siege crew rig from the supplied PBR GLB (Python 3, NumPy, SciPy).

Frame of reference for authoring: +Y up, +Z downrange. Each operator has a
local frame. The six rigid parts of the weapon share an origin under the axle.
"""
import json
import struct
from pathlib import Path

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components, breadth_first_order, maximum_flow
from scipy.spatial.transform import Rotation

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'data/forces/远征军/攻坚小队/source'
OUTPUT = ROOT / 'assets/models/expedition_siege/expedition_siege.glb'
ORIGIN = (-.055, 0, -.02)
FRAMES = [((-.03, 0, -.522), 0), ((.49, 0, -.69), -.818), ((-.60, 0, .64), .078)]
NAMES = ('Gunner', 'Loader', 'Spotter')
# hip, knee, ankle, shoulder, elbow, palm. Negative X is the right hand.
JOINTS = [
    [(-.105,.70,0),(-.133,.445,.134),(-.178,.105,.035),
     (-.196,1.045,.036),(-.252,.898,.165),(-.196,.872,.311),
     (.104,.70,0),(.177,.453,.121),(.181,.112,.016),
     (.164,1.045,.043),(.206,.899,.17),(.175,.868,.313)],
    [(-.106,.72,.02),(-.185,.43,.064),(-.211,.115,.01),
     (-.168,1.065,.02),(-.222,.895,.030),(-.231,.71,.113),
     (.108,.72,.014),(.143,.438,.028),(.151,.113,-.02),
     (.177,1.065,.021),(.224,.893,.054),(.215,.706,.165)],
    [(-.095,.71,.02),(-.125,.434,.043),(-.16,.103,-.023),
     (-.187,1.066,.01),(-.211,.895,.067),(-.119,.926,.205),
     (.094,.71,.02),(.121,.43,.035),(.161,.108,-.023),
     (.162,1.066,.01),(.182,.898,.063),(.122,.928,.21)],
]
NECK = [(0,1.12,.126), (0,1.15,.012), (0,1.15,.021)]
BONES = ['Pelvis', 'Chest', 'Head'] + [
    side+part for side in ['R', 'L']
    for part in ['Hip', 'Knee', 'Ankle', 'Shoulder', 'Elbow', 'Palm']]


def read():
    src = (SOURCE / 'model_source.glb').read_bytes()
    size = struct.unpack_from('<I', src, 12)[0]
    doc = json.loads(src[20:20+size])
    blob = src[28+size:]

    def view(i):
        v = doc['bufferViews'][i]
        start = v.get('byteOffset', 0)
        return blob[start:start+v['byteLength']]

    geom = [np.frombuffer(view(i), kind).reshape(-1, dim)
            for i, (kind, dim) in enumerate([('<f4', 3), ('<f4', 3), ('<f4', 2), ('<u2', 3)])]
    assert geom[0].shape == (10698, 3) and geom[3].shape == (9301, 3)
    images = [view(i) for i in (4, 5, 6)] + [(SOURCE/'texture_emissive.png').read_bytes()]
    return doc, images, geom


def parts(pos, faces):
    # Weld across texture seams for component detection only.
    points, indices = np.unique(pos.round(5), axis=0, return_inverse=True)
    edges = indices.reshape(-1)[faces]
    graph = coo_matrix((np.ones(edges.size), (edges.ravel(), np.roll(edges, 1, 1).ravel())))
    count, labels = connected_components(graph, directed=False)
    assert count == 3
    group = labels[edges[:, 0]]
    group = np.argsort(np.argsort(-np.bincount(group)))[group]
    x, y, z = (pos[faces].mean(1)-ORIGIN).T
    side = abs(x)
    # Use a minimum cut on the triangle adjacency graph. A hard clip at
    # the operator's wrists would take part of each glove with the breech.
    corners = edges

    def split(src, dest, take, leave):
        ids = np.flatnonzero(group == src)
        tri = corners[ids]
        edge = np.sort(np.c_[tri.ravel(), np.roll(tri, 1, 1).ravel()], axis=1)
        pairs, ret, cnt = np.unique(edge, axis=0, return_inverse=True, return_counts=True)
        order = np.argsort(ret.ravel())
        order = order[cnt[ret.ravel()[order]] == 2]
        pairs = pairs[cnt == 2]
        left, right = order.reshape(-1, 2).T // 3
        length = np.linalg.norm(points[pairs[:, 1]]-points[pairs[:, 0]], axis=1)
        cost = np.round(length*10000+1).astype(int)
        n = len(ids)
        a, b = np.where(take[ids])[0], np.where(leave[ids])[0]
        assert not np.intersect1d(a, b).size
        cap = coo_matrix((np.r_[cost, cost, np.full(len(a)+len(b), 100000)],
                          (np.r_[left, right, a*0+n, b], np.r_[right, left, a, b*0+n+1])),
                         shape=(n+2, n+2)).tocsr()
        residual = cap-maximum_flow(cap, n, n+1).flow
        inside = breadth_first_order(residual, n, return_predecessors=False)
        group[ids[inside[1:]]] = dest

    steel = (z > -.121) | ((y < .23) & (side < .093)) | ((y < .58) & (z > -.24)) | ((y < .8) & (z > -.21))
    suit = (z < -.407) | ((side > .138) & (z < -.293)) | ((y > .78) & (side > .14) & (z < -.218))
    split(0, 3, steel, suit & ~steel)
    split(3, 4, y > .705, y < .59)
    split(4, 5, y+z > 1.183, (y+z < .977) | (y < .817))
    split(3, 6, (x < -.226) & (y < .247), (x > -.183) | (y > .445))
    split(3, 7, (x > .226) & (y < .247), (x < .183) | (y > .445))
    split(3, 8, (z < -.219) & (y < .247), (z > -.127) | (y > .445))
    # Place a hard seam along the inner face of the ammo box. Shared
    # vertices there would otherwise stretch from the glove to the shin.
    c, angle = FRAMES[1]
    loader = (pos[faces].mean(1)-c) @ Rotation.from_rotvec([0, angle, 0]).as_matrix().T
    u, h, v = ((loader-[.23, 0, .16]) @ Rotation.from_rotvec([0, .48, 0]).as_matrix().T).T
    split(1, 9, (h > .26) & (h < .594) & (u > -.054), (h < .24) | (h > .676) | (u < -.107))
    # Detach both gloves from the belt. Keep their upper-arm boundary
    # coincident by using the same weights on either side above the elbow.
    x, h, z = loader.T
    for side in (-1, 1):
        d = side*x
        take = (d > .193) & (h > .646) & (h < .865) & (z > .03)
        leave = (d < .135) | (h < .596) | (h > .97) | (z < -.008)
        split(1, 10+int(side > 0), take, leave)

    # The sloped slate sits left of the driver's origin in the imported
    # pose. Seed the screen and bevels separately to keep both gloves.
    c, angle = FRAMES[2]
    q = (pos[faces].mean(1)-c) @ Rotation.from_rotvec([0, angle, 0]).as_matrix().T
    x, h, z = q.T
    u = x+.112
    v = .77*(h-.939)+.638*(z-.210)
    d = -.638*(h-.939)+.77*(z-.210)-u*.044
    pad = (abs(u)<.081) & (abs(d)<.044)
    rim = (abs(u)<.133) & (abs(d)<.045) & (abs(v)>.088)
    high = (h>1.01) & (z>.22)
    bottom = pos[faces, 1].min(axis=1)
    take = ((pad | rim) & (h<1.062)) | high
    take &= (z>.126) & (h>.834) & (bottom>.82) & (abs(u)<.153)
    leave = (z<.126) | (h<.83) | (bottom<.82) | (h>1.07) | (abs(u)>.172) | (abs(d)>.057)
    glove = (h>.851) & (h<.947) & (abs(u)>.106)
    split(2, 12, take, (leave | glove)&~take)
    return group


def seal_props(pos, normal, uv, faces, group):
    # Trace only the three exposed cuts (shin and palms), ignoring unrelated
    # open edges on the source. Cap both the prop and the matching suit.
    _, first, welded = np.unique(pos.round(5), axis=0, return_index=True, return_inverse=True)
    points = pos[first]
    weld = welded.ravel()[faces]
    caps, labels = [], []
    for prop, operator in ((9, 1), (12, 2)):
        tri = weld[group == prop]
        edges = np.c_[tri.ravel(), np.roll(tri, -1, 1).ravel()]
        _, ids, counts = np.unique(np.sort(edges, axis=1), axis=0, return_index=True, return_counts=True)
        border = edges[ids[counts == 1]]
        following = dict(border)
        assert len(following) == len(border)
        while following:
            k = next(iter(following))
            loop = [k]
            while k in following:
                k = following.pop(k)
                loop.append(k)
            assert loop[-1] == loop[0]
            center = points[loop[:-1]].mean(axis=0)
            for a, b in zip(loop, loop[1:]):
                caps.extend([[points[b], points[a], center], [points[a], points[b], center]])
                labels.extend((prop, operator))
    caps = np.array(caps)
    normals = np.cross(caps[:, 1]-caps[:, 0], caps[:, 2]-caps[:, 0])
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    # Sample a dark grey patch of the same atlas, with independent UVs
    # and face normals so the edge of the original paint is preserved.
    seam = np.array([[.0217,.5404], [.0221,.5404], [.0219,.5408]])
    indices = np.arange(len(pos), len(pos)+3*len(caps)).reshape(-1, 3)
    return (np.vstack([pos, caps.reshape(-1, 3)]), np.vstack([normal, normals.repeat(3, axis=0)]),
            np.vstack([uv, np.tile(seam, (len(caps), 1))]), np.vstack([faces, indices]),
            np.r_[group, labels])


def ramp(x, lo, hi):
    u = np.clip((x-lo)/(hi-lo), 0, 1)
    return u*u*(3-2*u)


def slate_sleeves(p, tris):
    # The driver's fingers cross the body centreline and touch the vest
    # in projection. Below the armpits the detached arms are separate
    # connected components, so neither palm should follow the torso.
    points, weld = np.unique(p.round(5), axis=0, return_inverse=True)
    triangles = weld.ravel()[tris]
    lower = triangles[(points[triangles, 1] < .948).all(axis=1)]
    edges = lower.ravel(), np.roll(lower, 1, axis=1).ravel()
    graph = coo_matrix((np.ones(lower.size), edges), shape=(len(points),)*2)
    _, labels = connected_components(graph, directed=False)
    sleeves = np.zeros(len(p), dtype=int)
    for side, point in enumerate(((-.222, .91, .222), (.02, .92, .251))):
        seed = np.argmin(np.linalg.norm(points-point, axis=1))
        sleeves[labels[weld.ravel()] == labels[seed]] = 10+side
    return sleeves


def weights(i, p, pieces=None):
    x, y, z = p.T
    a = abs(x)
    w = np.zeros((len(x), len(BONES)))
    leg = 1-ramp(y, .611, .763)
    head = ramp(y, 1.092, 1.177) * (1-ramp(a, .080, .143))
    if i == 2:
        # Tie the ponytail to the skull.
        head[(y > 1.17) & (z < -.045)] = 1
    core = ramp(y, .733, .922)
    w[:, 0] = (1-core)*(1-leg)
    w[:, 1] = core*(1-head)
    w[:, 2] = head
    for s in (0, 1):
        b = 3+6*s
        hip, knee, foot, shoulder, elbow, hand = JOINTS[i][6*s:6*s+6]
        side = (x > 0) == bool(s)
        bend = ramp(y, knee[1]-.071, knee[1]+.072)
        ankle = 1-ramp(y, .072, .18)
        w[:, b] = leg*side*bend
        w[:, b+1] = leg*side*(1-bend-ankle)
        w[:, b+2] = leg*side*ankle
        sleeve = ramp(a, .116, .175) * ramp(y, .76, .855) * (1-ramp(y, 1.095, 1.176))
        if i == 0:
            sleeve = np.maximum(sleeve, ramp(z, .18, .25)*(y > .726)*(y < 1.012))
            lower = ramp(z, .112, .218)
            grip = ramp(z, .23, .29)
        elif i == 1:
            forearm = (pieces == 10+s).astype(float)
            sleeve = forearm+(sleeve-forearm)*ramp(y, .795, .849)
            lower = 1-ramp(y, .825, .956)
            grip = 1-ramp(y, .709, .82)
        else:
            lower = ramp(z, .019, .123) * (1-ramp(y, .915, 1.02)*(1-ramp(z, .12, .16)))
            grip = ramp(z, .111, .188)
            palm = (y>.825) & (y<1.) & (z>.167)
            side = np.where(palm, (x>-.112) == bool(s), side)
            sleeve = np.where(palm, 1., sleeve)
            if pieces is not None:
                forearm = pieces == 10+s
                side = np.where(pieces>=10, forearm, side)
                sleeve = np.where(forearm | palm, 1., sleeve*ramp(y, .872, .978))
        arm = sleeve*side
        w *= (1-arm[:, None])
        w[:, b+3] = arm*(1-lower)
        w[:, b+4] = arm*lower*(1-grip)
        w[:, b+5] = arm*lower*grip
    joints = np.argsort(-w, axis=1)[:, :4]
    values = np.take_along_axis(w, joints, axis=1)
    return joints, values/values.sum(1, keepdims=True)


def build():
    original, images, (pos, normal, uv, faces) = read()
    raw = bytearray()
    nodes, meshes, views, accessors, scene = [], [], [], [], []
    doc = dict(asset={'version':'2.0'}, scenes=[{'nodes':scene}], scene=0, nodes=nodes,
               meshes=meshes, skins=[], accessors=accessors, bufferViews=views, images=[],
               materials=original['materials'], samplers=original['samplers'], textures=[])
    doc['materials'][0].update(emissiveFactor=[1, 1, 1], emissiveTexture={'index':3})

    def store(data):
        raw.extend(bytes(-len(raw) % 4))
        views.append(dict(buffer=0, byteOffset=len(raw), byteLength=len(data)))
        raw.extend(data)
        return len(views)-1

    def accessor(data, fmt=5126, bounds=False):
        array = np.asarray(data, dtype={5126:'<f4', 5123:'<u2', 5121:'u1'}[fmt])
        kind = {1:'SCALAR', 2:'VEC2', 3:'VEC3', 4:'VEC4', 16:'MAT4'}[array.shape[1]]
        spec = dict(bufferView=store(array.tobytes()), componentType=fmt, type=kind, count=len(array))
        if bounds:
            spec.update(min=array.min(0).tolist(), max=array.max(0).tolist())
        accessors.append(spec)
        return len(accessors)-1

    for i, data in enumerate(images):
        doc['images'].append(dict(bufferView=store(data), mimeType='image/png'))
        doc['textures'].append(dict(sampler=0, source=i))

    group = parts(pos, faces)
    pos, normal, uv, faces, group = seal_props(pos, normal, uv, faces, group)
    names = (*NAMES, 'Mount', 'Trunnion', 'Tube', 'LegR', 'LegL', 'Spur', 'Case', 'Tablet')
    prop_owner = {'Case': 1, 'Tablet': 2}
    for i, name in enumerate(names):
        # Groups 10 and 11 are the mechanic's gloves, not standalone meshes.
        part = 12 if name == 'Tablet' else i
        ix, tris = np.unique(faces[group == part], return_inverse=True)
        pieces = np.ones(len(ix), dtype=int)
        if i == 1:
            for piece in (10, 11):
                extra, indices = np.unique(faces[group == piece], return_inverse=True)
                tris = np.concatenate([tris, indices+len(ix)])
                ix = np.concatenate([ix, extra])
                pieces = np.r_[pieces, np.full(len(extra), piece)]
        owner = prop_owner.get(name, i)
        center, angle = FRAMES[owner] if owner < 3 else (ORIGIN, 0)
        mat = Rotation.from_rotvec([0, angle, 0]).as_matrix()
        p = (pos[ix]-center) @ mat.T
        attr = dict(POSITION=accessor(p, bounds=True), NORMAL=accessor(normal[ix]@mat.T),
                    TEXCOORD_0=accessor(uv[ix]))
        node = dict(name=name, mesh=i)
        if i < 3:
            if i == 2:
                pieces = slate_sleeves(p, tris)
            ids, w = weights(i, p, pieces)
            attr.update(JOINTS_0=accessor(ids, 5121), WEIGHTS_0=accessor(w))
            rest = np.array([(0,.71,0), (0,.784,0), NECK[i], *JOINTS[i]])
            root = len(nodes)
            links = list(range(root+1, root+1+len(rest)))
            scene.append(root)
            # Preserve the source formation for GLB inspectors. The game
            # sets these same roots to the sampled roles on each frame.
            nodes.append(dict(name=name+'Rig', children=links,
                              translation=(np.array(center)-ORIGIN).tolist(),
                              rotation=Rotation.from_rotvec([0, -angle, 0]).as_quat().tolist()))
            for label, pivot in zip(BONES, rest):
                nodes.append(dict(name=name+label, translation=pivot.tolist()))
            inv = np.tile(np.eye(4), (len(rest), 1, 1))
            inv[:, 3, :3] = -rest
            doc['skins'].append(dict(skeleton=root, joints=links, inverseBindMatrices=accessor(inv.reshape(-1,16))))
            node['skin'] = i
        elif name in prop_owner:
            # Keep vertices in their operator's bind space for hand-driven
            # motion while retaining the formation in standalone GLB viewers.
            node.update(translation=(np.array(center)-ORIGIN).tolist(),
                        rotation=Rotation.from_rotvec([0, -angle, 0]).as_quat().tolist())
        prim = dict(attributes=attr, indices=accessor(tris.reshape(-1,1), 5123), material=0)
        meshes.append(dict(name=name, primitives=[prim]))
        scene.append(len(nodes))
        nodes.append(node)

    raw.extend(bytes(-len(raw) % 4))
    doc['buffers'] = [dict(byteLength=len(raw))]
    meta = json.dumps(doc, separators=(',', ':')).encode()
    meta += b' ' * (-len(meta) % 4)
    header = struct.pack('<4sIII4s', b'glTF', 2, 28+len(raw)+len(meta), len(meta), b'JSON')
    OUTPUT.parent.mkdir(exist_ok=True, parents=True)
    OUTPUT.write_bytes(header+meta+struct.pack('<I4s', len(raw), b'BIN\0')+raw)


if __name__ == '__main__':
    build()
