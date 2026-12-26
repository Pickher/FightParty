"""Bind Expedition PBR meshes in source coordinates; bake standard glTF animations."""
from math import pi, tau, sin, cos
from pathlib import Path
import json
import struct
import numpy as np
from scipy.spatial.transform import Rotation

BASE = Path(__file__).resolve().parents[3]
NAMES = dict(demolisher='爆破手', medic='阵地医疗兵', pyro='纵火狂徒',
             tank='破阵战车', transport='防卫运输机', star='远征之星')
I = np.eye(3)


def rot(x=0., y=0., z=0.):
    return Rotation.from_euler('xyz', (x, y, z)).as_matrix()


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0., 1.)
    return t*t*(3.-2.*t)


class Rig:
    def __init__(self, key):
        self.key = key
        self.src = BASE / 'data/forces/远征军' / NAMES[key] / 'source'
        with (self.src / 'model_source.glb').open('rb') as f:
            magic, version, _, length, kind = struct.unpack('<4sIII4s', f.read(20))
            assert (magic, version, kind) == (b'glTF', 2, b'JSON')
            self.doc = json.loads(f.read(length))
            size, chunk = struct.unpack('<I4s', f.read(8))
            assert chunk == b'BIN\0'
            self.blob = bytearray(f.read(size))
        prim = self.doc['meshes'][0]['primitives'][0]
        self.attrs = prim['attributes']
        self.v, self.n, self.uv = [self.read(self.attrs[k]) for k in ('POSITION','NORMAL','TEXCOORD_0')]
        self.faces = self.read(prim['indices']).reshape(-1,3)
        self.bones = {}
        self.parent = {}
        self.sockets = {}
        self.clips = {}

    def read(self, i):
        acc = self.doc['accessors'][i]
        view = self.doc['bufferViews'][acc['bufferView']]
        dtype = {5126:'<f4', 5123:'<u2', 5125:'<u4'}[acc['componentType']]
        d = {'VEC3':3,'SCALAR':1,'VEC2':2}[acc['type']]
        offset = view.get('byteOffset',0) + acc.get('byteOffset',0)
        return np.frombuffer(self.blob,dtype,count=acc['count']*d,offset=offset).reshape(-1,d).copy()

    def bone(self, name, parent, pos):
        assert name not in self.bones and (parent in self.bones or not self.bones and parent is None)
        self.bones[name] = np.array(pos, dtype=float)
        self.parent[name] = parent

    def socket(self, name, bone, pos):
        assert bone in self.bones and name not in self.sockets
        self.sockets[name] = (bone, np.array(pos,dtype=float))

    def weights(self, weights):
        assert weights.keys() <= self.bones.keys()
        w = np.zeros((len(self.v),len(self.bones)))
        for i,k in enumerate(self.bones):
            w[:,i] = weights.get(k,0.)
        w = np.maximum(w,0.)
        idx = np.argsort(-w,axis=1,kind='stable')[:,:4]
        self.joints = idx.astype('u1')
        values = np.take_along_axis(w,idx,axis=1)
        norm = values.sum(axis=1,keepdims=True)
        if not (norm > 1e-9).all():
            raise ValueError(f'{self.key}: {(norm <= 1e-9).sum()} unweighted vertices')
        self.blend = values / norm

    def clip(self, name, seconds, sample):
        assert name not in self.clips and seconds > 0
        self.clips[name] = (seconds,sample)

    def transforms(self, pose):
        if pose.keys() - self.bones.keys():
            raise KeyError(pose.keys()-self.bones.keys())
        frames = {}
        for name, rest in self.bones.items():
            prop = pose.get(name,I)
            R, d = prop if isinstance(prop,tuple) else (prop,0.)
            parent = self.parent[name]
            frames[name] = (R, rest - self.bones.get(parent, 0.) + d)
        return frames

    def split(self, labels):
        """Split shared vertices along labelled face boundaries, preserving source UVs."""
        pairs = np.column_stack((self.faces.ravel(),np.repeat(np.asarray(labels),3)))
        unique, inv = np.unique(pairs,axis=0,return_inverse=True)
        keep = unique[:,0].astype(int)
        self.v,self.n,self.uv = self.v[keep], self.n[keep], self.uv[keep]
        self.faces = inv.reshape(-1,3)
        return unique[:,1]

    def _view(self, data):
        self.blob.extend(bytes(-len(self.blob)%4))
        view = dict(buffer=0,byteOffset=len(self.blob),byteLength=len(data))
        self.blob.extend(data)
        self.doc['bufferViews'].append(view)
        return len(self.doc['bufferViews'])-1

    def _block(self, values, kind, dtype='<f4', bounds=False):
        arr = np.asarray(values,dtype=dtype)
        assert np.isfinite(arr).all()
        acc = dict(bufferView=self._view(arr.tobytes()), type=kind,
                   componentType={'<f4':5126,'<u2':5123,'u1':5121}[dtype],count=len(arr))
        if bounds:
            a=arr.reshape(len(arr),-1)
            acc.update(min=a.min(0).tolist(),max=a.max(0).tolist())
        self.doc['accessors'].append(acc)
        return len(self.doc['accessors'])-1

    def _geometry(self):
        doc = self.doc
        images = []
        for im in doc['images']:
            view = doc['bufferViews'][im['bufferView']]
            start = view.get('byteOffset',0)
            images.append(self.blob[start:start+view['byteLength']])
        self.blob = bytearray()
        doc['accessors'],doc['bufferViews'] = [],[]
        for im,data in zip(doc['images'],images):
            im['bufferView'] = self._view(data)
        emission = (self.src/'texture_emissive.png').read_bytes()
        doc['images'].append(dict(mimeType='image/png',bufferView=self._view(emission)))
        doc['textures'].append(dict(source=len(doc['images'])-1))
        doc['materials'][0].update(emissiveTexture=dict(index=len(doc['textures'])-1),
                                    emissiveFactor=[1.,1.,1.])
        assert self.faces.max() < len(self.v) <= 65535 and len(self.bones)<256
        self.attrs.update(POSITION=self._block(self.v,'VEC3',bounds=True),
                          NORMAL=self._block(self.n,'VEC3'),
                          TEXCOORD_0=self._block(self.uv,'VEC2'),
                          JOINTS_0=self._block(self.joints,'VEC4','u1'),
                          WEIGHTS_0=self._block(self.blend,'VEC4'))
        doc['meshes'][0]['primitives'][0]['indices'] = self._block(self.faces.ravel(),'SCALAR','<u2')

    def save(self):
        doc = self.doc
        self._geometry()
        doc['asset']['generator'] = 'FightParty / Expedition'
        doc['scene'] = 0
        doc['scenes'] = [dict(nodes=[0,1])]
        doc['nodes'] = nodes = [dict(name=self.key,mesh=0,skin=0)]
        idx = {k:i for i,k in enumerate(self.bones,1)}
        inv = np.tile(np.eye(4),(len(idx),1,1))
        # Spawn the viewer in an actual idle stance even before starting a clip.
        rest = self.transforms(self.clips['idle'][1](0.))
        for k,i in idx.items():
            inv[i-1,3,:3] = -self.bones[k]
            a,x = rest[k]
            nodes.append(dict(name=k,rotation=Rotation.from_matrix(a).as_quat().tolist(),translation=x.tolist()))
            if self.parent[k]:
                nodes[idx[self.parent[k]]].setdefault('children',[]).append(i)
        for socket,(k,loc) in self.sockets.items():
            nodes[idx[k]].setdefault('children',[]).append(len(nodes))
            nodes.append(dict(name=socket,translation=(loc-self.bones[k]).tolist()))
        doc['skins'] = [dict(name=self.key+'_rig',skeleton=1,joints=list(idx.values()),
                             inverseBindMatrices=self._block(inv,'MAT4'))]
        doc['animations'] = []
        for name,(length,fn) in self.clips.items():
            count = max(32,round(40*length))
            data = dict(name=name,samplers=[],channels=[])
            time = self._block(np.linspace(0,length,count+1),'SCALAR',bounds=True)
            endpoints = self._block([0,length],'SCALAR',bounds=True)
            frames = [self.transforms(fn(i/count)) for i in range(count+1)]
            for k,i in idx.items():
                mats = np.array([f[k][0] for f in frames])
                qs = Rotation.from_matrix(mats).as_quat()
                for j in range(1,len(qs)):
                    if qs[j-1] @ qs[j] < 0:
                        qs[j] *= -1
                offsets = np.array([f[k][1] for f in frames])
                for prop,values,fmt in [('translation',offsets,'VEC3'),('rotation',qs,'VEC4')]:
                    # Bake constant tracks if any clip moves this property; reset after e.g. a fall.
                    steady = np.allclose(values,values[0],atol=1.e-7)
                    if steady:
                        values = values[[0,-1]]
                    data['channels'].append(dict(sampler=len(data['samplers']),target=dict(node=i,path=prop)))
                    data['samplers'].append(dict(input=endpoints if steady else time,output=self._block(values,fmt),interpolation='LINEAR'))
            assert data['channels'], name
            doc['animations'].append(data)
        self.blob.extend(bytes(-len(self.blob)%4))
        doc['buffers'] = [dict(byteLength=len(self.blob))]
        meta = json.dumps(doc,separators=(',',':')).encode()
        meta += b' '*(-len(meta)%4)
        path = BASE/'assets/models'/('expedition_'+self.key)/('expedition_'+self.key+'.glb')
        path.parent.mkdir(exist_ok=True,parents=True)
        with path.open('wb') as out:
            out.write(struct.pack('<4sIII4s',b'glTF',2,28+len(meta)+len(self.blob),len(meta),b'JSON'))
            out.write(meta)
            out.write(struct.pack('<I4s',len(self.blob),b'BIN\0'))
            out.write(self.blob)
        print(path.name, len(self.v), 'vertices,', len(idx), 'joints,', list(self.clips))
        return path
