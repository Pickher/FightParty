"""Separate the dark receiver and barrel from the scanned gloves (Blender coordinates)."""
import bmesh
import bpy
from mathutils import Vector


def _rifle(center):
    x, y, z = center - Vector((.96, -1.034, 1.606))
    # Measured from the barrel towards the stock. Follow the receiver's
    # taper under the support glove and retain the magazine below the grip.
    along, across = .866*x - .5*y, .5*x + .866*y
    depth = across - .073*along
    height = z - .04*along
    if -1.23 < along < -.865 and -.206 < depth < .056 and -.36 < height < -.11:
        return True
    if along < -1.08 and z > .134:
        return False
    if -.84 < along < -.4 and across > .028:
        return False
    if -.86 < along < -.39 and height < -.175:
        return False
    return along > -1.30 and -.269 < depth < .1 and -.192 < height < .21


def _sleeve(center):
    x, y, z = center
    if not 1.16 < z < 1.95:
        return False
    if x > 0:
        return ((x > .205 and y < -.486 and z < 1.77)
                or (x > .338 and y < -.165 and z > 1.325))
    return ((x < -.273 and y < -.403 and 1.31 < z < 1.676)
            or (x < -.574 and y < -.061 and z > 1.462))


def _part(center):
    if _rifle(center):
        return 'gun'
    return 'arms' if _sleeve(center) else 'body'


def _boundaries(bm):
    # UV splits duplicate vertices. Cancel the coincident pairs and close
    # only the physical cuts, preserving all original normals and UVs.
    rim = {}
    for edge in bm.edges:
        if not edge.is_boundary:
            continue
        loop = edge.link_loops[0]
        a, b = loop.vert, loop.link_loop_next.vert
        u, v = tuple(a.co), tuple(b.co)
        if (v, u) in rim:
            del rim[v, u]
        else:
            rim[u, v] = (a, b)
    return rim


def _round_cut(bm, rim, part):
    # The fused scan leaves thin receiver fragments stuck to the breastplate.
    # Relax the cut in position space so UV seams move as one. Recess the
    # graphite lining under the original red chest shell and round the palms.
    near = {}
    for edge in bm.edges:
        a, b = (tuple(v.co) for v in edge.verts)
        if a != b:
            near.setdefault(a, set()).add(b)
            near.setdefault(b, set()).add(a)
    border = {key for edge in rim for key in edge}
    points = {key: Vector(key) for key in near}
    for _ in range(4):
        relaxed = {}
        for key in border:
            x, y, z = key
            ring = near[key]
            mean = sum((points[k] for k in ring), Vector())/len(ring)
            point = points[key].lerp(mean, .48 if part == 'arms' else .64)
            if part == 'body' and z < 1.93:
                point.y = max(point.y, -.385 + .28*abs(x+.1))
            relaxed[key] = point
        points.update(relaxed)
    for vertex in bm.verts:
        key = tuple(vertex.co)
        if key in border:
            vertex.co = points[key]
        elif part == 'body' and 1.15 < vertex.co.z < 1.91:
            vertex.co.y = max(vertex.co.y, -.436)


def _seal(bm, rim, index):
    while rim:
        (u, v), edge = rim.popitem()
        loop = [edge]
        while u != v:
            w = next(k for k in rim if k[0] == v)
            loop.append(rim.pop(w))
            v = w[1]
        center = sum((a.co for a, _ in loop), Vector()) / len(loop)
        cap = bm.verts.new(center)
        for a, b in loop:
            bm.faces.new((b, a, cap)).material_index = index


def detach(soldier):
    """Extract the gun and gauntlets from the studio copy of the fused scan."""
    lining = bpy.data.materials.new("Graphite grip lining")
    lining.use_nodes = True
    shader = lining.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (.026, .031, .041, 1)
    shader.inputs["Roughness"].default_value = .65

    def clone(name):
        obj = soldier.copy()
        obj.data = soldier.data.copy()
        obj.name = name
        bpy.context.collection.objects.link(obj)
        return obj

    gun, sleeves = clone("Detached rifle"), clone("Gauntlets")
    for obj, name in ((gun, "gun"), (soldier, "body"), (sleeves, "arms")):
        mesh = obj.data
        mesh.materials.append(lining)
        index = len(mesh.materials) - 1
        bm = bmesh.new()
        bm.from_mesh(mesh)
        remove = [f for f in bm.faces if _part(f.calc_center_median()) != name]
        bmesh.ops.delete(bm, geom=remove, context='FACES')
        rim = _boundaries(bm)
        if obj == gun and len(rim) != 64:
            raise ValueError("Rifle grip topology changed, check the barrel and glove seams")
        _round_cut(bm, rim, name)
        _seal(bm, rim, index)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
    return gun, sleeves
