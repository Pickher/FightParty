"""Solid modeling helpers for expedition equipment (+X forward, +Y up).

All dimensions are full widths except the radii of tubes and loft sections.
Equipment uses a PBR palette and one mesh per articulated joint.
"""
from collections import defaultdict
from itertools import product
import numpy as np
from scipy.spatial.transform import Rotation
from rigid_glb import Rig, matrix

PALETTE = {
    "ink": "111925", "rubber": "222734", "cloth": "394455", "steel": "657689",
    "edge": "adc3ce", "ivory": "dfd8c3", "white": "fff8e7", "orange": "ed6030",
    "red": "af3632", "amber": "ffb526", "teal": "247475", "blue": "246bad",
    "glass": "102e44", "cyan": "54f5ff", "lamp": "ffb633",
}


def material(name, color):
    rgb = (np.array(list(bytes.fromhex(color.lstrip("#")))) / 255.) ** 2.2
    metal, rough = {
        "cloth": (.03, .86), "rubber": (.04, .68), "ink": (.36, .45),
        "steel": (.67, .34), "edge": (.76, .28), "glass": (.53, .16),
        "cyan": (.12, .22), "lamp": (.07, .21),
    }.get(name, (.27, .4))
    entry = {"name": name, "pbrMetallicRoughness": {"baseColorFactor": [*rgb, 1.],
             "roughnessFactor": rough, "metallicFactor": metal}}
    if name in ("cyan", "lamp"):
        entry["emissiveFactor"] = (rgb * .92).tolist()
    return entry


def rotate(points, rot):
    if rot is None:
        return np.array(points)
    r = np.asarray(rot)
    if r.shape == (3,):
        r = Rotation.from_euler("xyz", r).as_matrix()
    return np.asarray(points) @ r.T


def norm(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1.e-12)


class Kit:
    def __init__(self, name, colors=None):
        palette = {**PALETTE, **(colors or {})}
        self.ids = {key: i for i, key in enumerate(palette)}
        self.rig = Rig([material(*pair) for pair in palette.items()], name)
        self.parts = defaultdict(list)

    def joint(self, name, parent, world_xyz):
        self.rig.node(name, parent, matrix(world_xyz))
        return name

    def geo(self, joint, paint, points, faces, smooth=False):
        points = np.asarray(points, float)
        indices = np.array([(f[0], a, b) for f in faces for a, b in zip(f[1:], f[2:])])
        p = points[indices]
        n = np.cross(p[:, 1]-p[:, 0], p[:, 2]-p[:, 0])
        ok = np.linalg.norm(n, axis=1) > 1.e-12
        if not np.any(ok):
            return
        if smooth:
            normals = np.zeros_like(points)
            for i in range(3):
                np.add.at(normals, indices[:, i], norm(n))
            normals = norm(normals)[indices]
        else:
            normals = np.broadcast_to(norm(n)[:, None], p.shape)
        self.parts[joint].append((np.concatenate([p[ok], normals[ok]], axis=-1), self.ids[paint]))

    def box(self, joint, paint, center, size, bevel=0., rot=None):
        half = np.asarray(size)*.5
        b = min(bevel, min(half)*.92)
        # Eight clipped corners form planar panels, edge chamfers and corner triangles.
        points = np.array([np.array(s)*(half-b+b*np.eye(3)[axis])
                           for s in product((-1,1), repeat=3)
                           for axis in range(3 if b > 0 else 1)])
        faces = []
        for v in product((-1, 0, 1), repeat=3):
            k = sum(map(abs, v))
            if not k or (b <= 0. and k > 1):
                continue
            d = points @ v
            idx = np.where(d > d.max()-1.e-9)[0]
            delta = points[idx] - points[idx].mean(axis=0)
            x = norm(delta[0])
            y = np.cross(norm(np.array(v)), x)
            faces.append(idx[np.argsort(np.arctan2(delta @ y, delta @ x))])
        self.geo(joint, paint, rotate(points, rot)+center, faces)

    def tube(self, joint, paint, a, b, r, r2=None, n=10):
        axis = norm(np.subtract(b, a))
        x = norm(np.cross(axis, np.eye(3)[np.argmin(np.abs(axis))]))
        y = np.cross(axis, x)
        t = np.arange(n)*2*np.pi/n
        radial = np.outer(np.cos(t), x)+np.outer(np.sin(t), y)
        pts = np.vstack([a+radial*r, b+radial*(r if r2 is None else r2)])
        faces = [(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
        self.geo(joint, paint, pts, faces, True)
        self.geo(joint, paint, pts, [list(reversed(range(n))), list(range(n,2*n))])

    def loft(self, joint, paint, rows, n=12, power=.65):
        def arc(u):
            return np.sign(u)*np.abs(u)**power
        t = (np.arange(n)+.5)*2*np.pi/n
        x, z = arc(np.cos(t)), -arc(np.sin(t))
        pts = np.vstack([np.column_stack([cx+rx*x,np.full(n,y),cz+rz*z])
                         for cx,y,cz,rx,rz in rows])
        faces = [(i+j,i+(j+1)%n,i+n+(j+1)%n,i+n+j)
                 for i in range(0,len(pts)-n,n) for j in range(n)]
        self.geo(joint, paint, pts, faces, True)
        self.geo(joint, paint, pts, [list(reversed(range(n))), list(range(len(pts)-n,len(pts)))])

    def orb(self, joint, paint, center, size, rot=None, n=12, rings=8):
        u = np.arange(n)*2*np.pi/n
        pts = np.vstack([np.column_stack([np.cos(u)*np.cos(v), np.full(n,np.sin(v)),
                                         -np.sin(u)*np.cos(v)])
                         for v in np.linspace(-np.pi/2,np.pi/2,rings+1)])
        faces = [(i+j,i+(j+1)%n,i+n+(j+1)%n,i+n+j)
                 for i in range(0,len(pts)-n,n) for j in range(n)]
        self.geo(joint, paint, rotate(pts*np.asarray(size)*.5,rot)+center, faces, True)

    def write(self, path):
        total = 0
        for name, chunks in self.parts.items():
            geo = np.concatenate([v for v,_ in chunks])
            paint = np.concatenate([np.full(len(v),index) for v,index in chunks])
            total += len(geo)
            self.rig.mesh(name,geo,paint,self.rig.frames[name])
        self.rig.write(path)
        print(f"{path.name}  {total:,} triangles  {len(self.parts)} articulated parts")
