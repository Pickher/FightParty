"""Recruit lighting accents which normally come from the actors' game shaders."""
from protoss_finishes import linear_rgba, material

# Blender-space positions on the scans (x, -z, y). Accentuate the actual
# lenses, leaving their housing and the silhouettes intact.
LENSES = {
    "raven": ((0, -.778, -.129), .094, "ff4514", 2.35),
    "observer": ((0, -.738, .042), .191, "ff7516", 1.7),
    "void_ray": ((.011, -.95, .081), .17, "28dcff", 2.8),
}


def apply(unit, scene):
    if unit == "oracle":
        # Its actor creates the charge at runtime, outside the imported mesh.
        import bpy
        bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=.093,
                                            location=(0, -.491, .657))
        orb = bpy.context.object
        orb.active_material = material("cyan")
        orb.active_material.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 2.8
        bpy.ops.object.shade_smooth()
        return
    if unit not in LENSES and unit not in {"overseer", "archon", "baneling", "adept"}:
        return
    obj, = (o for o in scene.objects if o.type == "MESH")
    graph = obj.active_material.node_tree
    shader = next(n for n in graph.nodes if n.type == 'BSDF_PRINCIPLED')
    base = shader.inputs["Base Color"]
    glow = shader.inputs["Emission Color"]
    strength = shader.inputs["Emission Strength"]
    if unit == "overseer":
        # The scan stores all paint in the emissive map. Let our lights
        # describe the folds as well as keeping the luminous eyes.
        graph.links.new(glow.links[0].from_socket, base)
        strength.default_value = .24
        shader.inputs["Roughness"].default_value = .5
        return

    def node(kind, **inputs):
        n = graph.nodes.new(kind)
        for name, value in inputs.items():
            n.inputs[name].default_value = value
        return n

    def ramp(source, low, high, start, end):
        color = node("ShaderNodeValToRGB")
        graph.links.new(source, color.inputs[0])
        for element, position, hex_code in zip(color.color_ramp.elements, (low, high), (start, end)):
            element.position = position
            element.color = linear_rgba(hex_code)
        return color.outputs[0]

    if unit in LENSES:
        center, radius, color, power = LENSES[unit]
        distance = node("ShaderNodeVectorMath")
        distance.operation = "DISTANCE"
        graph.links.new(node("ShaderNodeTexCoord").outputs["Object"], distance.inputs[0])
        distance.inputs[1].default_value = center
        graph.links.new(ramp(distance.outputs["Value"], .02, radius, color, "000000"), glow)
        strength.default_value = power
        return

    paint = base.links[0].from_socket
    if unit == "archon":
        # Deep blue armour, a luminous silhouette and an icy inner core.
        # Retain the scan's engraved details under the field.
        facing = node("ShaderNodeLayerWeight", Blend=.36)
        edge = ramp(facing.outputs["Facing"], .12, .84, "182baa", "5df9ff")
        tinted = ramp(paint, .045, .5, "100f59", "b0faff")
        graph.links.new(tinted, base)
        graph.links.new(edge, glow)
        strength.default_value = 1.22
    elif unit == "baneling":
        # The rear poison sacs glow through the shell. Blender +Y is GLB -Z.
        xyz = node("ShaderNodeSeparateXYZ")
        graph.links.new(node("ShaderNodeTexCoord").outputs["Object"], xyz.inputs[0])
        acid = ramp(xyz.outputs["Y"], .05, .49, "000000", "beff34")
        tint = node("ShaderNodeMixRGB")
        tint.blend_type = "MULTIPLY"
        tint.inputs[0].default_value = .85
        graph.links.new(paint, tint.inputs[1])
        graph.links.new(ramp(xyz.outputs["Y"], .10, .54, "ffffff", "78ff42"), tint.inputs[2])
        graph.links.new(tint.outputs[0], base)
        graph.links.new(acid, glow)
        strength.default_value = .74
    elif unit == "adept":
        # The reference scan has only base colour. Pick out the cyan blade.
        blue = node("ShaderNodeSeparateColor")
        graph.links.new(paint, blue.inputs[0])
        graph.links.new(ramp(blue.outputs["Blue"], .18, .7, "000000", "39e6ff"), glow)
        strength.default_value = .55
        shader.inputs["Roughness"].default_value = .54
