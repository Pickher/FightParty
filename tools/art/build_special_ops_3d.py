"""Build the rifle soldier and its eight-direction sprites with Blender 4.3.

blender -b -t 8 --python-exit-code 1 -P tools/art/build_special_ops_3d.py -- render
python tools/art/pack_special_ops.py
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'assets/units/rifle'
SOURCE = ROOT / 'assets/models/rifle/rifle.glb'
CACHE = ROOT / 'work/rifle-frames'
# 起始关键帧、图集帧数、游戏播放速率。与 rifle_visual.gd 一致。
STATES = {'idle': (1, 6, 6), 'move': (31, 8, 12),
          'fire': (61, 8, 24), 'death': (91, 16, 16)}
MUZZLE = Vector((.94, -1.05, 1.60))
AIM = Vector((.866, -.5, .025)).normalized()

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(SOURCE), merge_vertices=False)
scene = bpy.context.scene
soldier, = [o for o in scene.objects if o.type == 'MESH']
soldier.name = 'Rifle soldier'
# 将原始模型的脚底对准局部原点，维持原有角色在画面上的大小。
height = soldier.dimensions.z
floor = min(v.co.z for v in soldier.data.vertices)
for v in soldier.data.vertices:
    v.co.z -= floor
    v.co *= 2.6 / height
    v.co.y -= .33

# 骨骼使用统一的局部坐标系。每个 head 是对应关节的实际旋转中心。
arm = bpy.data.armatures.new('Rifle skeleton')
rig = bpy.data.objects.new('Ground anchor', arm)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode='EDIT')


def joint(name, pivot, parent=None):
    bone = arm.edit_bones.new(name)
    bone.head = pivot
    bone.tail = bone.head + Vector((0, .20, 0))
    if parent:
        bone.parent = arm.edit_bones[parent]


joint('Pelvis', (0, 0, 1.15))
joint('Chest', (0, 0, 1.20), 'Pelvis')
joint('Helmet', (-.1, -.2, 1.92), 'Chest')
joint('Rifle', (-.40, -.47, 1.58), 'Chest')
for side, sign in [('L', 1), ('R', -1)]:
    joint('Hip.' + side, (sign*.31, 0, 1.15), 'Pelvis')
    joint('Knee.' + side, (sign*.43, sign*.08, .66), 'Hip.' + side)
    joint('Ankle.' + side, (sign*.47, sign*.08, .24), 'Knee.' + side)
bpy.ops.object.mode_set(mode='OBJECT')
arm.display_type = 'STICK'
bones = rig.pose.bones
groups = {b.name: soldier.vertex_groups.new(name=b.name) for b in bones}
for b in bones:
    b.rotation_mode = 'XYZ'


def ramp(a, b, value):
    t = max(0, min(1, (value-a)/(b-a)))
    return t*t*(3-2*t)


# 只在关节处平滑过渡，避免伸缩靴底、面罩和枪管。所有 UV 缝共用同一套坐标权重。
for v in soldier.data.vertices:
    x, y, z = v.co
    side = 'L' if x > 0 else 'R'
    leg = (1 - ramp(.92, 1.23, z)) * ramp(.01, .17, abs(x))
    shin = 1 - ramp(.57, .76, z)
    foot = 1 - ramp(.18, .32, z)
    upper = (1 - leg) * ramp(1.10, 1.48, z)
    head = ramp(1.79, 2.05, z) * (1-ramp(.19, .38, abs(x+.10))) * (1-ramp(-.18, .08, y))
    grip = (1-ramp(-.54, -.27, y)) * (1-ramp(1.75, 1.91, z))
    grip *= ramp(1.13, 1.30, z)
    upper = max(upper, grip)
    weights = {'Pelvis': 1-leg-upper, 'Hip.'+side: leg*(1-shin),
               'Knee.'+side: leg*shin*(1-foot), 'Ankle.'+side: leg*foot,
               'Helmet': upper*head, 'Rifle': upper*(1-head)*grip,
               'Chest': upper*(1-head)*(1-grip)}
    for name, weight in weights.items():
        if weight > 0:
            groups[name].add([v.index], weight, 'REPLACE')
soldier.parent = rig
soldier.modifiers.new('Skin', 'ARMATURE').object = rig

# 枪口火光随枪骨骼运动，用发光网格照亮枪口附近的装甲。
bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=.14, radius2=0, depth=.64)
flash = bpy.context.object
flash.name = 'Muzzle flash'
for v in flash.data.vertices:
    v.co.z += .32
flash.parent = rig
flash.parent_type = 'BONE'
flash.parent_bone = 'Rifle'
flash.location = MUZZLE - arm.bones['Rifle'].tail_local
flash.rotation_euler = AIM.to_track_quat('Z', 'Y').to_euler()
flame = bpy.data.materials.new('Muzzle light')
flame.use_nodes = True
shader = flame.node_tree.nodes.get('Principled BSDF')
shader.inputs['Emission Color'].default_value = (1, .33, .035, 1)
shader.inputs['Emission Strength'].default_value = 12
flash.data.materials.append(flame)

def pose(state, f):
    _, count, _ = STATES[state]
    phase = math.tau*f/count
    for bone in bones:
        bone.rotation_euler = (0, 0, 0)
        bone.location = (0, 0, 0)
    pelvis, chest, rifle = bones['Pelvis'], bones['Chest'], bones['Rifle']
    flash.hide_render = state != 'fire'
    flash.hide_viewport = flash.hide_render
    flash.scale = (1, 1, 1)
    if state == 'idle':
        chest.location.z = math.sin(phase)*.032
        rifle.rotation_euler.y = math.cos(phase)*.025
    elif state == 'move':
        pelvis.location.z = -.045 + .045*abs(math.cos(phase))
        chest.rotation_euler.z = .095*math.cos(phase)
        chest.rotation_euler.x = .08
        for side, sign in [('L', 1), ('R', -1)]:
            # 摆动腿屈膝，支撑腿的靴底保持水平。
            lift = max(0, sign*math.sin(phase))
            thigh = sign*.36*math.cos(phase) - .42*lift
            knee = .84*lift
            bones['Hip.'+side].rotation_euler.x = thigh
            bones['Knee.'+side].rotation_euler.x = knee
            bones['Ankle.'+side].rotation_euler.x = -thigh-knee+.18*lift
    elif state == 'fire':
        # 待机时横持枪。瞄准时髋、肩共同转向，使枪管与目标方向平行。
        kick = (.02, .12, .065, .025, .01, .115, .065, .035)[f]
        pelvis.rotation_euler.z = -.53
        chest.rotation_euler.z = -math.atan2(AIM.x, -AIM.y) + .53
        bones['Helmet'].rotation_euler.z = .46
        chest.location.y = kick*.46
        rifle.location = -AIM*kick*.70
        rifle.rotation_euler.y = -kick*.32
        flash.scale = (1, 1, (.93, .59, .33, .19, 1.10, .74, .41, .22)[f])
    else:
        # 绕髋部后仰，先腾空再着地。平面击退位移由游戏按受击方向处理。
        t = f/(count-1)
        flight = min(t/.74, 1.0)
        fall = ramp(0, 1, flight)
        arc = math.sin(math.pi*flight)
        bounce = math.sin(math.pi*max(0, t-.74)/.26)
        pelvis.location.z = .63*arc - .55*fall + .09*bounce
        pelvis.rotation_euler.x = -1.47*fall + .1*bounce
        chest.rotation_euler.y = .30*arc + .07*fall
        for side, sign in [('L', 1), ('R', -1)]:
            hip = bones['Hip.'+side]
            hip.rotation_euler.x = -.40*arc + sign*.1*fall
            hip.rotation_euler.y = -sign*.20*fall
            bones['Knee.'+side].rotation_euler.x = .60*arc + .17*fall


def light(name, location, power, color, size):
    bpy.ops.object.light_add(type='AREA', location=location)
    obj = bpy.context.object
    obj.name = name
    obj.data.energy = power
    obj.data.color = color
    obj.data.shape = 'DISK'
    obj.data.size = size
    obj.rotation_euler = (Vector((0, 0, 1.2))-obj.location).to_track_quat('-Z', 'Y').to_euler()


scene.world = bpy.data.worlds.new('Studio')
scene.world.color = (.35, .35, .35)
light('Key', (-3, -4, 7), 540, (1, .95, .88), 4)
light('Cool rim', (3, 3, 5), 700, (.60, .78, 1), 3)
light('Fill', (2, -4, 3), 170, (.75, .86, 1), 3)
bpy.ops.object.camera_add(location=(0, -7, 9))
cam = bpy.context.object
cam.rotation_euler = (Vector((0, 0, 1.05))-cam.location).to_track_quat('-Z', 'Y').to_euler()
cam.data.type = 'ORTHO'
cam.data.ortho_scale = 7.2
scene.camera = cam
scene.render.engine = 'CYCLES'
scene.cycles.samples = 16
scene.cycles.use_denoising = False
scene.render.resolution_x = scene.render.resolution_y = 192
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGBA'
scene.render.film_transparent = True
scene.view_settings.view_transform = 'Khronos PBR Neutral'
scene.view_settings.exposure = -.45
scene.render.fps = 24
scene.frame_end = 114


def frame_id(state, f):
    start, _, fps = STATES[state]
    return start + round(f*scene.render.fps/fps)


# 模型、动作和贴图共同保存，八个方向只旋转同一个骨架。
for state, (start, count, _) in STATES.items():
    scene.timeline_markers.new(state, frame=start)
    for f in range(count):
        pose(state, f)
        key = frame_id(state, f)
        for bone in bones:
            for prop in ('location', 'rotation_euler'):
                bone.keyframe_insert(data_path=prop, frame=key)
        for prop in ('hide_render', 'hide_viewport', 'scale'):
            flash.keyframe_insert(data_path=prop, frame=key)

rig.rotation_euler.z = math.pi/4
scene.frame_set(1)
bpy.context.view_layer.update()
anchor = world_to_camera_view(scene, cam, Vector((0, 0, 0)))
settings = {'frame_size': 192, 'anchor': [round(anchor.x*192, 2), round((1-anchor.y)*192, 2)],
            'camera_elevation_degrees': 48.6, 'ortho_scale': 7.2}
assert settings['anchor'] == [96, 114.5]
(OUT/'source/render-settings.json').write_text(json.dumps(settings, indent=2)+'\n', encoding='utf-8')
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'source/special_ops.blend'), compress=True)


def render(state, f, direction, target):
    rig.rotation_euler.z = (2-direction)*math.pi/4
    scene.frame_set(frame_id(state, f))
    scene.render.filepath = str(target)
    bpy.ops.render.render(write_still=True)


if sys.argv[-1] == 'render':
    CACHE.mkdir(parents=True, exist_ok=True)
    for state, (_, count, _) in STATES.items():
        for direction in range(8):
            for f in range(count):
                render(state, f, direction, CACHE/f'{state}_{direction}_{f:02d}.png')
else:
    scene.render.resolution_x = scene.render.resolution_y = 640
    scene.cycles.samples = 48
    cam.data.ortho_scale = 4.4
    for direction, name in [(1, 'model-preview'), (5, 'model-back'), (3, 'model-side')]:
        render('idle', 0, direction, OUT/(name+'.png'))
