"""Bake the original 远征之星 model, clockwise from right, with Blender 4.3+.

blender -b --factory-startup --python-exit-code 1 -P tools/art/build_expedition_star.py
The CPU renderer and Blender's bundled NumPy are sufficient. No Godot import needed.
"""
import math
from pathlib import Path
from tempfile import TemporaryDirectory

import bpy
import numpy as np
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "data/forces/远征军/远征之星/source"
OUTPUT = ROOT / "assets/units/expedition_star/battle_atlas.webp"
FRAMES, COLUMNS, TILE = 32, 8, 224
SPAN = 1.20  # Orthographic view width in hull lengths.
TILT = math.radians(12)


def setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    bpy.ops.import_scene.gltf(filepath=str(SOURCE / "model_source.glb"))
    ship, = (o for o in scene.objects if o.type == "MESH")
    # glTF +Z faces Blender -Y. Rotate around the actual centre, not the GLB ground pivot.
    bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY", center="BOUNDS")
    ship.location = (0, 0, 0)
    ship.rotation_mode = "XYZ"
    nodes = ship.active_material.node_tree
    shader = next(node for node in nodes.nodes if node.type == "BSDF_PRINCIPLED")
    lamps = nodes.nodes.new("ShaderNodeTexImage")
    lamps.image = bpy.data.images.load(str(SOURCE / "texture_emissive.png"))
    nodes.links.new(lamps.outputs["Color"], shader.inputs["Emission Color"])
    shader.inputs["Emission Strength"].default_value = 2.2

    bpy.ops.object.camera_add(location=(0, -5 * math.sin(TILT), 5 * math.cos(TILT)))
    scene.camera = bpy.context.object
    scene.camera.rotation_euler = (TILT, 0, 0)
    scene.camera.data.type = "ORTHO"
    scene.camera.data.ortho_scale = SPAN * ship.dimensions.y

    scene.world = bpy.data.worlds.new("Cool ambient")
    scene.world.color = (0.32, 0.39, 0.50)
    for position, power, size, color in [
        ((-2, 2, 4), 245, 3, (1.0, 0.90, 0.81)),
        ((2, -3, 2), 105, 4, (0.74, 0.86, 1.0)),
        ((2, 1, -1), 70, 2, (0.50, 0.72, 1.0)),
    ]:
        bpy.ops.object.light_add(type="AREA", location=position)
        light = bpy.context.object
        light.rotation_euler = (-Vector(position)).to_track_quat("-Z", "Y").to_euler()
        light.data.energy, light.data.size, light.data.color = power, size, color

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.seed = 0
    scene.cycles.max_bounces = 2
    scene.cycles.use_denoising = False
    scene.render.use_persistent_data = True
    scene.render.film_transparent = True
    scene.render.resolution_x = scene.render.resolution_y = TILE
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.look = "AgX - Medium High Contrast"
    return scene, ship


def bake():
    scene, ship = setup()
    width, height = TILE * COLUMNS, TILE * (FRAMES // COLUMNS)
    pixels = np.zeros((height, width, 4), dtype=np.float32)
    tile = np.empty((TILE, TILE, 4), dtype=np.float32)
    with TemporaryDirectory() as folder:
        scene.render.filepath = str(Path(folder) / "view.png")
        for frame in range(FRAMES):
            ship.rotation_euler.z = math.pi / 2 - math.tau * frame / FRAMES
            bpy.ops.render.render(write_still=True)
            image = bpy.data.images.load(scene.render.filepath)
            # The render already has the view transform. Copy the encoded RGBA verbatim.
            image.colorspace_settings.name = "Non-Color"
            image.pixels.foreach_get(tile.ravel())
            bpy.data.images.remove(image)
            if tile[:, :, 3].max() == 0 or any(edge[:, 3].any() for edge in (tile[0], tile[-1], tile[:, 0], tile[:, -1])):
                raise RuntimeError(f"Empty or cropped view {frame}")
            row, col = divmod(frame, COLUMNS)
            x, y = TILE * col, height - TILE * (row + 1)  # Blender pixels start at bottom left.
            pixels[y:y+TILE, x:x+TILE] = tile

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    atlas = bpy.data.images.new("Star", width, height, alpha=True)
    atlas.colorspace_settings.name = "Non-Color"
    atlas.pixels.foreach_set(pixels.ravel())
    atlas.file_format = "WEBP"
    atlas.filepath_raw = str(OUTPUT)
    atlas.save(quality=96)


if __name__ == "__main__":
    bake()
