"""Parametric shell lofting and one-material glTF export for the crawler nest."""

import json
import struct

import numpy as np
from rigid_glb import Rig, matrix
from scipy.ndimage import maximum_filter
from zerg_tower_surface import textures, uv_for

# Author in +Z up space; glTF and Godot use +Y up. +X is the front in both.
GAME = np.array(((1, 0, 0), (0, 0, 1), (0, -1, 0)))
UP = np.array([0.0, 0.0, 1.0])


def unit(x):
    return x / np.maximum(1.0e-12, np.linalg.norm(x, axis=-1, keepdims=True))


class Part:
    def __init__(self, name, origin=(0, 0, 0), parent="CrawlerNest"):
        self.name, self.parent = name, parent
        self.origin = np.asarray(origin)
        self.surfaces = []
        self.anchors = {}

    def loft(self, centers, radii, paint, sides=9, up=UP, ridge=0, flute=0, sweep=0, split=None):
        """Parallel-transport the crown of each cross section along its centreline."""
        centers = np.array(centers, dtype=float)
        tangents = unit(np.gradient(centers, axis=0))
        t = tangents[0]
        guide = np.array(up, dtype=float)
        if abs(t @ unit(guide)) > 0.97:
            guide = np.eye(3)[np.argmin(abs(t))]
        crown = unit(guide - t * (t @ guide))
        frames = [crown]
        for t in tangents[1:]:
            frames.append(unit(frames[-1] - t * (t @ frames[-1])))
        a = np.array(frames)
        b = np.cross(tangents, a)
        radii = np.array(radii)
        if radii.ndim == 1:
            radii = np.column_stack([radii, radii])
        angles = np.linspace(-np.pi, np.pi, sides + 1)
        twist = np.linspace(0, sweep, len(centers))[:, None]
        phi = angles[None, :] + twist
        profile = 1 + flute * np.cos(5 * phi)
        high = np.cos(phi) * profile + ridge * np.maximum(0, np.cos(phi)) ** 12
        wide = np.sin(phi) * profile
        xyz = (
            centers[:, None]
            + a[:, None] * high[:, :, None] * radii[:, 1, None, None]
            + b[:, None] * wide[:, :, None] * radii[:, 0, None, None]
        )
        if split is None:
            self._rings(xyz, paint)
        else:
            self._split_tube(xyz, paint, *split)

    def _split_tube(self, xyz, paint, upper, index, fraction):
        """Join two closed pieces along the same ragged loop until the neck tears."""
        lo, hi = xyz[index : index + 2]
        angle = np.linspace(0, 2 * np.pi, len(lo))
        t = fraction + 0.082 * np.cos(angle * 3) + 0.053 * np.sin(angle * 5)
        seam = lo + (hi - lo) * t[:, None]
        v = np.arange(len(xyz)) / (len(xyz) - 1)
        cut = (index + fraction) / (len(xyz) - 1)
        self._rings(np.vstack((xyz[: index + 1], seam[None])), paint, np.r_[v[: index + 1], cut])
        upper._rings(np.vstack((seam[None], xyz[index + 1 :])), paint, np.r_[cut, v[index + 1 :]])

        # The caps share the boundary positions but shade independently of the skin.
        # Reverse the upper winding so the exposed end faces downwards.
        center = seam[:-1].mean(axis=0)
        radial = seam - center
        axis = unit((hi - lo)[:-1].mean(axis=0))
        depth = np.linalg.norm(radial[:-1], axis=1).mean() * axis
        folds = (0.10 + 0.075 * np.cos(angle * 4))[:, None] * depth
        for part, sign in ((self, 1), (upper, -1)):
            rings = np.stack([
                seam,
                center + 0.76 * radial - sign * folds,
                center + 0.48 * radial - sign * 0.035 * depth,
                center + 0.25 * radial - sign * (0.13 * depth + folds),
                np.broadcast_to(center - sign * 0.16 * depth, seam.shape),
            ])
            part._rings(rings[:, ::sign], "web")

    def funnel(self, origin, axis, lateral, normal, profile, paint, sides, flute):
        """Keep the winding around the mouth when the lip curls back down inside."""
        theta = np.linspace(-np.pi, np.pi, sides + 1)[:, None]
        out = np.cos(theta) * axis + np.sin(theta) * lateral
        out *= 1 + flute * np.cos(6 * theta)
        rings = [origin + normal * z + r * out for z, r in profile]
        self._rings(np.array(rings), paint)

    def _rings(self, xyz, paint, v=None):
        # Wrap the texture while sharing the normals on the longitudinal seam.
        rings, n = xyz.shape[:2]
        if v is None:
            v = np.linspace(0, 1, rings)
        uv = np.stack(np.meshgrid(np.linspace(0, 1, n), v), axis=-1)
        indices = np.arange(rings * n).reshape((rings, n))
        i = indices[:-1, :-1].ravel()
        faces = np.concatenate([np.column_stack((i, i + 1, i + n + 1)), np.column_stack((i, i + n + 1, i + n))])
        xyz = xyz.reshape(-1, 3)
        tri = xyz[faces]
        face_normals = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
        mask = np.linalg.norm(face_normals, axis=1) > 1.0e-12
        faces = faces[mask]
        normals = np.zeros_like(xyz)
        np.add.at(normals, faces, face_normals[mask, None, :])
        ends = indices[:, [0, -1]]
        normals[ends] = normals[ends].sum(axis=1)[:, None]
        for row in (indices[0], indices[-1]):
            if np.ptp(xyz[row], axis=0).max() < 1.0e-8:
                normals[row] = normals[row].sum(axis=0)
        vertices = np.column_stack([xyz, unit(normals), uv_for(paint, uv.reshape(-1, 2))])
        # Collapsed end caps can leave one unreferenced copy of a pole.
        used, indices = np.unique(faces.ravel(), return_inverse=True)
        self.surfaces.append((vertices[used], indices.reshape(faces.shape)))

    def egg(self, center, size, paint, axis=UP, sides=9, rings=6, up=(1, 0, 0), flute=0):
        w, d, h = size
        z = np.linspace(-np.pi / 2, np.pi / 2, rings + 1)
        centers = np.array(center) + np.sin(z)[:, None] * h * unit(np.array(axis))
        self.loft(centers, np.cos(z)[:, None] * [w, d], paint, sides, up=up, flute=flute)

    def tube(self, path, paint, sides=8, **kw):
        """Samples contain x,y,z,half-width and optionally half-height."""
        self.loft([s[:3] for s in path], [(s[3], s[-1]) for s in path], paint, sides, **kw)

    def arrays(self):
        pieces, triangles, offset = [], [], 0
        for verts, indices in self.surfaces:
            pieces.append(verts)
            triangles.append(indices + offset)
            offset += len(verts)
        return np.vstack(pieces), np.vstack(triangles)


def tangents(vertices, faces):
    """Accumulate UV derivatives and store a glTF tangent with handedness."""
    tri = vertices[faces]
    e1, e2 = tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]
    det = e1[:, 6] * e2[:, 7] - e1[:, 7] * e2[:, 6]
    assert np.all(det > 0)
    t = (e1[:, :3] * e2[:, 7:] - e2[:, :3] * e1[:, 7:]) / det[:, None]
    b = (e2[:, :3] * e1[:, 6:7] - e1[:, :3] * e2[:, 6:7]) / det[:, None]
    n = vertices[:, 3:6]
    du, dv = np.zeros_like(n), np.zeros_like(n)
    np.add.at(du, faces, t[:, None])
    np.add.at(dv, faces, b[:, None])
    direction = unit(du - n * (du * n).sum(axis=1, keepdims=True))
    hand = np.where((np.cross(n, direction) * dv).sum(axis=1) < 0, -1.0, 1.0)
    return np.column_stack([direction @ GAME.T, hand])


def ambient(vertices, triangles):
    """Sample visibility from a Fibonacci sphere for self-shadowing in the unshadowed game view."""
    points, normals = vertices[:, :3], vertices[:, 3:6]
    tri = points[triangles]
    cloud = np.vstack(
        [
            points,
            tri.mean(axis=1),
            0.5 * (tri[:, 0] + tri[:, 1]),
            0.5 * (tri[:, 1] + tri[:, 2]),
            0.5 * (tri[:, 2] + tri[:, 0]),
        ]
    )
    total = np.zeros(len(points))
    lit = np.zeros(len(points))
    for i in range(48):
        angle = i * 2.39996323
        z = (i + 0.5) / 24 - 1
        axis = np.array([np.cos(angle) * np.sqrt(1 - z * z), np.sin(angle) * np.sqrt(1 - z * z), z])
        right = unit(np.cross(axis, UP))
        front = np.cross(axis, right)
        xy = np.int32((cloud @ np.column_stack([right, front])) * 64 + 256)
        depth = cloud @ axis
        view = np.full((512, 512), -10.0)
        np.maximum.at(view, tuple(xy.T), depth)
        d = maximum_filter(view, 3)[tuple(xy[: len(points)].T)] - depth[: len(points)]
        importance = np.maximum(0, normals @ axis)
        total += importance
        lit += importance * (1 - np.clip((d - 0.035) * 18, 0, 1))
    shade = lit / np.maximum(total, 0.01)
    return 0.31 + 0.69 * shade + 0.07 * normals[:, 2]


def write_model(path, parts):
    rig = Rig([], "CrawlerNest")
    rig.node("CrawlerNest", None, np.eye(4))
    arrays = [part.arrays() for part in parts]
    offsets = np.cumsum([0] + [len(v) for v, _ in arrays])
    vertices = np.vstack([v for v, _ in arrays])
    faces = np.vstack([f + i for (_, f), i in zip(arrays, offsets)])
    colors = ambient(vertices, faces)
    for part, (v, f), start in zip(parts, arrays, offsets):
        root = rig.node(part.name, part.parent, matrix(GAME @ part.origin))
        rig.nodes[root]["mesh"] = len(rig.meshes)
        shade = colors[start : start + len(v), None]
        linear = np.clip(np.hstack([shade, shade**1.12, shade**0.89]), 0, 1)
        pos = (v[:, :3] - part.origin) @ GAME.T
        fields = (
            ("POSITION", pos, "VEC3"),
            ("NORMAL", v[:, 3:6] @ GAME.T, "VEC3"),
            ("TANGENT", tangents(v, f), "VEC4"),
            ("TEXCOORD_0", v[:, 6:8], "VEC2"),
            ("COLOR_0", linear, "VEC3"),
        )
        attrs = {
            name: rig.accessor(values.astype("<f4"), width, 5126, 34962, name == "POSITION")
            for name, values, width in fields
        }
        assert f.max() < 65536 and np.isfinite(v).all()
        prim = {
            "attributes": attrs,
            "material": 0,
            "indices": rig.accessor(f.astype("<u2").ravel(), "SCALAR", 5123, 34963),
        }
        rig.meshes.append({"name": part.name, "primitives": [prim]})
        for name, pt in part.anchors.items():
            rig.node(name, part.name, matrix(GAME @ pt))
        print(part.name, len(f), "triangles")
    images = [{"name": name, "mimeType": mime, "bufferView": rig.view(blob)} for name, mime, blob in textures()]
    mat = {
        "name": "Living Chitin",
        "pbrMetallicRoughness": {
            "baseColorTexture": {"index": 0},
            "metallicFactor": 0.0,
            "roughnessFactor": 1.0,
            "metallicRoughnessTexture": {"index": 2},
        },
        "normalTexture": {"index": 1, "scale": 0.68},
        "emissiveTexture": {"index": 3},
        "emissiveFactor": [1, 1, 1],
    }
    rig.blob.extend(bytes(-len(rig.blob) % 4))
    doc = {
        "asset": {"version": "2.0", "generator": "FightParty • Crawler Nest"},
        "scene": 0,
        "scenes": [{"name": "CrawlerNestScene", "nodes": [0]}],
        "nodes": rig.nodes,
        "meshes": rig.meshes,
        "accessors": rig.accessors,
        "bufferViews": rig.views,
        "buffers": [{"byteLength": len(rig.blob)}],
        "images": images,
        "textures": [{"source": i} for i in range(len(images))],
        "materials": [mat],
    }
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(
        struct.pack("<4s4I", b"glTF", 2, 28 + len(text) + len(rig.blob), len(text), 0x4E4F534A)
        + text
        + struct.pack("<II", len(rig.blob), 0x4E4942)
        + rig.blob
    )
    print(path.name, len(faces), "triangles", path.stat().st_size, "bytes")
