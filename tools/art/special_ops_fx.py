"""Eight repeating muzzle bursts in the rifle's local space (Blender, -Y forward)."""
import math
from random import Random

import bpy
from mathutils import Vector


# Keep a luminous throat even between the two strongest pulses.
_LENGTHS = (.302, .237, .198, .271, .225, .312, .214, .256)
_HOT = (1, .85, .53, 1)
_GOLD = (.68, .33, .022, 1)
_ORANGE = (.36, .078, .001, 1)
_EMBER = (.136, .018, 0, 1)


def _materials():
    flash = bpy.data.materials.new("Muzzle · incandescent gas")
    flash.use_nodes = True
    nodes, links = flash.node_tree.nodes, flash.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputMaterial")
    emission = nodes.new("ShaderNodeEmission")
    emission.inputs["Strength"].default_value = 10
    colors = nodes.new("ShaderNodeVertexColor")
    colors.layer_name = "Heat"
    links.new(colors.outputs["Color"], emission.inputs["Color"])
    links.new(emission.outputs[0], output.inputs["Surface"])
    brass = bpy.data.materials.new("Muzzle · brass")
    brass.use_nodes = True
    shader = brass.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (.83, .38, .065, 1)
    shader.inputs["Metallic"].default_value = .72
    shader.inputs["Roughness"].default_value = .29
    return flash, brass


def _burst(frame, materials):
    """Loft tapered jets with individual profiles, visible from all eight views."""
    rng = Random(510 + frame)
    vertices, colors, faces = [], [], []

    def loft(start, axis, rings, sides=7, jitter=.16):
        start, axis = Vector(start), Vector(axis)
        u = axis.orthogonal().normalized()
        v = axis.cross(u).normalized()
        for row, (t, radius, color) in enumerate(rings):
            base = len(vertices)
            for i in range(sides):
                angle = math.tau * i / sides
                radial = math.cos(angle) * u + math.sin(angle) * v
                vertices.append(start + t * axis + radius * rng.uniform(1-jitter, 1+jitter) * radial)
                colors.append(color)
                if row:
                    a, b = base+i, base+(i+1) % sides
                    faces.append((a-sides, b-sides, b, a))
            if not row:
                faces.append(tuple(reversed(range(base, base+sides))))
        faces.append(tuple(range(base, base+sides)))

    length = _LENGTHS[frame]
    skew = rng.uniform(-.019, .019)
    loft((0, .004, 0), (skew, -length, .014),
         [(0, .017, _GOLD), (.13, .033, _HOT), (.29, .039, _HOT),
          (.48, .028, _GOLD), (.65, .021, _ORANGE), (1, .0006, _EMBER)], 10)

    for i in range(7):
        angle = math.tau * i / 7 + rng.uniform(-.23, .23) + .45 * frame
        r = rng.uniform(.072, .117)
        x, z = r * math.cos(angle), r * math.sin(angle)
        y = -length * rng.uniform(.23, .78)
        loft((0, -.026, 0), (x, y, z),
             [(0, .009, _HOT), (.22, .018, _GOLD), (.46, .014, _ORANGE), (1, .0005, _EMBER)], 5)
        if i % 2 == 0:
            loft((x*1.14, y-.027, z*1.14), (x*.28, y*.18, z*.28),
                 [(0, .001, _ORANGE), (.68, .0046, _GOLD), (1, .001, _HOT)], 4)

    # Two staggered casings for a continuous arc over the repeat boundary.
    brass_start = len(faces)
    for tick in (frame % 4, frame % 4 + 4):
        t = (tick + .5) / 8
        axis = Vector((math.cos(9*t), math.sin(9*t), math.sin(16*t))).normalized() * .047
        loft((-.033-.38*t, .225+.09*t, .02+.43*t-.61*t*t), axis,
             [(0, .009, _GOLD), (.12, .009, _GOLD), (.16, .007, _GOLD), (1, .007, _GOLD)], 7, 0)

    mesh = bpy.data.meshes.new(f"Muzzle pulse {frame}")
    mesh.from_pydata(vertices, [], faces)
    attr = mesh.color_attributes.new(name="Heat", type="FLOAT_COLOR", domain="POINT")
    attr.data.foreach_set("color", [c for color in colors for c in color])
    for material in materials:
        mesh.materials.append(material)
    for index in range(brass_start, len(faces)):
        mesh.polygons[index].material_index = 1
    mesh.update()
    return mesh


class MuzzleFX:
    def __init__(self, socket, height):
        def attach(data):
            obj = bpy.data.objects.new(data.name, data)
            bpy.context.collection.objects.link(obj)
            obj.parent = socket
            return obj

        materials = _materials()
        self.bursts = [attach(_burst(i, materials)) for i in range(len(_LENGTHS))]
        for obj in self.bursts:
            obj.scale = (height,) * 3
            # A single soft lamp lights the barrel without noisy indirect samples
            # from the many tiny emissive faces.
            obj.visible_diffuse = obj.visible_glossy = obj.visible_shadow = False
        self.light = attach(bpy.data.lights.new("Muzzle spill", "POINT"))
        self.light.location = (0, -.061 * height, .032 * height)
        self.light.data.color = (1, .36, .075)
        self.light.data.shadow_soft_size = .068 * height
        self.peak_energy = 10 * height**2
        self.parts = (*self.bursts, self.light)
        self.update(None)

    def update(self, frame):
        """Use None for an inactive barrel. No scene time or global RNG dependency."""
        for i, obj in enumerate(self.bursts):
            obj.hide_render = obj.hide_viewport = i != frame
        self.light.hide_render = self.light.hide_viewport = frame is None
        self.light.data.energy = 0 if frame is None else self.peak_energy * (_LENGTHS[frame] / .312)**2
