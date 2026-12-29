"""Rig the selected Mudtongue mesh in place. Python 3 and NumPy only.

The six sockets are part of the continuous skin. Keep the welded rim of
each socket in the mantle and move the horn relative to that moving rim.
"""
import json
from math import cos, sin, tau
from pathlib import Path
import struct

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'data/forces/同化者/泥中舌/source'
OUT = ROOT / 'assets/models/assimilator_mudtongue/assimilator_mudtongue.glb'
STRIDE = 1.10
STEPS = 16

# Half-open face ranges on the original mesh. Mirrored across the midline.
# The short secondary tines share a base with the middle pair.
HORNS = {
    'FrontL': [(21, 260)],
    'FrontR': [(260, 499)],
    'MiddleL': [(1136, 1418), (1424, 1425), (1428, 1459), (1476, 1496),
                (1991, 2004), (2357, 2361)],
    'MiddleR': [(583, 889), (4566, 4591), (4847, 4850), (4852, 4864), (5141, 5146)],
    'RearL': [(1543, 1717), (1726, 1729), (1731, 1750), (1777, 1787)],
    'RearR': [(914, 1084), (4029, 4050), (4277, 4292)],
}


def ease(x):
    x = np.clip(x, 0., 1.)
    return x*x*(3.-2.*x)


class Rig:
    def __init__(self, points, faces):
        self.rest = points
        unique, index, weld = np.unique(points, axis=0, return_index=True, return_inverse=True)
        self.weld = weld.ravel()
        welded = self.weld[faces]
        self.horns = []
        self.gates = np.zeros((len(points), 2))
        for i, ranges in enumerate(HORNS.values()):
            selected = np.zeros(len(faces), dtype=bool)
            for a, b in ranges:
                selected[a:b] = True
            shaft = np.unique(welded[selected])
            rim = np.intersect1d(shaft, welded[~selected])
            assert len(rim) == (13, 13, 14)[i//2]
            mask = np.isin(self.weld, np.setdiff1d(shaft, rim))
            root = unique[rim].mean(0)
            tip = index[shaft[unique[shaft, 1].argmax()]]
            axis = points[tip]-root
            # Split length from cross section. The ivory edge keeps its thickness.
            delta = points[mask]-root
            u = np.clip((delta @ axis)/(axis @ axis), 0., 1.)
            along = u[:, None]*axis
            self.gates[mask, 0] = ease(u/.18)
            self.gates[mask, 1] = u
            self.horns.append((mask, index[rim], tip, along, delta-along))

    def pose(self, *, horns=(.31,.26,.24), cock=0., arch=0., breath=0., sway=0.,
             phase=None, dent=0., drain=0., dry=0., flick=0.):
        x, y, z = self.rest.T
        mantle = ease(y/.27)
        tail = ease((.19-z)/1.1)
        # Pin the lip and tail to the ground. The two ends draw in as the
        # middle of the animal rises into a bow under the three pairs of spurs.
        bow = ease((.97-z)/.59)*ease((z+.85)/.85)
        ripple = np.sin(5.*z + 1.9*x)
        v = self.rest.copy()
        v[:, 0] *= 1.-.11*arch*bow-.075*breath+.40*drain-.32*dry
        v[:, 0] += (.07*mantle+.135*tail)*sway+.088*flick*tail
        v[:, 1] *= 1.+.14*breath+.06*sway*ripple
        v[:, 1] += arch*(.41*bow+.082*mantle*bow)+.048*abs(flick)*tail
        v[:, 2] *= 1.-.20*arch+.04*breath+.22*drain-.36*dry
        v[:, 2] += .062*arch*mantle + .034*breath*tail
        if phase is not None:
            # One compression wave travels from the broad end to the tail.
            f = tau*phase
            wave = f+3.95*z+.42*x
            q = (phase+.64*(z+.95)/1.9+.052*x) % 1.
            contact = ease((.26-y)/.23)
            stride = 0.65*STRIDE*(ease((q-.23)/.54)-q)
            lift = ease((.27-np.abs(q-.5))/.14)
            v[:, 0] += (.044+.104*tail)*np.sin(wave)
            v[:, 0] *= 1.+.083*np.cos(wave)
            v[:, 1] += .038*lift*contact + .15*y*np.cos(wave-.76)
            v[:, 2] += stride*contact+.06*np.sin(wave+.61)*(1.-contact)
        if dent:
            hit = np.exp(-((z-.24)/.5)**2-((x+.28)/.42)**2)
            v[:, 0] += dent*(.23*mantle+.088*hit)
            v[:, 1] *= 1.-.49*dent*hit
            v[:, 2] -= .22*dent*mantle
        if dry:
            v[:, 0] += .19*dry*tail
            v[:, 1] += (.018*np.sin(29.*z+7.*x)+.21*tail)*dry
            v[:, 2] += .18*dry*tail
        v[:, 1] *= 1.-.88*drain-.41*dry
        v[:, 1] -= v[:, 1].min()
        markers = []
        for i, (mask, rim, tip, along, cross) in enumerate(self.horns):
            row = i//2
            side = -1. if i%2 == 0 else 1.
            base = v[rim].mean(0)
            # The barbs lie back at rest and pivot into a slightly splayed
            # vertical fan before telescoping. Left and right yield to impact.
            tilt = np.deg2rad(cock*(68.,48.,29.)[row] + flick*(3.-row))
            roll = np.deg2rad(side*cock*(-12.,-19.,-9.)[row] - 6.*sway)
            rx = np.array([[1.,0.,0.],[0.,cos(tilt),-sin(tilt)],[0.,sin(tilt),cos(tilt)]])
            rz = np.array([[cos(roll),-sin(roll),0.],[sin(roll),cos(roll),0.],[0.,0.,1.]])
            length = horns[row]*(1.+side*.042*flick)
            width = .57+.45*ease(length/.79)+.28*ease((length-.79)/1.55)
            w = self.gates[mask, :1]
            # Leave a short sleeve at the rim so the narrowing barb never folds
            # backwards into the collar when the shaft retracts.
            if length<1.:
                u = self.gates[mask, 1:2]
                reach = .15+.85*length
                sleeve = np.maximum(0.,u-.105)/.895
                stretch = 1.-(1.-reach)*sleeve/np.maximum(w*u,1.e-7)
            else:
                stretch = length
            moved = base + (along*stretch + cross*width) @ (rz@rx).T
            v[mask] += w*(moved-v[mask])
            markers.append(v[tip])
        return v, np.array(markers)


def poses(rig):
    p = rig.pose
    tucked = (.085,.08,.07)
    yield 'Lurk', p()
    yield 'Listen', p(horns=(.57,.43,.32), sway=.87, breath=.92, flick=.47)
    yield 'Fan', p(horns=(.71,.60,.53), sway=.15, breath=.64, flick=-.51)
    yield 'Exhale', p(horns=(.27,.32,.38), sway=-.73, breath=-.59, flick=.4)
    for i in range(STEPS):
        phase = i/STEPS
        yield f'Swim{i:02}', p(horns=tucked, phase=phase, flick=.44*sin(tau*phase-.5))
    yield 'Coil', p(horns=tucked, breath=-1., sway=-.22, flick=.67)
    yield 'Surface', p(horns=(.35,.28,.20), breath=.72, arch=.15, cock=.26, flick=-.58)
    # Turn the barbs up under compression. All three pairs pass two thirds
    # of their vertical travel together, with the tail still catching up.
    yield 'Brace', p(horns=(.28,.25,.22), breath=-.96, arch=.085, cock=.49, flick=-.74)
    yield 'Raise', p(horns=(.57,.52,.48), arch=.28, breath=-.54, cock=.625, flick=-.64)
    yield 'Pierce', p(horns=(1.72,1.65,1.72), arch=.79, cock=.99, flick=.12)
    yield 'Strike', p(horns=(2.43,2.36,2.59), arch=1.04, cock=1., flick=.38)
    yield 'Set', p(horns=(2.24,2.24,2.44), arch=.82, cock=.975, flick=-.32)
    yield 'Quiver', p(horns=(2.32,2.30,2.50), arch=.94, cock=1., flick=.21)
    yield 'Fold', p(horns=(1.65,1.09,.65), arch=.70, cock=.81, flick=-.61)
    yield 'Sheathe', p(horns=(.37,.26,.14), arch=.28, cock=.43, breath=-.5, flick=.44)
    yield 'Dive', p(horns=tucked, arch=.04, breath=-.84, flick=-.64)
    yield 'Flinch', p(horns=(.49,.77,.32), dent=1., sway=.46, cock=.22, flick=.63)
    yield 'Roll', p(horns=(.27,.31,.29), dent=-.38, sway=-.72, breath=.41, flick=-.88)
    yield 'Shudder', p(horns=(.22,.24,.27), dent=.18, sway=.25, flick=.38)
    yield 'Seize', p(horns=(1.16,1.37,.71), arch=.57, cock=.42, sway=-1., flick=.86)
    yield 'List', p(horns=(.88,.36,.28), arch=.16, sway=1.25, dent=.44, flick=-.33)
    yield 'Leak', p(horns=tucked, drain=.53, sway=.56, flick=.38)
    yield 'Slip', p(horns=tucked, drain=1., sway=.64)
    yield 'Scald', p(horns=(.71,.89,.61), arch=.38, cock=.33, flick=-1., dry=.14)
    yield 'Curl', p(horns=(.51,.84,.37), arch=.68, sway=1.22, cock=.26, dry=.43, flick=.75)
    yield 'Wilt', p(horns=(.31,.63,.23), sway=-.43, dry=.74, flick=-.72)
    yield 'Husk', p(horns=(.23,.45,.26), sway=.49, dry=1., flick=.41)


CLIPS = {
    'idle': [(0.,'Lurk'),(.82,'Listen'),(1.32,'Fan'),(2.19,'Exhale'),(2.8,'Lurk')],
    'move': [(i*.1,f'Swim{i%STEPS:02}') for i in range(STEPS+1)],
    # At the 96 Hz import rate, eight frames drive the thrust and six lock
    # the tips at full reach before the mantle absorbs the recoil.
    'ambush': [(0.,'Lurk'),(.36,'Coil'),(.54,'Surface'),(64/96,'Brace'),(66/96,'Raise'),
               (70/96,'Pierce'),(72/96,'Strike'),(78/96,'Strike'),(.875,'Set'),
               (.97,'Quiver'),(1.27,'Set'),(1.49,'Fold'),(1.70,'Sheathe'),
               (1.91,'Dive'),(2.17,'Coil'),(2.8,'Lurk')],
    'hit': [(0.,'Lurk'),(.12,'Flinch'),(.32,'Roll'),(.54,'Shudder'),(.8,'Lurk')],
    'death': [(0.,'Lurk'),(.14,'Flinch'),(.39,'Seize'),(.69,'List'),(1.13,'Leak'),
              (1.65,'Slip'),(2.6,'Slip')],
    'burn': [(0.,'Lurk'),(.19,'Flinch'),(.42,'Scald'),(.69,'Seize'),(.92,'Scald'),
             (1.25,'Curl'),(1.62,'Wilt'),(1.86,'Curl'),(2.21,'Wilt'),(2.84,'Husk'),(3.4,'Husk')]
}


def samples(clip, names):
    keys = CLIPS[clip]
    t = np.unique(np.round(np.r_[np.arange(0.,keys[-1][0],1./60.),[a for a, _ in keys]],6))
    weights = np.zeros((len(t),len(names)))
    for (a, start), (b, end) in zip(keys,keys[1:]):
        mask = (t >= a) & (t < b)
        u = (t[mask]-a)/(b-a)
        if clip=='move' or end in ('Raise','Pierce','Strike','Fold','Sheathe'):
            w = u
        else:
            w = ease(u)
        weights[mask,names.index(start)] = 1.-w
        weights[mask,names.index(end)] += w
    weights[-1,names.index(keys[-1][1])] = 1.
    assert np.allclose(weights.sum(1),1.)
    return t, weights


def build():
    raw = (SOURCE/'model_source.glb').read_bytes()
    end = 20+struct.unpack_from('<I', raw, 12)[0]
    doc = json.loads(raw[20:end])
    blob = bytearray(raw[end+8:])
    mesh = doc['meshes'][0]
    primitive = mesh['primitives'][0]

    def read(index, fmt):
        acc = doc['accessors'][index]
        view = doc['bufferViews'][acc['bufferView']]
        offset = view.get('byteOffset', 0) + acc.get('byteOffset', 0)
        columns = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[acc['type']]
        return np.frombuffer(blob, fmt, acc['count']*columns, offset).reshape(-1, columns).copy()

    def append(data):
        start = len(blob)
        blob.extend(data)
        blob.extend(bytes(-len(blob) % 4))
        doc['bufferViews'].append(dict(buffer=0, byteOffset=start, byteLength=len(data)))
        return len(doc['bufferViews'])-1

    def add(array, kind, bounds=False):
        values = np.asarray(array, dtype='<f4')
        acc = dict(bufferView=append(values.tobytes()), componentType=5126,
                   count=len(values), type=kind)
        if bounds:
            acc.update(min=np.atleast_1d(values.min(0)).tolist(), max=np.atleast_1d(values.max(0)).tolist())
        doc['accessors'].append(acc)
        return len(doc['accessors'])-1

    attrs = primitive['attributes']
    points = read(attrs['POSITION'], '<f4').astype(float)
    faces = read(primitive['indices'], '<u2').reshape(-1, 3)
    if points.shape != (5395,3) or len(faces)!=6955 or 'targets' in primitive:
        raise ValueError('Recalibrate the six collars for the original Mudtongue mesh.')
    # Broad end forward (+Z), sole down. Keep the original UVs and PBR images.
    points *= [-1.,1.,-1.]
    for key, values in [('POSITION',points), ('NORMAL',read(attrs['NORMAL'], '<f4')*[-1.,1.,-1.])]:
        acc = doc['accessors'][attrs[key]]
        offset = doc['bufferViews'][acc['bufferView']].get('byteOffset',0)+acc.get('byteOffset',0)
        data = values.astype('<f4').tobytes()
        blob[offset:offset+len(data)] = data
        if key=='POSITION':
            acc.update(min=values.min(0).tolist(),max=values.max(0).tolist())
    rig = Rig(points,faces)
    def normals(v):
        a, b, c = v[faces].transpose(1, 0, 2)
        summed = np.zeros((rig.weld.max()+1, 3))
        area = np.cross(b-a, c-a)
        for i in faces.T:
            np.add.at(summed, rig.weld[i], area)
        return (summed/np.maximum(np.linalg.norm(summed, axis=1, keepdims=True), 1.e-9))[rig.weld]

    # UV2 stores the amount of exposed keratin and distance from the collar.
    attrs['TEXCOORD_1'] = add(rig.gates, 'VEC2')
    base = normals(points)
    table = dict(poses(rig))
    markers = np.array([m for v, m in table.values()])
    # Coincident positions split by UV seams must still meet after morphing.
    _, first = np.unique(rig.weld, return_index=True)
    for name, (v, _) in table.items():
        assert v[:, 1].min() >= -1.e-5 and np.isfinite(v).all(), name
        assert np.array_equal(v, v[first[rig.weld]]), name
    mesh['weights'] = [1.] + [0.]*(len(table)-1)
    mesh['extras'] = {'targetNames': list(table)}
    primitive['targets'] = [dict(POSITION=add(v-points, 'VEC3', True),
                                 NORMAL=add(normals(v)-base, 'VEC3')) for v, _ in table.values()]
    doc['nodes'][0]['name'] = mesh['name'] = 'Mudtongue'
    for i, name in enumerate(HORNS):
        doc['scenes'][0]['nodes'].append(len(doc['nodes']))
        doc['nodes'].append(dict(name=name, translation=markers[0,i].tolist()))
    doc['animations'] = []
    for clip in CLIPS:
        times, weights = samples(clip, list(table))
        time = add(times, 'SCALAR', True)
        outputs = [add(weights.ravel(), 'SCALAR')]
        outputs.extend(add(weights @ track, 'VEC3') for track in markers.transpose(1,0,2))
        doc['animations'].append(dict(name=clip,
            samplers=[dict(input=time, output=out, interpolation='LINEAR') for out in outputs],
            channels=[dict(sampler=i, target=dict(node=i, path='translation' if i else 'weights'))
                      for i in range(len(outputs))]))
    # Embed the artist's separate glow map so the portable GLB has no dependencies.
    tex = append((SOURCE/'texture_emissive.png').read_bytes())
    doc['images'].append(dict(name='Glands', mimeType='image/png', bufferView=tex))
    doc['textures'].append(dict(sampler=0, source=len(doc['images'])-1))
    doc['materials'][0].update(emissiveTexture=dict(index=len(doc['textures'])-1),
                               emissiveFactor=[.56,.43,.10])
    doc['buffers'][0]['byteLength'] = len(blob)
    doc['asset']['generator'] = 'FightParty / Mudtongue'
    meta = json.dumps(doc, separators=(',', ':')).encode()
    meta += b' '*(-len(meta) % 4)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(struct.pack('<4sIII4s', b'glTF', 2, 28+len(meta)+len(blob), len(meta), b'JSON') +
                    meta + struct.pack('<I4s', len(blob), b'BIN\0') + blob)
    print(OUT.name, len(faces), 'triangles,', len(table), 'shapes,', list(CLIPS))


if __name__ == '__main__':
    build()
