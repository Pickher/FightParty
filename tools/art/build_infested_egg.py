"""重建感染卵的单网格 GLB。依赖 Python 3 与 NumPy，无需外置贴图。

Y 轴朝上。COLOR_0 储存线性颜色，UV.x 标明壳瓣朝向，UV.y 区分外壳与内囊。
保持这个布局即可用 infested_egg.gdshader 逐瓣打开外壳。
"""
import json
import struct
from math import cos, pi, sin, tau
from pathlib import Path

import numpy as np

OUTPUT = Path(__file__).resolve().parents[2] / "assets/models/infested_terran/infested_egg.glb"
vertices, colors, uv, faces = [], [], [], []


def part(steps, sides, sample, sector=None):
    """沿纵轴连接椭圆截面，两端收束成点，让壳瓣打开后也能看到内壁。"""
    last = []
    for i in range(steps + 1):
        row = []
        for j in range(1 if i in (0, steps) else sides):
            point, tint = sample(i / steps, tau * j / sides)
            row.append(len(vertices))
            vertices.append(point)
            colors.append(tint)
            uv.append((0, 0) if sector is None else (sector, 1))
        if last:
            for j in range(sides):
                a, b = last[j % len(last)], last[(j+1) % len(last)]
                c, d = row[j % len(row)], row[(j+1) % len(row)]
                if c != d:
                    faces.append((a, c, d))
                if a != b:
                    faces.append((a, d, b))
        last = row


def polar(angle, radius, depth, side=0):
    return (radius*cos(angle) - side*sin(angle), depth, radius*sin(angle) + side*cos(angle))


def sac(t, a):
    y = -cos(pi*t)
    groove = (.5 + .5*cos(5*a - .8*y))**3
    r = .445 * sin(pi*t) * (1-.135*y) * (1-.13*groove)
    s = np.clip(.47 + .39*y - .26*groove + .075*cos(7*a+19*t), 0, 1)
    tint = np.array([.10, .28, .13]) + s*np.array([.84, .68, .12])
    return polar(a, r, .564*y+.045), tint


def blade(t, a):
    # 下部环抱卵囊，上半部收成向内弯曲的钩尖。椭圆截面形成凸出的中脊。
    y = -.593 + 1.125*t
    taper = sin(pi*t)**.72
    radius = .048 + .397*sin(2.73*t)**.82
    depth = (.063+.043*max(0., cos(a))**6+.010*cos(10*pi*t+2*sin(a)))*taper
    side = .264*taper*(1.34-.91*t)*sin(a)
    heading = angle + .23*(t-.5)
    ridge = max(0., cos(a))**10
    ridge_light = max(0., sin(t*5*pi+.6-2*abs(sin(a))))**4
    tint = np.array([.26,.10,.27]) + (.16+ridge*.49+ridge_light*.50)*np.array([.49,.22,.23])
    tint += np.array([.16,.12,.21]) * max(0.,cos(2*a+.5))**4
    if cos(a) < -.1:
        tint = np.array([.22,.065,.145]) + (.24+ridge_light*.62)*np.array([.46,.16,.19])
    if abs(cos(a)) < .08:
        tint = np.array([.68,.40,.32])*(.62+t*.42)
    if t > .78:
        s = ((t-.78)/.22)**1.4
        tint = tint*(1-s)+np.array([1.,.84,.51])*s
    return polar(heading, radius+depth*cos(a), y, side), tint


def blister(t, a):
    # 每片外壳的隆起处有一颗小琥珀囊，随壳瓣一同打开。
    r = sin(pi*t)
    return (polar(angle, .517+.046*r*cos(a), .012-.104*cos(pi*t), .059*r*sin(a)),
            np.array([1., .41+.34*t, .085])*(.68+.32*max(0., cos(a))))


def filament(t, a):
    y = -.68 + 1.55*t
    heading = angle + .5*pi/5 + .32*t + .065*sin(10*t)
    r = .443*(1-y*y)**.5*(1-.135*y)
    w = .025*sin(pi*t)**.5*(1.33-t)
    return polar(heading, r+w*cos(a), .564*y+.045, w*sin(a)), (.34,.44,.065)


def write_glb():
    xyz = np.asarray(vertices, dtype='<f4')
    tri = np.asarray(faces, dtype='<u2')
    a, b, c = xyz[tri].transpose(1, 0, 2)
    normals = np.zeros_like(xyz)
    cross = np.cross(b-a, c-a)
    for indices in tri.T:
        np.add.at(normals, indices, cross)
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    assert np.isfinite(normals).all() and len(xyz) < 65536
    blob, views, accessors = bytearray(), [], []

    def add(array, kind):
        array = np.ascontiguousarray(array)
        views.append(dict(buffer=0, byteOffset=len(blob), byteLength=array.nbytes))
        blob.extend(array.tobytes())
        blob.extend(bytes(-len(blob) % 4))
        accessors.append(dict(bufferView=len(views)-1, count=len(array), type=kind,
                              componentType=5123 if kind == "SCALAR" else 5126))
        return len(accessors)-1

    attributes = {"POSITION": add(xyz, "VEC3"), "NORMAL": add(normals, "VEC3"),
                  "COLOR_0": add(np.clip(colors, 0, 1).astype('<f4')**2.2, "VEC3"),
                  "TEXCOORD_0": add(np.asarray(uv, dtype='<f4'), "VEC2")}
    accessors[0].update(min=xyz.min(axis=0).tolist(), max=xyz.max(axis=0).tolist())
    prim = dict(attributes=attributes, indices=add(tri.ravel(), "SCALAR"), material=0)
    doc = dict(asset={"version":"2.0", "generator":"FightParty"}, scene=0,
               scenes=[dict(nodes=[0])], nodes=[dict(mesh=0, name="InfestedEgg")],
               meshes=[dict(primitives=[prim])], accessors=accessors, bufferViews=views,
               buffers=[dict(byteLength=len(blob))],
               materials=[dict(name="Chitin", pbrMetallicRoughness=dict(metallicFactor=0, roughnessFactor=.37))])
    data = json.dumps(doc, separators=(',',':')).encode()
    data += b' '*(-len(data) % 4)
    OUTPUT.write_bytes(struct.pack('<4sIII4s', b'glTF', 2, 28+len(data)+len(blob), len(data), b'JSON')
                       + data + struct.pack('<I4s', len(blob), b'BIN\0') + blob)
    print(OUTPUT.name, len(tri), 'triangles,', len(xyz), 'vertices')


if __name__ == '__main__':
    part(18, 40, sac)
    for index in range(5):
        angle = tau * index / 5
        sector = index / 5
        part(16, 12, blade, sector)
        part(6, 8, blister, sector)
        part(12, 5, filament)
    write_glb()
