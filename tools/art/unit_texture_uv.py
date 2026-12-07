"""Bake a model-space paint recipe to a rigid glTF's base, ORM and emission maps.

Requires NumPy, SciPy and Pillow. Palette-only rigs also require xatlas 0.0.11.
The callback paint(mesh_name, xyz, normal, albedo, orm, emission) receives all
covered texels of a primitive. Coordinates use the assembled glTF bind pose;
RGB values are floating-point bytes (sRGB colour/emission and linear ORM).
Edit the colours in place or return the three new arrays.
"""
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt
from scipy.spatial.transform import Rotation


DTYPES = {5121: 'u1', 5123: '<u2', 5125: '<u4', 5126: '<f4'}
WIDTHS = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}
PAINT_MARKER = 'fightPartySurfacePaint'


def _rig_frames(doc):
    frames = {}

    def visit(index, parent):
        node = doc['nodes'][index]
        if 'matrix' in node:
            local = np.asarray(node['matrix'], float).reshape(4, 4).T
        else:
            local = np.eye(4)
            local[:3, :3] = Rotation.from_quat(node.get('rotation', [0, 0, 0, 1])).as_matrix()
            local[:3, :3] *= node.get('scale', [1, 1, 1])
            local[:3, 3] = node.get('translation', [0, 0, 0])
        frame = parent @ local
        if 'mesh' in node:
            if node['mesh'] in frames:
                raise ValueError("A mesh with multiple bind poses needs a per-instance paint recipe")
            frames[node['mesh']] = frame
        for child in node.get('children', []):
            visit(child, frame)

    for root in doc['scenes'][doc.get('scene', 0)]['nodes']:
        visit(root, np.eye(4))
    return frames


class _Document:
    def __init__(self, path):
        data = Path(path).read_bytes()
        size, = struct.unpack_from('<I', data, 12)
        self.doc = json.loads(data[20:20 + size])
        if self.doc['asset'].get('extras', {}).get(PAINT_MARKER):
            raise ValueError("Rebuild the original rig before applying its surface recipe again")
        blob = memoryview(data)[28 + size:]
        self.views = []
        for view in self.doc['bufferViews']:
            offset = view.get('byteOffset', 0)
            self.views.append(blob[offset:offset + view['byteLength']])

    def read(self, index):
        acc = self.doc['accessors'][index]
        view = self.doc['bufferViews'][acc['bufferView']]
        dtype = np.dtype(DTYPES[acc['componentType']])
        width = WIDTHS[acc['type']]
        return np.ndarray((acc['count'], width), dtype, self.views[acc['bufferView']],
                          offset=acc.get('byteOffset', 0),
                          strides=(view.get('byteStride', width * dtype.itemsize), dtype.itemsize))

    def append(self, data, target=None):
        index = len(self.views)
        self.views.append(data)
        view = {'buffer': 0}
        if target is not None:
            view['target'] = target
        self.doc['bufferViews'].append(view)
        return index

    def replace_stream(self, accessor, values):
        acc = self.doc['accessors'][accessor]
        dtype = DTYPES[acc['componentType']]
        index = acc['bufferView']
        view = self.doc['bufferViews'][index]
        if 'byteStride' in view or acc.get('byteOffset', 0) != 0:
            raise ValueError("Rig stream replacement requires separate packed accessors")
        self.views[index] = np.ascontiguousarray(values, dtype=dtype).tobytes()
        acc['count'] = len(values)
        if 'min' in acc:
            acc['min'] = np.atleast_1d(values.min(0)).tolist()
            acc['max'] = np.atleast_1d(values.max(0)).tolist()

    def write(self, path):
        blob = bytearray()
        for view, data in zip(self.doc['bufferViews'], self.views):
            blob.extend(bytes(-len(blob) % 4))
            view.update(byteOffset=len(blob), byteLength=len(data))
            blob.extend(data)
        self.doc['buffers'][0]['byteLength'] = len(blob)
        blob.extend(bytes(-len(blob) % 4))
        desc = json.dumps(self.doc, separators=(',', ':')).encode()
        desc += b' ' * (-len(desc) % 4)
        out = Path(path)
        tmp = out.with_suffix('.tmp')
        tmp.write_bytes(struct.pack('<4sIII4s', b'glTF', 2, 28 + len(desc) + len(blob), len(desc), b'JSON')
                        + desc + struct.pack('<I4s', len(blob), b'BIN\0') + blob)
        tmp.replace(out)


def _surface_meshes(source):
    result = []
    frames = _rig_frames(source.doc)
    for index, mesh in enumerate(source.doc['meshes']):
        frame = frames[index]
        for primitive in mesh['primitives']:
            attrs = primitive['attributes']
            if primitive.get('mode', 4) != 4 or primitive.get('material', 0) != 0:
                raise ValueError("Surface recipes expect indexed triangles sharing one PBR material")
            points = source.read(attrs['POSITION'])
            normals = source.read(attrs['NORMAL'])
            result.append({
                'name': mesh.get('name', ''), 'primitive': primitive,
                'tri': source.read(primitive['indices']).reshape(-1, 3),
                'xyz': (points @ frame[:3, :3].T + frame[:3, 3]).astype('f4'),
                'normal': (normals @ np.linalg.inv(frame[:3, :3])).astype('f4'),
                'original_uv': source.read(attrs['TEXCOORD_0']) if 'TEXCOORD_0' in attrs else None,
            })
    return result


def _unwrap(source, meshes, size):
    # A UV varying in both directions represents the original Tripo unwrap.
    # Palette rigs instead encode only a swatch number in U; V is constant.
    if all(m['original_uv'] is not None and np.ptp(m['original_uv'][:, 1]) > .01 for m in meshes):
        for m in meshes:
            m['face_uv'] = m['original_uv'][m['tri']]
        return
    import xatlas
    atlas = xatlas.Atlas()
    for m in meshes:
        atlas.add_mesh(m['xyz'], m['tri'].astype('u4'))
    options = xatlas.PackOptions()
    options.resolution = size
    options.padding = max(3, round(size / 180))
    atlas.generate(pack_options=options)
    if atlas.atlas_count != 1:
        raise ValueError('Expected one shared texture atlas for the unit')
    for index, m in enumerate(meshes):
        vertices, faces, uv = atlas[index]
        if not np.array_equal(vertices[faces], m['tri']):
            raise ValueError('Atlas remap changed triangle order or winding')
        m['face_uv'] = uv[faces]
        primitive = m['primitive']
        attrs = primitive['attributes']
        # Duplicate only vertices required by island boundaries. Every original
        # per-corner attribute and morph delta follows its original vertex.
        for name, acc in attrs.items():
            if name != 'TEXCOORD_0':
                source.replace_stream(acc, source.read(acc)[vertices])
        for target in primitive.get('targets', []):
            for acc in target.values():
                source.replace_stream(acc, source.read(acc)[vertices])
        if 'TEXCOORD_0' not in attrs:
            acc = {'bufferView': source.append(b'', 34962), 'componentType': 5126, 'type': 'VEC2'}
            attrs['TEXCOORD_0'] = len(source.doc['accessors'])
            source.doc['accessors'].append(acc)
        source.replace_stream(attrs['TEXCOORD_0'], uv)
        idx = primitive['indices']
        if len(vertices) > 65535:
            source.doc['accessors'][idx]['componentType'] = 5125
        source.replace_stream(idx, faces.ravel())


def _pixels(uv, size):
    """Texel centers and their positions in original triangles."""
    triangles = uv * size - .5
    low = np.maximum(np.ceil(triangles.min(1)).astype(int), 0)
    high = np.minimum(np.floor(triangles.max(1)).astype(int), size - 1)
    a = triangles[:, 1] - triangles[:, 0]
    b = triangles[:, 2] - triangles[:, 0]
    det = a[:, 0] * b[:, 1] - b[:, 0] * a[:, 1]
    flats, face_ids, bary = [], [], []
    for i in np.flatnonzero(np.all(high >= low, axis=1) & (np.abs(det) > 1e-8)):
        x0, y0 = low[i]
        x1, y1 = high[i]
        yy, xx = np.mgrid[y0:y1 + 1, x0:x1 + 1]
        dx, dy = xx - triangles[i, 0, 0], yy - triangles[i, 0, 1]
        u = (dx * b[i, 1] - dy * b[i, 0]) / det[i]
        v = (a[i, 0] * dy - a[i, 1] * dx) / det[i]
        inside = (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1.000001)
        u, v = u[inside], v[inside]
        if len(u):
            flats.append(yy[inside] * size + xx[inside])
            face_ids.append(np.full(len(u), i, np.int32))
            bary.append(np.column_stack((1 - u - v, u, v)).astype('f4'))
    if not flats:
        return None
    return np.concatenate(flats), np.concatenate(face_ids), np.concatenate(bary)


def _interpolate(values, corners, weights):
    return sum(values[corners[:, j]] * weights[:, j:j + 1] for j in range(3))


def _srgb(linear):
    return np.where(linear <= .0031308, 12.92 * linear, 1.055 * linear ** (1 / 2.4) - .055)


def _input_maps(source, material):
    pbr = material.get('pbrMetallicRoughness', {})
    factors = [
        np.array(pbr.get('baseColorFactor', [1, 1, 1, 1])[:3]),
        np.array([1, pbr.get('roughnessFactor', 1), pbr.get('metallicFactor', 1)]),
        np.array(material.get('emissiveFactor', [0, 0, 0])),
    ]
    refs = [pbr.get('baseColorTexture'), pbr.get('metallicRoughnessTexture'), material.get('emissiveTexture')]
    maps = []
    for i, (ref, factor) in enumerate(zip(refs, factors)):
        if ref is None:
            rgb = factor if i == 1 else _srgb(factor)
            pixels = (rgb * 255).astype('f4')[None, None, :]
        else:
            if not np.allclose(factor, 1):
                raise ValueError('Textured source maps must use neutral PBR factors')
            image = source.doc['images'][source.doc['textures'][ref['index']]['source']]
            pixels = np.array(Image.open(BytesIO(source.views[image['bufferView']])).convert('RGB'))
        maps.append(pixels)
    return maps


def _sample(image, uv):
    height, width = image.shape[:2]
    x = np.clip((uv[:, 0] * width).astype(int), 0, width - 1)
    y = np.clip((uv[:, 1] * height).astype(int), 0, height - 1)
    return image[y, x].astype('f4')


def _attach_maps(source, material, maps):
    doc = source.doc
    images = doc.setdefault('images', [])
    for index, (name, pixels) in enumerate(zip(('SurfacePaint', 'SurfaceFinish', 'SurfaceGlow'), maps)):
        data = BytesIO()
        Image.fromarray(pixels).save(data, format='PNG', compress_level=9)
        if index < len(images):
            # Preserve the image names and existing import references.
            source.views[images[index]['bufferView']] = data.getvalue()
        else:
            view = source.append(data.getvalue())
            images.append({'name': name, 'bufferView': view, 'mimeType': 'image/png'})
    doc['samplers'] = [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 33071, 'wrapT': 33071}]
    doc['textures'] = [{'source': i, 'sampler': 0} for i in range(3)]
    pbr = material.setdefault('pbrMetallicRoughness', {})
    alpha = pbr.get('baseColorFactor', [1, 1, 1, 1])[3]
    pbr.update(baseColorFactor=[1, 1, 1, alpha], roughnessFactor=1, metallicFactor=1,
               baseColorTexture={'index': 0}, metallicRoughnessTexture={'index': 1})
    material.update(emissiveFactor=[1, 1, 1], emissiveTexture={'index': 2})


def bake_surface(input_glb, output_glb, paint, size=1024):
    source = _Document(input_glb)
    meshes = _surface_meshes(source)
    material, = source.doc['materials']
    original = _input_maps(source, material)
    _unwrap(source, meshes, size)
    painted = np.zeros((3, size * size, 3), dtype='u1')
    covered = np.zeros(size * size, dtype=bool)
    for mesh in meshes:
        samples = _pixels(mesh['face_uv'], size)
        if samples is None:
            continue
        pixels, faces, weights = samples
        corners = mesh['tri'][faces]
        pos = _interpolate(mesh['xyz'], corners, weights)
        normals = _interpolate(mesh['normal'], corners, weights)
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
        old_uv = mesh['original_uv']
        uv = _interpolate(old_uv, corners, weights) if old_uv is not None else np.zeros((len(pixels), 2))
        colours = [_sample(image, uv) for image in original]
        result = paint(mesh['name'], pos, normals, *colours)
        for channel, value in enumerate(colours if result is None else result):
            painted[channel, pixels] = np.clip(np.rint(value), 0, 255).astype('u1')
        covered[pixels] = True
    if not np.any(covered):
        raise ValueError('No triangles were baked')
    # Extend the nearest covered texel across each chart gutter. Linear
    # filtering and the first mip levels remain coherent along armour edges.
    nearest = distance_transform_edt(~covered.reshape(size, size), return_distances=False, return_indices=True)
    flat = nearest[0] * size + nearest[1]
    _attach_maps(source, material, [channel[flat] for channel in painted])
    source.doc['asset'].setdefault('extras', {})[PAINT_MARKER] = True
    source.write(output_glb)
