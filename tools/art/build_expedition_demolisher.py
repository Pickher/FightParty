"""Bind the expedition demolisher's original PBR mesh, then bake a low-altitude drop.
The root is the moving floor plane. Drop time zero is 0.8 seconds into the clip.
"""
import json
from math import cos, sin, pi
import struct

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial.transform import Rotation

from build_expedition_assault import PROJECT, I, X, Y, Z, align, load, rot, smooth, unit

SOURCE = PROJECT / 'data/forces/远征军/爆破手/source/model_source.glb'
OUTPUT = PROJECT / 'assets/models/expedition_demolisher/expedition_demolisher.glb'
SIDES = [('L', -1), ('R', 1)]
REST = {}
PARENTS = {}


def bone(name, parent, pivot):
    REST[name] = np.array(pivot, float)
    PARENTS[name] = parent


bone('Root', None, (0, 0, 0))
bone('Hips', 'Root', (-.025, 1.19, 0))
bone('Chest', 'Hips', (.00, 1.30, 0))
for side, sign in SIDES:
    bone('Thigh'+side, 'Hips', (-.025, 1.17, .294*sign))
    bone('Shin'+side, 'Thigh'+side, (.135, .785, .382*sign))
    bone('Boot'+side, 'Shin'+side, (.045, .296, .475*sign))
    bone('Upper'+side, 'Chest', (-.017, 1.797, .565*sign))
    bone('Gauntlet'+side, 'Upper'+side, (-.002, 1.49, .798*sign))


def weights(points, faces):
    """Separate launchers from flared hip guards by connectivity below the elbows.
    Weld only in this temporary graph: retain the UV seams in the delivered mesh.
    """
    x, y, z = points.T
    weld = np.unique(points.round(4), axis=0, return_inverse=True)[1].ravel()
    lower = weld[faces[np.all(y[faces] < 1.55, axis=1)]]
    graph = coo_matrix((np.ones(lower.size), (lower.ravel(), np.roll(lower, 1, 1).ravel())),
                       shape=(weld.max()+1,)*2)
    labels = connected_components(graph, directed=False)[1][weld]
    guns = np.isin(labels, labels[[z.argmin(), z.argmax()]])
    assert 2100 < guns.sum() < 2600
    arm = np.where(y < 1.55, guns, smooth(.45, .58, abs(z)))
    arm *= 1. - .65*smooth(1.62, 1.84, y)
    torso = smooth(1.16, 1.425, y) * (1-arm)
    legs = smooth(1.255, 1.065, y) * (1 - smooth(.82, 1.0, y) * smooth(.21, .10, abs(z))) * (1-arm)
    legs = np.minimum(legs, 1-arm-torso)
    w = {'Root':np.zeros_like(x), 'Hips':1-arm-torso-legs, 'Chest':torso}
    for side, sign in SIDES:
        half = (z * sign > 0)
        elbow = smooth(1.625, 1.423, y - .26*x - .43*(abs(z)-.795))
        w['Upper'+side] = half * arm * (1-elbow)
        w['Gauntlet'+side] = half * arm * elbow
        knee = smooth(.885, .7, y-.08*x)
        boot = smooth(.425, .236, y)
        w['Thigh'+side] = half * legs * (1-knee)
        w['Shin'+side] = half * legs * knee * (1-boot)
        w['Boot'+side] = half * legs * boot
    atlas = np.column_stack([w[k] for k in REST])
    assert np.allclose(atlas.sum(1), 1)
    indices = np.argsort(-atlas, axis=1)[:, :4]
    influence = np.take_along_axis(atlas, indices, axis=1).clip(0, 1)
    return indices.astype('u1'), (influence / influence.sum(1, keepdims=True)).astype('<f4')


def leg(pose, side, sign, target, boot):
    """Solve each leg from its hip to the planted ankle; allow knees to open out."""
    a, b, c = ['Thigh'+side, 'Shin'+side, 'Boot'+side]
    start = pose['Hips'][0] + REST[a] - REST['Hips']
    upper, lower = REST[b] - REST[a], REST[c] - REST[b]
    d = np.linalg.norm(target-start)
    assert d < np.linalg.norm(upper) + np.linalg.norm(lower)
    axis = (target-start)/d
    pole = X + Z * (.22*sign)
    along = (upper@upper-lower@lower + d*d) / (2*d)
    knee = axis*along + unit(pole-axis*(pole@axis))*np.sqrt(upper@upper-along*along)
    pose[a] = (start, align(upper, knee))
    pose[b] = (start+knee, align(lower, target-start-knee))
    pose[c] = (target, boot)


def sample(t):
    # Braced descent, fast compression, delayed inertia in the heavy arm cannons,
    # then a small rebound on the way back to firing stance.
    tuck = smooth(-.79, -.45, t) * smooth(-.025, -.372, t)
    load = smooth(-.072, .156, t) * smooth(.72, .19, t)
    torso = smooth(-.043, .203, t) * smooth(.772, .235, t)
    bounce = smooth(.39, .65, t) * smooth(.82, .65, t)
    hips = REST['Hips'] + X*(-.192*load-.047*tuck) + Y*(-.245*load-.054*tuck+.009*bounce)
    lean = rot(z=-.037-.262*torso-.102*tuck+.021*bounce)
    chest = hips + REST['Chest']-REST['Hips']
    pose = {'Root':(np.zeros(3), I), 'Hips':(hips, I), 'Chest':(chest, lean)}
    for side, sign in SIDES:
        air = smooth(.0, -.34, t)
        ankle = REST['Boot'+side] + X*sign*(.064+.089*air)
        ankle += air * (Y*(.113-.044*sign) - Z*.101*sign)
        leg(pose, side, sign, ankle, rot(z=-air*(.077-.037*sign)))
        shoulder = chest + lean @ (REST['Upper'+side] - REST['Chest'])
        arm = rot(x=sign*(-.065+.185*load-.10*tuck), z=.215-.25*torso-.122*tuck)
        pose['Upper'+side] = (shoulder, arm)
        elbow = shoulder + arm @ (REST['Gauntlet'+side]-REST['Upper'+side])
        sag = smooth(.025, .224, t) * smooth(.66, .242, t)
        elevation = -.36-.44*sag+.185*tuck+.067*sign
        gun = align(np.array([.21,-.517,.183*sign]),
                    np.array([cos(elevation),sin(elevation),-.127*sign]))
        pose['Gauntlet'+side] = (elbow, gun)
    return pose


def local(absolute):
    values = {}
    for name, parent in PARENTS.items():
        origin, basis = absolute[name]
        if parent:
            pivot, axes = absolute[parent]
            origin = axes.T @ (origin-pivot)
            basis = axes.T @ basis
        values[name] = (origin, Rotation.from_matrix(basis).as_quat())
    return values


def build():
    doc, data = load(SOURCE)
    nodes = doc['nodes']
    attrs = doc['meshes'][0]['primitives'][0]['attributes']
    assert attrs['POSITION'] == 0 and doc['accessors'][0]['count'] == 9985 and len(nodes) == 1

    def read(i, dtype, width):
        view = doc['bufferViews'][doc['accessors'][i]['bufferView']]
        return np.frombuffer(data, dtype, view['byteLength']//np.dtype(dtype).itemsize,
                             view.get('byteOffset', 0)).reshape(-1,width)

    def buffer(raw):
        data.extend(bytes(-len(data)%4))
        doc['bufferViews'].append(dict(buffer=0, byteOffset=len(data), byteLength=len(raw)))
        data.extend(raw)
        return len(doc['bufferViews'])-1

    def store(arr, kind):
        entry = dict(bufferView=buffer(arr.tobytes()), componentType=5121 if arr.dtype == 'u1' else 5126,
                     count=len(arr), type=kind)
        if kind == 'SCALAR':
            entry.update(min=[float(arr.min())], max=[float(arr.max())])
        doc['accessors'].append(entry)
        return len(doc['accessors'])-1

    def bind():
        p, n = read(0,'<f4',3), read(1,'<f4',3)
        p[:] = (p@rot(y=pi/2).T) * (2.25/p[:,1].max())
        n[:] = n@rot(y=pi/2).T
        doc['accessors'][0].update(min=p.min(0).tolist(),max=p.max(0).tolist())
        return weights(p, read(3,'<u2',3))

    indices, influence = bind()
    attrs['JOINTS_0'] = store(indices, 'VEC4')
    attrs['WEIGHTS_0'] = store(influence, 'VEC4')
    view = buffer(SOURCE.with_name('texture_emissive.png').read_bytes())
    doc['images'].append(dict(bufferView=view, mimeType='image/png', name='Reactor'))
    doc['textures'].append(dict(sampler=0, source=len(doc['images'])-1))
    doc['materials'][0].update(emissiveTexture=dict(index=len(doc['textures'])-1), emissiveFactor=[.7]*3)
    doc['asset']['generator'] = 'FightParty / expedition demolisher'
    doc['scenes'] = [{'nodes':[0,1]}]
    nodes[0] = dict(name='Demolisher', mesh=0, skin=0)
    ids = {name:i for i,name in enumerate(REST,1)}
    inverse = np.tile(np.eye(4,dtype='<f4'), (len(REST),1,1))
    rest = local(sample(.82))
    for i, (k, location) in enumerate(REST.items()):
        inverse[i,3,:3] = -location
        p,q = rest[k]
        nodes.append(dict(name=k,translation=p.tolist(),rotation=q.tolist()))
        if PARENTS[k]:
            nodes[ids[PARENTS[k]]].setdefault('children',[]).append(ids[k])
    doc['skins'] = [dict(name='Exosuit',skeleton=1,joints=list(ids.values()),inverseBindMatrices=store(inverse,'MAT4'))]
    clip = dict(name='drop', samplers=[], channels=[])
    times = np.linspace(0, 1.62, 163, dtype='<f4')
    stamp = store(times, 'SCALAR')
    frames = [local(sample(float(t)-.8)) for t in times]
    for k, index in ids.items():
        for j, path in enumerate(('translation','rotation')):
            values = np.array([f[k][j] for f in frames],dtype='<f4')
            if j:
                for u in range(1,len(values)):
                    if values[u-1]@values[u]<0:
                        values[u] *= -1
            if np.max(np.abs(values-values[0])) < 1e-5:
                continue
            clip['channels'].append(dict(sampler=len(clip['samplers']),target=dict(node=index,path=path)))
            clip['samplers'].append(dict(input=stamp,output=store(values,'VEC4' if j else 'VEC3'),interpolation='LINEAR'))
    doc['animations'] = [clip]
    data.extend(bytes(-len(data)%4))
    doc['buffers'][0]['byteLength'] = len(data)
    meta = json.dumps(doc,separators=(',',':')).encode()
    meta += b' '*(-len(meta)%4)
    OUTPUT.parent.mkdir(exist_ok=True)
    OUTPUT.write_bytes(struct.pack('<4sIII4s',b'glTF',2,28+len(meta)+len(data),len(meta),b'JSON')
                       + meta + struct.pack('<I4s',len(data),b'BIN\x00') + data)
    print(OUTPUT, OUTPUT.stat().st_size, 'bytes')


if __name__ == '__main__':
    build()
