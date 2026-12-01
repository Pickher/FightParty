"""Build the editable battlefield and its two orthographic game textures with Blender."""

import argparse
from pathlib import Path
import sys
import tempfile

import bpy
from mathutils import Vector
from PIL import Image

HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[2] / "assets/maps/dry_basin"
SOURCE = ASSETS / "source"
WIDTH, HEIGHT = 196, 118
sys.path.insert(0, str(HERE))

from facilities import build_facilities
from terrain import build_terrain


def set_lighting(scene):
    world = bpy.data.worlds.new("Open desert sky")
    world.use_nodes = True
    background = world.node_tree.nodes.get("Background")
    background.inputs["Color"].default_value = (0.77, 0.84, 0.96, 1)
    background.inputs["Strength"].default_value = 0.52
    scene.world = world

    sun = bpy.data.lights.new("Late morning sun", "SUN")
    sun.energy = 2.0
    sun.angle = 0.13
    sun.color = (1, 0.94, 0.85)
    obj = bpy.data.objects.new(sun.name, sun)
    scene.collection.objects.link(obj)
    obj.rotation_euler = Vector((0.55, -0.66, -1.12)).to_track_quat("-Z", "Y").to_euler()


def render(scene, path, size, target, eye, width, samples):
    data = bpy.data.cameras.new("Orthographic lens")
    camera = bpy.data.objects.new("Bake camera", data)
    scene.collection.objects.link(camera)
    camera.location = eye
    direction = Vector(target) - Vector(eye)
    # Keep the map's north edge at the top of a vertical shot.
    if direction.x or direction.y:
        camera.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    data.type = "ORTHO"
    data.sensor_fit = "HORIZONTAL"
    data.ortho_scale = width
    data.clip_end = 600
    scene.camera = camera
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 3
    scene.cycles.seed = 18
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(camera, do_unlink=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--draft", type=Path, help="Only render a quarter-size overhead proof.")
    parser.add_argument("--perspective", type=Path, help="Only render an oblique view of the model.")
    options = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.name = "Dry Basin Mining Station"
    image = bpy.data.images.load(str(SOURCE / "soil-color.jpg"))
    build_terrain(image)
    build_facilities()

    if not (options.draft or options.perspective):
        bpy.ops.export_scene.gltf(
            filepath=str(SOURCE / "dry_basin.glb"), export_format="GLB",
            export_yup=True, export_extras=True, export_cameras=False, export_lights=False,
            export_animations=False, export_image_format="AUTO",
        )

    set_lighting(scene)
    center = (WIDTH / 2, -HEIGHT / 2, 0)
    if options.perspective:
        # The studio backdrop is visible to the camera only, preserving the same daylight.
        tree = scene.world.node_tree
        backdrop = tree.nodes.new("ShaderNodeBackground")
        backdrop.inputs["Color"].default_value = (0.020, 0.028, 0.039, 1)
        mix = tree.nodes.new("ShaderNodeMixShader")
        tree.links.new(tree.nodes.new("ShaderNodeLightPath").outputs["Is Camera Ray"], mix.inputs[0])
        tree.links.new(tree.nodes.get("Background").outputs[0], mix.inputs[1])
        tree.links.new(backdrop.outputs[0], mix.inputs[2])
        tree.links.new(mix.outputs[0], tree.nodes.get("World Output").inputs["Surface"])
        render(scene, options.perspective, (1700, 900), center, (112, -199, 118), 224, 16)
        return
    eye = (center[0], center[1], 90)
    if options.draft:
        render(scene, options.draft, (WIDTH * 5, HEIGHT * 5), center, eye, WIDTH, 4)
        return
    with tempfile.TemporaryDirectory() as tmp:
        plate = Path(tmp) / "overhead.png"
        render(scene, plate, (WIDTH * 16, HEIGHT * 16), center, eye, WIDTH, 12)
        with Image.open(plate) as baked:
            baked.save(ASSETS / "ground.webp", quality=94, method=6)
            overview = baked.resize((WIDTH * 2, HEIGHT * 2), Image.Resampling.LANCZOS)
            overview.save(ASSETS / "overview.webp", quality=93, method=6)


if __name__ == "__main__":
    main()
