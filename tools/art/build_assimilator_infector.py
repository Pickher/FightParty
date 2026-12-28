"""Bind the chosen C mesh and bake absolute soft-body poses and an oral socket.

Run with Python 3, NumPy and SciPy. The glTF is +Y up, +Z forward. A shape
and its mouth marker always use the same interpolation coefficients.
"""
import json
from math import cos, sin, tau
from pathlib import Path
import struct

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial.transform import Rotation

from infector_caps import add_caps

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'data/forces/同化者/感染者/source'
OUT = ROOT / 'assets/models/assimilator_infector/assimilator_infector.glb'
JAW_PIVOT = np.array([-.006, .807, .604])
# Fitted to the glass below the two armoured caps.
TANKS = np.array([[-.1778, 1.280, -.0480], [.1694, 1.280, -.0531]])
AXES = np.array([[-.1457, .8931, .4257], [.1517, .9056, .3961]])
ORAL = np.array([-.006, .762, .802])
STRIDE = 1.10
STEPS = 16


def ease(x):
    x = np.clip(x, 0., 1.)
    return x*x*(3.-2.*x)


def turn(points, pivot, angles):
    rot = Rotation.from_euler('xyz', angles, degrees=True)
    return rot.apply(points-pivot) + pivot


def mix(a, b, weight):
    return a + (b-a)*weight[:, None]


class Creature:
    """Compute the armoured arches first. Fit the soft joints and hoses to them."""
    def __init__(self, points, faces):
        self.rest = points
        x, y, z = points.T
        # Isolate fittings by their UV islands. Carry the masks across duplicate
        # positions so bookkeeping seams never turn into actual cuts.
        a = faces.ravel()
        b = faces[:, [1, 2, 0]].ravel()
        edges = coo_matrix((np.ones(len(a)), (a, b)), shape=(len(points),)*2)
        _, island = connected_components(edges, directed=False)
        _, idx = np.unique(points, axis=0, return_inverse=True)
        self.weld = idx.ravel()

        def select(*seeds):
            ids = self.weld[np.isin(island, island[list(seeds)])]
            return np.isin(self.weld, ids)

        # Crimp the broken upper cylinders into the base collars. Keep the
        # nearby skull, spine and hose islands intact, including their UV seams.
        self.broken = points.copy()
        skull = select(3562, 4424)
        for center, axis in zip(TANKS, AXES):
            offset = points - center
            h = offset @ axis
            radial = offset - h[:, None]*axis
            mask = ((x*center[0] > .003) & (y > 1.145) & (z < .18) &
                    (np.linalg.norm(radial, axis=1) < .18) & ~skull)
            rim = -.116 + .035*np.sin(np.arctan2(radial[:, 0], radial[:, 2])*7.)
            crush = np.maximum(0., h-rim)
            stump = points - .97*crush[:, None]*axis
            stump -= radial*(.71*ease((h+.02)/.18))[:, None]
            self.broken[mask] = stump[mask]

        self.pipe = select(2879, 2666)
        self.ring = np.digitize(z[self.pipe], [.06, .13, .18, .25, .315, .38, .44, .49, .53])/9.
        metal = select(3114, 3059, 3406, 3408, 3869, 3870, 3882, 4068)
        self.jaw = ease((z-.535)/.146)*ease((.825-y)/.067)*ease((.146-np.abs(x+.006))/.052)
        self.jaw[metal] = 0.
        self.head = ease((z-.215)/.316)*ease((y-.46)/.103)
        self.head[metal] = 1.
        self.spine = ease((y-.245)/.581)
        self.spine *= 1.-ease((-z-.065)/.20)*ease((.755-y)/.16)
        # Hard collars on both ends. Only the neck below them may flex.
        self.spine[metal | self.pipe | (self.head > .99)] = 1.
        self.brush = ease((-z-.09)/.42)*ease((y-.29)/.14)*ease((.65-y)/.09)
        self.foot = np.clip((z+.945)/1.464, 0., 1.)

    def pose(self, *, spine=(0, 0, 0), shift=(0, 0, 0), skull=(0, 0, 0),
             jaw=-14, swell=0., slack=0., whisk=0., phase=None, fall=0., broken=False, dry=0.):
        x, y, z = self.rest.T
        foot = self.rest.copy()
        if phase is not None:
            # A pedal wave starts under the head. Cancel travel on the planted
            # portion. Lift only the portion rolling forward to take a new hold.
            q = (phase + .61*self.foot - .095 + .085*x) % 1.
            push = STRIDE*(ease((q-.235)/.53)-q)
            raised = ease((.28-np.abs(q-.5))/.16)
            base = ease((.46-y)/.36)
            foot[:, 2] += push*base + .064*np.sin(tau*phase+2.1*z)*(1.-base)
            foot[:, 1] += raised*base*.094 - .067*y*np.cos(tau*phase-1.17)
            foot[:, 0] *= 1.+.097*raised-.046*np.sin(tau*phase+1.6*z)
            foot[:, 1] -= foot[:, 1].min()
        # Flexible tendrils drag behind the main pressure wave.
        foot[:, 0] += .053*whisk*self.brush
        foot[:, 1] += .065*whisk*self.brush*np.sign(x)
        foot[:, 2] += .038*whisk*self.brush
        if fall:
            collapse = fall/78.
            foot[:, 0] += collapse*(.127*x+.16*ease(y/.38))
            foot[:, 1] *= 1.-.34*collapse
            foot[:, 2] += .09*z*collapse

        if dry:
            # The soft belly loses volume unevenly. Keep its sole planted and
            # draw the tail forward under the curling neck.
            folds = np.sin(34.*z + 6.*np.sin(10.*x) + y*21.)
            foot[:, 0] *= 1. - dry*(.29 + .052*folds)
            foot[:, 1] *= 1. - dry*(.55 + .095*folds)
            foot[:, 2] += dry*(-.38*z + .08 + .028*folds)

        def head(p):
            return turn(p, [0., 1.046, .445], skull)

        def torso(p):
            result = turn(p, [0., .385, .048], spine) + shift
            if fall:
                axis = np.array([.39, 0., -.921])
                pivot = np.array([0., .385, .048])
                result = Rotation.from_rotvec(axis*np.deg2rad(fall)).apply(result-pivot)+pivot
            return result

        rest = self.broken if broken else self.rest
        mandible = turn(rest, JAW_PIVOT, [jaw, 0., 0.])
        face = head(mix(rest, mandible, self.jaw))
        upper = mix(rest, face, self.head)
        throat = np.exp(-((y-.854)/.18)**2) * ease((z-.015)/.27) * (1.-self.head)
        upper[:, 2] += .068*swell*throat
        upper[:, 0] *= 1.+.19*swell*throat
        tube = self.rest[self.pipe]
        u = self.ring
        curved = mix(tube, head(tube), ease(u))
        bowed = np.sin(np.pi*u)**2
        curved[:, 0] += np.sign(tube[:, 0]) * .039*slack*bowed
        curved[:, 1] -= .081*slack*bowed
        upper[self.pipe] = curved
        world = torso(upper)

        # Keep the forming bead between the palate and the lowered jaw.
        marker = torso(head(turn(ORAL, JAW_PIVOT, [jaw*.52, 0., 0.])))
        markers = np.vstack([marker, torso(TANKS)])
        # Land on the lowest hard point of the jaw, then rebound. Never squash
        # the bottles against the floor or lift the planted belly to compensate.
        if fall or dry:
            lift = max(0., .002-world[self.spine > .94, 1].min())
            world[:, 1] += lift
            markers[:, 1] += lift
        return mix(foot, world, self.spine), markers


def poses(rig):
    # A level skull counterbalances the heavy pair of dorsal canisters.
    p = rig.pose
    yield 'Watch', p()
    yield 'ListenL', p(spine=(-2,-4,2), shift=(0,.038,0), skull=(-5,-10,-4), jaw=-8, whisk=.8, slack=.35)
    yield 'Taste', p(spine=(-4,-2,0), shift=(0,.053,0), skull=(1,-6,2), jaw=-17, whisk=-.28, slack=.12)
    yield 'ListenR', p(spine=(2,4,-2), shift=(0,-.018,0), skull=(-2,7,3), jaw=-5, whisk=-.74, slack=-.16)
    yield 'Exhale', p(spine=(1,2,-1), shift=(0,-.027,0), skull=(3,2,0), jaw=-13, whisk=.3, slack=.22)
    for i in range(STEPS):
        f = i/STEPS
        q = tau*f
        yield f'Pedal{i:02}', p(phase=f, spine=(4.5*sin(q), 4*cos(q+.3), 4.6*sin(q+.7)),
            shift=(.022*sin(q), -.087*sin(q+.17), .095*sin(q-1.41)),
            skull=(-4*sin(q-.36), -2.9*cos(q-.36), -2.8*sin(q+.12)),
            jaw=-12+3*sin(q-1.3), slack=.56*sin(q-1.91), whisk=.94*cos(q-.34))
    yield 'Brace', p(spine=(3,0,0), shift=(0,-.055,.01), skull=(7,0,0), jaw=-19, slack=.26, whisk=.27)
    yield 'Fill', p(spine=(-11,0,0), shift=(0,.035,-.036), skull=(8,0,0), jaw=-19, swell=1., whisk=.88)
    # Lift from the neck and skull together to clear the upper fang at launch.
    yield 'Aim', p(spine=(-12,0,0), shift=(0,.09,.022), skull=(-26,0,0), jaw=5, swell=.9, slack=.36, whisk=.44)
    yield 'Release', p(spine=(-6,0,0), shift=(0,.058,.143), skull=(-53,0,0), jaw=23, swell=.2, slack=-.73, whisk=-1.)
    yield 'Follow', p(spine=(4,0,0), shift=(0,.037,.143), skull=(-41,0,0), jaw=15, slack=-.67, whisk=-.69)
    yield 'PumpL', p(spine=(-8,-3,1), shift=(0,.022,.105), skull=(-49,1,-2), jaw=19,
                     swell=.76, slack=-.19, whisk=.88)
    yield 'PumpR', p(spine=(-5,3,-2), shift=(0,.053,.136), skull=(-52,-1,1), jaw=22,
                     swell=.36, slack=-.58, whisk=-.53)
    yield 'Kick', p(spine=(-5,0,0), shift=(0,.035,-.013), skull=(-1,0,0), jaw=4, slack=.7, whisk=.75)
    yield 'Swallow', p(spine=(3,0,0), shift=(0,-.04,0), skull=(9,0,0), jaw=-20, slack=.44, whisk=-.32)
    yield 'Reel', p(spine=(-13,12,9), shift=(-.036,-.043,-.022), skull=(-7,13,2), jaw=4, slack=-.33, whisk=-1.)
    yield 'Pitch', p(spine=(5,-6,-4), shift=(0,-.039,0), skull=(7,-5,-3), jaw=-17, slack=.89, whisk=.91)
    yield 'Shake', p(spine=(-2,3,3), skull=(1,2,2), jaw=-9, slack=.06, whisk=-.5)
    yield 'Spasm', p(spine=(-8,6,-3), shift=(0,.065,0), skull=(-11,10,-6), jaw=19, slack=.33, whisk=.7)
    yield 'Overload', p(spine=(-5,0,1), shift=(0,.113,0), skull=(-13,3,0), jaw=22,
                        swell=1., slack=-.4, whisk=1.)
    yield 'Burst', p(spine=(-5,0,1), shift=(0,.113,0), skull=(-13,3,0), jaw=22,
                     swell=1., slack=-.4, whisk=1., broken=True)
    for name, degrees, nod, twitch in [('List',17,0,.6),('Buckle',39,4,-.5),
            ('Tip',61,7,-.93), ('Land',78,5,.41), ('Bounce',71,2,.82),
            ('Rest',78,5,-.18), ('Twitch',77,4,.33)]:
        yield name, p(spine=(0,7,0), skull=(nod,4,-4), jaw=3+8*twitch,
                      fall=degrees, broken=True, slack=.47*twitch, whisk=twitch)

    # Fire death folds forward and contracts. The sealed tanks stay on the back.
    yield 'Flinch', p(spine=(6,-18,-10), shift=(0,-.023,0), skull=(-20,-14,9),
                      jaw=16, whisk=-1., slack=.3)
    yield 'Rear', p(spine=(-14,10,7), shift=(0,.074,0), skull=(-22,5,-12),
                    jaw=24, whisk=1., slack=-.54, dry=.08)
    yield 'Thrash', p(spine=(11,16,-8), skull=(9,7,9), jaw=6, whisk=-.88, slack=.77, dry=.19)
    yield 'Choke', p(spine=(-9,-6,6), shift=(0,.018,0), skull=(-18,-7,-5),
                     jaw=17, whisk=.71, slack=-.13, dry=.32)
    for name, amount, pitch, yaw, tilt, sag in [
            ('Fold',.5,28,17,-14,-.19), ('Curl',.68,49,17,-52,-.27),
            ('Sear',.8,46,17,-49,-.25), ('Cinder',.93,56,9,-75,-.32),
            ('Husk',1.,62,5,-82,-.35)]:
        yield name, p(spine=(pitch,yaw,tilt), shift=(-.22*amount,sag,-.59*amount),
                      skull=(9,21,5), jaw=-12, dry=amount, whisk=1.-amount, slack=amount*.57)


# Seconds are shared with the mouth and vessel tracks.
TIMELINES = {
    'idle': [(0.,'Watch'),(.74,'ListenL'),(1.07,'Taste'),(1.75,'ListenR'),(2.16,'Exhale'),(2.6,'Watch')],
    'move': [(i*.1, f'Pedal{i%STEPS:02}') for i in range(STEPS+1)],
    'spit': [(0.,'Watch'),(.19,'Brace'),(.50,'Fill'),(.63,'Aim'),(.72,'Release'),
             (.89,'PumpL'),(1.14,'PumpR'),(1.37,'Release'),(1.63,'PumpL'),(1.86,'PumpR'),
             (2.11,'PumpL'),(2.32,'Release'),(2.45,'Follow'),(2.64,'Kick'),
             (2.89,'Swallow'),(3.16,'Taste'),(3.4,'Watch')],
    'hit': [(0.,'Watch'),(.12,'Reel'),(.35,'Pitch'),(.57,'Shake'),(.8,'Watch')],
    'death': [(0.,'Watch'),(.13,'Reel'),(.34,'Spasm'),(.55,'Overload'),(.57,'Burst'),
              (.74,'List'),(.90,'Buckle'),(1.02,'Tip'),(1.12,'Land'),(1.26,'Bounce'),
              (1.46,'Rest'),(1.74,'Twitch'),(1.99,'Rest'),(2.8,'Rest')],
    'burn': [(0.,'Watch'),(.26,'Flinch'),(.55,'Rear'),(.86,'Thrash'),(1.16,'Choke'),
             (1.53,'Fold'),(1.94,'Curl'),(2.16,'Sear'),(2.59,'Cinder'),(3.36,'Husk'),(4.2,'Husk')]
}


def samples(clip, names):
    timeline = TIMELINES[clip]
    duration = timeline[-1][0]
    # Include every key explicitly, especially launch and first ground contact.
    t = np.unique(np.round(np.r_[np.linspace(0., duration, round(duration*60)+1),
                                 [k for k, _ in timeline]], 6))
    weights = np.zeros((len(t), len(names)))
    for (a, start), (b, end) in zip(timeline, timeline[1:]):
        ii = (t >= a) & (t < b)
        u = (t[ii]-a)/(b-a)
        if clip == 'move' or (clip == 'death' and end in ('Buckle','Tip','Land')):
            # Maintain traction and angular velocity instead of easing to rest
            # at every sample in the gait or during a fall.
            w = u
        elif clip == 'spit' and end in ('Aim', 'Release'):
            w = u*u if end == 'Aim' else u
        else:
            w = ease(u)
        weights[ii, names.index(start)] = 1.-w
        weights[ii, names.index(end)] += w
    weights[-1, names.index(timeline[-1][1])] = 1.
    assert np.allclose(weights.sum(1), 1.)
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

    points = read(primitive['attributes']['POSITION'], '<f4').astype(float)
    faces = read(primitive['indices'], '<u2').reshape(-1, 3)
    if points.shape != (7463, 3) or len(faces) != 8018 or 'targets' in primitive:
        raise ValueError('Recalibrate the jaw, piping and seams for the selected C mesh.')
    rig = Creature(points, faces)

    def normals(v):
        a, b, c = v[faces].transpose(1, 0, 2)
        summed = np.zeros((rig.weld.max()+1, 3))
        area = np.cross(b-a, c-a)
        for i in faces.T:
            np.add.at(summed, rig.weld[i], area)
        return (summed/np.maximum(np.linalg.norm(summed, axis=1, keepdims=True), 1.e-9))[rig.weld]

    # UV2 is a data channel. X follows fluid from both reservoirs to the
    # fittings, Y isolates the soft palate. Original UV0 stays untouched.
    x, y, z = points.T
    gates = np.zeros((len(points), 2))
    gates[rig.pipe, 0] = .12+.88*rig.ring
    gates[:, 1] = ease((z-.56)/.13)*ease((.112-np.abs(x+.006))/.055)*ease((.892-y)/.04)*ease((y+.61*z-1.115)/.06)
    primitive['attributes']['TEXCOORD_1'] = add(gates, 'VEC2')
    base = normals(points)
    table = dict(poses(rig))
    markers = np.array([m for v, m in table.values()])
    assert min(v[:, 1].min() for v, m in table.values()) >= -1.e-5
    mesh['weights'] = [1.] + [0.]*(len(table)-1)
    mesh['extras'] = {'targetNames': list(table)}
    primitive['targets'] = [dict(POSITION=add(v-points, 'VEC3', True),
                                 NORMAL=add(normals(v)-base, 'VEC3')) for v, _ in table.values()]
    doc['nodes'][0]['name'] = mesh['name'] = 'Infector'
    for i, name in enumerate(('Mouth', 'TankLeft', 'TankRight')):
        doc['scenes'][0]['nodes'].append(len(doc['nodes']))
        doc['nodes'].append(dict(name=name, translation=markers[0,i].tolist()))
    doc['animations'] = []
    for clip in TIMELINES:
        times, weights = samples(clip, list(table))
        time = add(times, 'SCALAR', True)
        outputs = [add(weights.ravel(), 'SCALAR')]
        outputs.extend(add(weights @ track, 'VEC3') for track in markers.transpose(1,0,2))
        doc['animations'].append(dict(name=clip,
            samplers=[dict(input=time, output=out, interpolation='LINEAR') for out in outputs],
            channels=[dict(sampler=i, target=dict(node=i, path='translation' if i else 'weights'))
                      for i in range(len(outputs))]))
    add_caps(doc, points, faces, read, add, append, table['Overload'][0])
    # Embed the artist's separate glow map so the portable GLB has no dependencies.
    tex = append((SOURCE/'texture_emissive.png').read_bytes())
    doc['images'].append(dict(name='Reservoirs', mimeType='image/png', bufferView=tex))
    doc['textures'].append(dict(sampler=0, source=len(doc['images'])-1))
    doc['materials'][0].update(emissiveTexture=dict(index=len(doc['textures'])-1),
                               emissiveFactor=[.26, .38, .16])
    doc['buffers'][0]['byteLength'] = len(blob)
    doc['asset']['generator'] = 'FightParty / Infector C'
    meta = json.dumps(doc, separators=(',', ':')).encode()
    meta += b' '*(-len(meta) % 4)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(struct.pack('<4sIII4s', b'glTF', 2, 28+len(meta)+len(blob), len(meta), b'JSON') +
                    meta + struct.pack('<I4s', len(blob), b'BIN\0') + blob)
    print(OUT.name, len(faces), 'triangles,', len(table), 'shapes,', list(TIMELINES))


if __name__ == '__main__':
    build()
