"""Common morph animation export for the selected Assimilator meshes.

Keep the original face order, split UVs, packed PBR images and custom glow map.
Poses are absolute positions in metres. The first pose is the default rest mesh.
"""
import json
from pathlib import Path
import struct

import numpy as np

ROOT = Path(__file__).resolve().parents[2]


def sample(keys, names):
    times = np.array([k[0] for k in keys], dtype=float)
    assert times[0] == 0 and np.all(np.diff(times) > 0)
    # Include the exact event boundaries, even for sub-frame releases.
    t = np.unique(np.r_[np.arange(0, times[-1], 1/60), times].astype('<f4'))
    weights = np.zeros((len(t), len(names)))
    for i, (key, target) in enumerate(zip(keys, keys[1:])):
        a, b = times[i:i+2].astype('<f4')
        mask = (t >= a) & (t < b)
        u = (t[mask]-a)/(b-a)
        if len(target) < 3 or target[2] != 'linear':
            u = u*u*(3.-2.*u)
        weights[mask, names.index(key[1])] = 1.-u
        weights[mask, names.index(target[1])] += u
    weights[-1, names.index(keys[-1][1])] = 1.
    assert np.allclose(weights.sum(1), 1.)
    return t, weights


class Source:
    def __init__(self, unit):
        self.folder = ROOT/'data/forces/同化者'/unit/'source'
        raw = (self.folder/'model_source.glb').read_bytes()
        end = 20 + struct.unpack_from('<I', raw, 12)[0]
        self.doc = json.loads(raw[20:end])
        self.blob = bytearray(raw[end+8:])
        self.primitive = self.doc['meshes'][0]['primitives'][0]
        attrs = self.primitive['attributes']
        self.points = self._read(attrs['POSITION'], '<f4', 3).astype(float)
        self.uv = self._read(attrs['TEXCOORD_0'], '<f4', 2).astype(float)
        self.faces = self._read(self.primitive['indices'], '<u2', 3).astype(np.int32)
        _, self.first, weld = np.unique(self.points, axis=0, return_index=True, return_inverse=True)
        self.weld = weld.ravel()

    def _read(self, i, fmt, cols):
        acc = self.doc['accessors'][i]
        view = self.doc['bufferViews'][acc['bufferView']]
        offset = view.get('byteOffset', 0) + acc.get('byteOffset', 0)
        return np.frombuffer(self.blob, fmt, view['byteLength']//np.dtype(fmt).itemsize,
                             offset).reshape(-1, cols).copy()

    def _append(self, data):
        start = len(self.blob)
        self.blob.extend(data)
        self.blob.extend(bytes(-len(self.blob) % 4))
        self.doc['bufferViews'].append(dict(buffer=0, byteOffset=start, byteLength=len(data)))
        return len(self.doc['bufferViews'])-1

    def _add(self, data, kind='VEC3', bounds=False):
        v = np.asarray(data, dtype='<f4')
        assert np.isfinite(v).all()
        acc = dict(bufferView=self._append(v.tobytes()), componentType=5126,
                   count=len(v), type=kind)
        if bounds:
            acc.update(min=np.atleast_1d(v.min(0)).tolist(), max=np.atleast_1d(v.max(0)).tolist())
        self.doc['accessors'].append(acc)
        return len(self.doc['accessors'])-1

    def _normals(self, v):
        a, b, c = v[self.faces].transpose(1, 0, 2)
        area = np.cross(b-a, c-a)
        summed = np.zeros((len(self.first), 3))
        for i in self.faces.T:
            np.add.at(summed, self.weld[i], area)
        return (summed/np.maximum(np.linalg.norm(summed, axis=1, keepdims=True), 1.e-12))[self.weld]

    def write(self, slug, poses, clips, markers=None, uv2=None, name='Body', overlay=None):
        markers = markers or {}
        doc = self.doc
        mesh = doc['meshes'][0]
        mesh['name'] = doc['nodes'][0]['name'] = name
        mesh['extras'] = {'targetNames': list(poses)}
        mesh['weights'] = [1.] + [0.]*(len(poses)-1)
        attrs = self.primitive['attributes']
        if uv2 is not None:
            assert uv2.shape == self.uv.shape
            attrs['TEXCOORD_1'] = self._add(uv2, 'VEC2')
        base = next(iter(poses.values()))
        normals = self._normals(base)
        for key, v in [('POSITION', base), ('NORMAL', normals)]:
            acc = doc['accessors'][attrs[key]]
            view = doc['bufferViews'][acc['bufferView']]
            start = view.get('byteOffset', 0)+acc.get('byteOffset', 0)
            data = v.astype('<f4').tobytes()
            assert len(data) == view['byteLength']
            self.blob[start:start+len(data)] = data
            if key == 'POSITION':
                acc.update(min=v.min(0).tolist(), max=v.max(0).tolist())
        targets = []
        for label, v in poses.items():
            assert v.shape == self.points.shape and np.isfinite(v).all(), label
            assert np.allclose(v, v[self.first[self.weld]], atol=2.e-5), label+' split seam'
            targets.append(dict(POSITION=self._add(v-base, bounds=True),
                                NORMAL=self._add(self._normals(v)-normals)))
        self.primitive['targets'] = targets
        for node, positions in markers.items():
            assert np.shape(positions) == (len(poses), 3)
            doc['scenes'][0]['nodes'].append(len(doc['nodes']))
            doc['nodes'].append(dict(name=node, translation=np.asarray(positions[0]).tolist()))
        doc['animations'] = []
        for clip, keys in clips.items():
            t, w = sample(keys, list(poses))
            if overlay is not None:
                overlay(clip, list(poses), t, w)
            time = self._add(t, 'SCALAR', True)
            outputs = [self._add(w.ravel(), 'SCALAR')]
            outputs.extend(self._add(w @ track) for track in markers.values())
            doc['animations'].append(dict(name=clip,
                samplers=[dict(input=time, output=out, interpolation='LINEAR') for out in outputs],
                channels=[dict(sampler=i, target=dict(node=i, path='translation' if i else 'weights'))
                          for i in range(len(outputs))]))
        tex = self._append((self.folder/'texture_emissive.png').read_bytes())
        doc['images'].append(dict(name='Glands', mimeType='image/png', bufferView=tex))
        doc['textures'].append(dict(sampler=0, source=len(doc['images'])-1))
        doc['materials'][0].update(emissiveTexture=dict(index=len(doc['textures'])-1),
                                   emissiveFactor=[.58,.64,.18])
        doc['buffers'][0]['byteLength'] = len(self.blob)
        doc['asset']['generator'] = 'FightParty / '+name
        meta = json.dumps(doc, separators=(',', ':')).encode()
        meta += b' '*(-len(meta) % 4)
        out = ROOT/f'assets/models/assimilator_{slug}/assimilator_{slug}.glb'
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_bytes(struct.pack('<4sIII4s', b'glTF', 2, 28+len(meta)+len(self.blob), len(meta), b'JSON') +
                        meta + struct.pack('<I4s', len(self.blob), b'BIN\0') + self.blob)
        print(out.name, len(self.faces), 'triangles,', len(poses), 'shapes,', list(clips))
        return out
