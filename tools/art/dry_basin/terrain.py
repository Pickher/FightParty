"""Model the shallow alluvial floor and exposed gneiss of the Dry Basin map."""

from array import array
from math import cos, pi, radians, sin
from random import Random

import bpy
from mathutils import Vector, noise
from mathutils.bvhtree import BVHTree


WIDTH, HEIGHT = 196.0, 118.0
COLUMNS, ROWS = 148, 90

# Map coordinates, half-length, half-width, strike angle and exposed height.
# These follow the diagonal beds visible along the edges of the surveyed plate.
BEDS = (
    (9, 10, 16, 4.8, -29, .62), (35, 8, 20, 5.3, -22, .70),
    (65, 6, 20, 5.6, -24, .69), (102, 16, 18, 4.2, -35, .52),
    (136, 11, 26, 6.0, -25, .85), (172, 7, 17, 5.2, -25, .66),
    (13, 108, 17, 6.6, -34, .73), (46, 109, 23, 5.6, -27, .79),
    (81, 108, 20, 5.2, -30, .81), (119, 115, 24, 5.1, -20, .68),
    (148, 112, 17, 4.3, -24, .72), (186, 108, 20, 5.5, -33, .82),
)


def smooth(lo, hi, value):
    t = max(0., min(1., (value - lo) / (hi - lo)))
    return t * t * (3. - 2. * t)


def platform_clearance(x, y, cx, cy, half_x, half_y, shoulder):
    # Stay level across the entire footprint and blend out through its shoulders.
    dx = max(abs(x - cx) - half_x, 0.)
    dy = max(abs(y - cy) - half_y, 0.)
    return smooth(0., shoulder, (dx * dx + dy * dy) ** .5)


class Basin:
    def __init__(self, image):
        self.image_width, self.image_height = image.size
        self.channels = image.channels
        self.pixels = array('f', [0.]) * len(image.pixels)
        image.pixels.foreach_get(self.pixels)
        self.beds = [(x, y, a, b, cos(radians(angle)), sin(radians(angle)), z)
                     for x, y, a, b, angle, z in BEDS]

    def brightness(self, x, y):
        # Blender stores row zero at the bottom. Work in perceptual luminance
        # so the pale feldspar bands gain a little height beside the dark seams.
        ix = min(self.image_width - 1, max(0, round(x / WIDTH * (self.image_width - 1))))
        iy = min(self.image_height - 1, max(0, round((1 - y / HEIGHT) * (self.image_height - 1))))
        i = (iy * self.image_width + ix) * self.channels
        value = .26 * self.pixels[i] + .61 * self.pixels[i + 1] + .13 * self.pixels[i + 2]
        return max(0., value) ** .5

    def height(self, x, y):
        corridor = smooth(12.5, 25., abs(y - HEIGHT * .5))
        north = 1. - smooth(4., 30., y + 2.2 * sin(x * .074))
        south = 1. - smooth(4., 30., HEIGHT - y + 2.4 * sin(x * .065 + 1.))
        sides = .48 * (1. - smooth(1., 15., min(x, WIDTH - x)))
        edge = max(north, south, sides)
        # The points of the map are related by a 180-degree rotation.
        clear = min(platform_clearance(x, y, 30, 41, 12.6, 12.6, 5.),
                    platform_clearance(x, y, 166, 77, 12.6, 12.6, 5.),
                    platform_clearance(x, y, 54, 28, 9.2, 9.2, 4.2),
                    platform_clearance(x, y, 142, 90, 9.2, 9.2, 4.2))
        weight = corridor * clear
        if weight == 0.:
            return 0.

        # Broad undulations cross continuously under the embedded strata;
        # their amplitudes diminish into the level transport apron.
        large = noise.noise(Vector((x * .052, y * .057, 7.3)))
        medium = noise.noise(Vector((x * .17, y * .16, 3.6)))
        lift = edge * (.61 + .60 * large + .13 * medium)
        for cx, cy, a, b, co, si, height in self.beds:
            dx, dy = x - cx, y - cy
            u = (dx * co + dy * si) / a
            if abs(u) >= 1.:
                continue
            v = (-dx * si + dy * co) / b + .18 * sin(4.1 * u + cy)
            across = smooth(-1., -.22, v) * (1. - smooth(.07, 1., v))
            lift += height * (1. - smooth(.35, 1., abs(u))) * across
        if edge > .02:
            nearby = (self.brightness(x - .8, y - 2.4) + self.brightness(x + .8, y + 2.4)) * .5
            lift += edge * max(-.18, min(.25, 1.30 * (self.brightness(x, y) - nearby)))
        return weight * (lift + .07 * medium)


class Surface:
    def __init__(self):
        self.vertices = []
        self.uv = []
        self.faces = []

    def vertex(self, x, y, z, sample=None):
        self.vertices.append((x, -y, z))
        sx, sy = sample if sample is not None else (x, y)
        self.uv.append((sx / WIDTH, 1. - sy / HEIGHT))
        return len(self.vertices) - 1

    def object(self, name, collection, material):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.materials.append(material)
        mesh.update()
        uv = mesh.uv_layers.new(name="Basin orthophoto")
        coords = array('f', (k for loop in mesh.loops for k in self.uv[loop.vertex_index]))
        uv.uv.foreach_set("vector", coords)
        obj = bpy.data.objects.new(name, mesh)
        collection.objects.link(obj)
        return obj


def desert_material(image):
    mat = bpy.data.materials.new("Basin · gravel and banded gneiss")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    stone = nodes.get("Principled BSDF")
    stone.inputs["Roughness"].default_value = .93
    stone.inputs["Specular IOR Level"].default_value = .20
    photo = nodes.new("ShaderNodeTexImage")
    photo.image = image
    photo.extension = "EXTEND"
    photo.location = (-340, 250)
    mat.node_tree.links.new(photo.outputs["Color"], stone.inputs["Base Color"])
    return mat


def ground(basin, collection, material):
    floor = Surface()
    rng = Random(77131)
    for row in range(ROWS + 1):
        for col in range(COLUMNS + 1):
            # Keep the exact rectangular perimeter while breaking up the
            # grid alignment on the shallow, eroded interior.
            x = (col + (rng.uniform(-.16, .16) if 0 < col < COLUMNS else 0.)) * WIDTH / COLUMNS
            y = (row + (rng.uniform(-.16, .16) if 0 < row < ROWS else 0.)) * HEIGHT / ROWS
            floor.vertex(x, y, basin.height(x, y))

    stride = COLUMNS + 1
    for row in range(ROWS):
        for col in range(COLUMNS):
            i = row * stride + col
            floor.faces.append((i, i + stride, i + stride + 1, i + 1))
    top_face_count = len(floor.faces)

    # A shallow cut edge gives the editable relief a closed underside. Its
    # vertical faces don't occupy any of the playable surface or overhead UVs.
    perimeter = (list(range(COLUMNS + 1)) +
                 [r * stride + COLUMNS for r in range(1, ROWS + 1)] +
                 [ROWS * stride + c for c in range(COLUMNS - 1, -1, -1)] +
                 [r * stride for r in range(ROWS - 1, 0, -1)])
    bottom = []
    for i in perimeter:
        x, by, _ = floor.vertices[i]
        bottom.append(floor.vertex(x, -by, -.65))
    for k, top in enumerate(perimeter):
        nxt = (k + 1) % len(perimeter)
        floor.faces.append((top, perimeter[nxt], bottom[nxt], bottom[k]))
    center = floor.vertex(WIDTH / 2, HEIGHT / 2, -.65)
    for k, i in enumerate(bottom):
        floor.faces.append((center, i, bottom[(k + 1) % len(bottom)]))
    obj = floor.object("Alluvial floor", collection, material)
    cut = bpy.data.materials.new("Basin · cut sediment edge")
    cut.diffuse_color = (.105, .085, .069, 1.)
    cut.use_nodes = True
    cut.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value = cut.diffuse_color
    cut.node_tree.nodes.get("Principled BSDF").inputs["Roughness"].default_value = .94
    obj.data.materials.append(cut)
    for polygon in obj.data.polygons:
        if polygon.index < top_face_count:
            polygon.use_smooth = True
        else:
            polygon.material_index = 1
    return BVHTree.FromPolygons(floor.vertices, floor.faces[:top_face_count])


def slab(surface, substrate, rng, cx, cy, half_length, half_width, height, angle, sample):
    """A partly buried, tapered chip with irregular exposed foliation."""
    def ground_at(x, y):
        hit, _, _, _ = substrate.ray_cast((x, -y, 8.), (0., 0., -1.))
        return hit.z

    count = 14 if half_length > 1.2 else 9
    if not (half_length + .25 < cx < WIDTH - half_length - .25 and
            half_length + .25 < cy < HEIGHT - half_length - .25):
        return
    co, si = cos(angle), sin(angle)
    phase, shear = rng.uniform(0., 2 * pi), rng.uniform(-.23, .23)
    dip = rng.uniform(-.18, .17)
    profile = []
    for j in range(count):
        t = j * 2 * pi / count + rng.uniform(-.11, .11)
        radius = 1. + .09 * sin(3. * t + phase) + .07 * cos(2. * t - phase) + rng.uniform(-.055, .055)
        u = radius * cos(t)
        v = radius * sin(t) * (1. + .21 * u) + shear * u
        profile.append((u, v, rng.uniform(-.08, .08)))
    rings = []
    for scale, rise in ((1.07, -.46), (1., .34), (.87, .78), (.45, .96)):
        ring = []
        for u, v, fracture in profile:
            lx, ly = half_length * u * scale, half_width * v * scale
            x, y = cx + lx * co - ly * si, cy + lx * si + ly * co
            z = ground_at(x, y) + height * (rise + dip * u - .12 * v + fracture)
            uv = (sample[0] + lx * .95 - ly * .28, sample[1] - lx * .34 - ly)
            ring.append(surface.vertex(x, y, z, uv))
        rings.append(ring)
    for lower, upper in zip(rings, rings[1:]):
        for j in range(count):
            nxt = (j + 1) % count
            surface.faces.append((lower[j], upper[j], upper[nxt], lower[nxt]))
    top = surface.vertex(cx, cy, ground_at(cx, cy) + height * 1.06, sample)
    for j in range(count):
        surface.faces.append((rings[-1][j], top, rings[-1][(j + 1) % count]))


def exposures(substrate, collection, material):
    surface = Surface()
    rng = Random(48017)
    # Small outcrops break through the sediment at only a few points along
    # each margin; the long unoccupied stretches between them stay legible.
    clusters = ((17, 13, -28, 3.2), (61, 6, -21, 2.3), (112, 13, -32, 3.3),
                (152, 8, -22, 2.3), (184, 15, -34, 1.7), (12, 104, -32, 2.8),
                (62, 107, -26, 3.7), (103, 109, -30, 2.8), (172, 106, -29, 3.0))
    chips = ((19, 104), (55, 112), (109, 10), (134, 9), (180, 111))
    for index, (cx, cy, angle, span) in enumerate(clusters):
        direction = radians(angle)
        co, si = cos(direction), sin(direction)
        sample = chips[index % len(chips)]
        for i in range(3):
            along = (i - 1.) * span * rng.uniform(.60, 1.10)
            across = (i - 1.) * rng.uniform(.43, 1.07)
            x, y = cx + along * co - across * si, cy + along * si + across * co
            size = span * rng.uniform(.43, 1.) if i != 1 else span
            slab(surface, substrate, rng, x, y, size, size * rng.uniform(.30, .52),
                 rng.uniform(.14, .22) * size, direction + rng.uniform(-.15, .17), sample)
        for _ in range(rng.randint(4, 8)):
            along, across = rng.gauss(0., span * .83), rng.gauss(0., span * .62)
            x, y = cx + along * co - across * si, cy + along * si + across * co
            size = rng.uniform(.19, .63)
            slab(surface, substrate, rng, x, y, size, size * rng.uniform(.39, .66),
                 size * rng.uniform(.20, .32), direction + rng.uniform(-.58, .58), sample)
    obj = surface.object("Weathered ledges and slipped fragments", collection, material)
    for polygon in obj.data.polygons:
        polygon.use_smooth = True


def build_terrain(surface_image: bpy.types.Image):
    collection = bpy.data.collections.new("Basin geology")
    bpy.context.scene.collection.children.link(collection)
    basin = Basin(surface_image)
    material = desert_material(surface_image)
    substrate = ground(basin, collection, material)
    exposures(substrate, collection, material)
    return collection
