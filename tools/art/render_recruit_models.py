"""Render the static recruitment portraits from the game's authored models.

Blender 4.3+ with Pillow, NumPy and SciPy: blender -b -t 3 -P tools/art/render_recruit_models.py
Append -- and one or more unit IDs to render a subset.
"""
import math
import sys
import tempfile
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/art"))
sys.path.insert(0, str(ROOT / "tools/art/recruit_portraits"))
import protoss_finishes
import scan_finishes

OUTPUT = ROOT / "assets/ui/recruits"
MODELS = ROOT / "assets/models"
PROTOSS_DISPLAY_MODELS = {"sentry", "disruptor", "vanguard", "colossus"}
PORTRAIT_ROLL = {
    "carrier": 30., "sentry": -25.5, "ghost": 9., "dark_templar": 2., "tempest": 18.,
    "raven": 6., "viking": 8., "mutalisk": 13., "archon": 6., "overseer": 7.,
    "oracle": 12., "viper": 6., "rifle": -5.,
}
# Blender Z-up. Most scans face -Y after importing, the Infestor faces +Y.
# Off-axis views separate the claws, antennae, wings and tails at menu size.
ZERG = {
    "zergling": (-.63, -.78, .57), "baneling": (-.74, -.67, .74),
    "roach": (-.56, -.83, .44), "hydralisk": (-.69, -.72, .33),
    "ravager": (-.57, -.82, .52), "piercer": (-.59, -.81, .56),
    "tunneler": (-.62, -.79, .90), "mutalisk": (-.46, -.89, .64),
    "infestor": (.89, .45, .57), "ultralisk": (-.43, -.90, .56),
    "brood_lord": (-.55, -.83, .86), "scourge": (-.53, -.85, 1.25),
    "corruptor": (-.52, -.85, 1.09), "queen": (-.47, -.88, .68),
    "viper": (-.72, -.69, 1.06), "overseer": (-.57, -.82, .47),
}
EXPOSURE = {
    "battlecruiser": .68, "liberator": -.54, "vanguard": -.40,
    "rifle": -1.10, "herc": -.60, "raven": -.45, "widow_mine": -.47, "viking": -.35,
    "adept": .52, "archon": -.37, "mothership": -.89, "observer": -.94,
    "void_ray": -.88, "oracle": -.60, "high_templar": -.18,
    "baneling": -.29, "brood_lord": -.65, "scourge": -.43, "corruptor": -.21,
    "hydralisk": -.38, "ultralisk": .11, "roach": .52, "ravager": .22, "queen": .26,
}

VIEWS = {
    "rifle": (MODELS / "rifle/rifle.glb", (.21, -.98, .45)),
    "hellbat": (MODELS / "hellbat/hellbat.glb", (.9, -1.05, .85)),
    "hellbat_mech": (MODELS / "hellbat_mech/hellbat_mech_rig.glb", (1.0, -.68, .46)),
    "marauder": (MODELS / "marauder/marauder_rig.glb", (1.0, -.55, .33)),
    "banshee": (MODELS / "banshee/banshee_rig.glb", (.72, -1.06, .94)),
    "cyclone": (MODELS / "cyclone/cyclone_rig.glb", (.9, -1.03, .77)),
    "ghost": (MODELS / "ghost/ghost_display.glb", (-.72, -.85, .52)),
    "liberator": (MODELS / "liberator/liberator_rig.glb", (.92, -.67, .84)),
    "medivac": (MODELS / "medivac/medivac.glb", (.79, -.97, 1.02)),
    "mortar": (MODELS / "mortar/mortar_rig.glb", (.83, -1.0, .87)),
    "raven": (MODELS / "raven/raven.glb", (-.48, -.88, .73)),
    "widow_mine": (MODELS / "widow_mine/widow_mine.glb", (-.57, -.82, .7)),
    "herc": (MODELS / "herc/herc.glb", (-.39, -.92, .38)),
    "viking": (MODELS / "viking/viking_rig.glb", (.76, -.66, .93)),
    **{unit: (MODELS / unit / f"{unit}.glb", view) for unit, view in ZERG.items()},
    "viking_assault": (MODELS / "viking/viking_assault_rig.glb", (1.0, -.70, .43)),
    "thor": (MODELS / "thor/thor_rig.glb", (1.0, -.55, .39)),
    "battlecruiser": (MODELS / "battlecruiser/battlecruiser.glb", (.76, -1.0, .94)),
}


def model_scene(unit, source):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    scene = bpy.context.scene
    if unit == "rifle":
        # The armour and rifle share a single mesh. Trim just the studio copy
        # below the magazine to frame the visor and both shoulders at 64 px.
        mesh = next(obj.data for obj in scene.objects if obj.type == "MESH")
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces],
                               plane_co=(0, 0, -.067), plane_no=(0, 0, 1), clear_inner=True)
        bm.to_mesh(mesh)
        bm.free()
    if unit in protoss_finishes.MODEL_UNITS and source.stem == unit:
        protoss_finishes.apply_finish(unit, source, scene)
    scan_finishes.apply(unit, scene)
    if unit == "tempest":
        # Keep the charged sphere legible between the tips of the crescent
        # when the card is reduced to a small roster button.
        scene.objects["ChargeOrb"].scale = (1.10,) * 3
        orb = bpy.data.materials["Storm sphere"].node_tree.nodes.get("Principled BSDF")
        orb.inputs["Emission Strength"].default_value = 1.55
        orb.inputs["Roughness"].default_value = .62
    if unit == "marauder":
        # Use the in-game aiming axes to present the forearm launchers and their bores.
        for side in ("P", "N"):
            mount = scene.objects["Shoulder" + side]
            bore = scene.objects["ArmMuzzle" + side].matrix_world.to_quaternion() @ Vector((1, 0, 0))
            pitch = Quaternion((0, -1, 0), -math.asin(bore.z) * .82)
            pitched = pitch @ bore
            yaw = Quaternion((0, 0, 1), -math.atan2(pitched.y, pitched.x) * .70)
            origin = mount.matrix_world.translation.copy()
            turn = (yaw @ pitch).to_matrix().to_4x4()
            mount.matrix_world = Matrix.Translation(origin) @ turn @ Matrix.Translation(-origin) @ mount.matrix_world
        bpy.context.view_layer.update()
    if unit == "thor":
        # Rack sockets and receiver blend shapes are the same ones as the deployed AA pose.
        for tube in ("InnerP", "InnerN", "OuterP", "OuterN"):
            joint = scene.objects["Cannon" + tube]
            joint.matrix_world = scene.objects["Deploy" + tube].matrix_world.copy()
            mesh = scene.objects["Cannon" + tube + "Mesh"].data
            mesh.shape_keys.key_blocks["StowShroud"].value = 0.0
        bpy.context.view_layer.update()
    if unit in {"mortar", "viking"}:
        # The rigs contain world-space reference nodes for the deployed pose.
        prefix = "Air" if unit == "viking" else "Deploy"
        targets = {obj.name.removeprefix(prefix): obj.matrix_world.copy()
                   for obj in scene.objects if obj.name.startswith(prefix)}
        def seat(parent):
            if parent.name in targets:
                parent.matrix_world = targets[parent.name]
                bpy.context.view_layer.update()
            for child in parent.children:
                seat(child)
        for obj in scene.objects:
            if obj.parent is None:
                seat(obj)
    bpy.context.view_layer.update()
    return scene


def geometry_points(scene):
    graph = bpy.context.evaluated_depsgraph_get()
    arrays = []
    for obj in scene.objects:
        if obj.hide_render or obj.type not in {"MESH", "CURVE"}:
            continue
        evaluated = obj.evaluated_get(graph)
        mesh = evaluated.to_mesh()
        xyz = np.empty(len(mesh.vertices) * 3, dtype=np.float32)
        mesh.vertices.foreach_get("co", xyz)
        transform = np.array(evaluated.matrix_world)
        arrays.append(xyz.reshape(-1, 3) @ transform[:3, :3].T + transform[:3, 3])
        evaluated.to_mesh_clear()
    return np.concatenate(arrays)


def softbox(scene, name, center, offset, diameter, power, color, span):
    data = bpy.data.lights.new(name, "AREA")
    data.shape = "DISK"
    data.size = diameter * span
    data.energy = power * span * span
    data.color = color
    light = bpy.data.objects.new(name, data)
    scene.collection.objects.link(light)
    light.location = center + offset * span
    light.rotation_euler = (-offset).to_track_quat("-Z", "Y").to_euler()


def render(unit, temp, output=OUTPUT):
    protoss = unit in protoss_finishes.MODEL_UNITS
    if protoss:
        stem = unit + "_display" if unit in PROTOSS_DISPLAY_MODELS else unit
        if unit in {"stalker", "tempest"}:
            stem = unit + "_rig"
        source = MODELS / unit / f"{stem}.glb"
        camera_offset = protoss_finishes.view(unit)
    else:
        source, camera_offset = VIEWS[unit]
    scene = model_scene(unit, source)
    points = geometry_points(scene)
    span = float(np.ptp(points, axis=0).max())
    if unit == "ghost":
        # Frame the visor, chest and rifle receiver together in the small enlistment slot.
        points = points[(points[:, 2] >= .52) & (points[:, 2] <= 1.50)]
    front = Vector(camera_offset).normalized()
    rotation = (-front).to_track_quat("-Z", "Y")
    if unit in PORTRAIT_ROLL:
        rotation = rotation @ Quaternion((0, 0, 1), math.radians(PORTRAIT_ROLL[unit]))
    right = rotation @ Vector((1, 0, 0))
    up = rotation @ Vector((0, 1, 0))

    # Frame the transformed vertices on the sensor, including rifle accessories,
    # rather than the bounding boxes of the rig's empty animation markers.
    def extent(direction):
        projected = points @ np.array(direction)
        return (projected.min() + projected.max()) * .5, np.ptp(projected)
    cx, width = extent(right)
    cy, height = extent(up)
    cz, _ = extent(front)
    center = right * cx + up * cy + front * cz
    data = bpy.data.cameras.new("Recruit camera")
    data.type = "ORTHO"
    data.ortho_scale = max(width, height) / .90
    if unit == "sentry":
        # Balance the trailing fins on the left with the prow on the right.
        data.shift_x = -.033
    camera = bpy.data.objects.new("Recruit camera", data)
    scene.collection.objects.link(camera)
    camera.rotation_euler = rotation.to_euler()
    camera.location = center + front * span * 5.0
    scene.camera = camera

    # Broader light and less frontal fill keep the raised ornament readable
    # across adjoining gold and ivory plates.
    if protoss:
        key_size, key, fill, warm, cool = 1.86, 138, 43, 80, 53
        warm_tint, cool_tint = (.97, .86, .68), (.61, .81, 1.)
    elif unit in ZERG:
        key_size, key, fill, warm, cool = 1.62, 155, 96, 116, 122
        warm_tint, cool_tint = (1., .66, .36), (.47, .68, 1.)
    else:
        key_size, key, fill, warm, cool = 1.55, 170, 89, 145, 98
        warm_tint, cool_tint = (1., .68, .39), (.66, .59, 1.)
    softbox(scene, "Cool upper key", center, front*1.65 - right*1.0 + up*1.8,
            key_size, key, (.78, .89, 1.0), span)
    softbox(scene, "Face fill", center, front*1.75 + right*1.5 + up*.20,
            1.70, fill, (.96, .88, .83), span)
    softbox(scene, "Amber edge", center, -front*.88 + right*1.18 + up*1.20,
            .95, warm, warm_tint, span)
    softbox(scene, "Violet edge", center, -front*.68 - right*1.60 + up*.45,
            1.1, cool, cool_tint, span)
    if unit == "rifle":
        # Separate the dark receiver and magazine from the shop backdrop.
        softbox(scene, "Rifle fill", center, front*.98 - up*1.2 + right*.12,
                1.3, 48, (.56, .75, 1.), span)
    scene.world = bpy.data.worlds.new("Recruit studio")
    scene.world.use_nodes = True
    background = scene.world.node_tree.nodes["Background"]
    background.inputs["Color"].default_value = (.66, .74, .88, 1)
    background.inputs["Strength"].default_value = .33

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 40
    if unit in ZERG:
        scene.cycles.max_bounces = 4
    scene.cycles.seed = 7
    scene.cycles.use_denoising = False
    scene.render.resolution_x = scene.render.resolution_y = 448
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.view_settings.exposure = EXPOSURE.get(unit, 0.0)
    if unit in {"sentry", "disruptor", "dark_templar", "tempest", "archon", "raven", "rifle"}:
        # Preserve saturated colours in the visor, energy cores and blade edges.
        scene.view_settings.view_transform = "Khronos PBR Neutral"
        scene.view_settings.look = "None"
        scene.view_settings.exposure = EXPOSURE.get(unit, -.19 if unit == "dark_templar" else -.48)
    scene.render.filepath = str(temp)
    bpy.ops.render.render(write_still=True)
    with Image.open(temp) as image:
        portrait = "agent" if unit == "ghost" else unit
        image.resize((256, 256), Image.Resampling.LANCZOS).save(output / f"{portrait}.png",
                                                                optimize=True)


def render_many(units, output=OUTPUT):
    """Keep the main renderer and the older faction entry points in sync."""
    units = ["ghost" if unit == "agent" else unit for unit in units]
    for unit in units:
        if unit not in VIEWS and unit not in protoss_finishes.MODEL_UNITS:
            raise ValueError(f"Unknown recruit model: {unit}")
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp_dir:
        for unit in units:
            render(unit, Path(temp_dir) / "portrait.png", output)


if __name__ == "__main__":
    units = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [*VIEWS, *protoss_finishes.MODEL_UNITS]
    render_many(units)
