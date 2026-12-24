"""Build the rifle soldier and its eight-direction sprites with Blender 4.3.

blender -b -t 8 --python-exit-code 1 -P tools/art/build_special_ops_3d.py -- render
python tools/art/pack_special_ops.py
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from bpy_extras.object_utils import world_to_camera_view

sys.path.insert(0, str(Path(__file__).resolve().parent))
from special_ops_motion import AIM, HEIGHT, P, pose
from special_ops_rifle import detach
from special_ops_fx import MuzzleFX

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'assets/units/rifle'
SOURCE = ROOT / 'assets/models/rifle/rifle.glb'
CACHE = ROOT / 'work/rifle-frames'
# 起始关键帧、图集帧数、游戏播放速率。与 rifle_visual.gd 一致。
STATES = {'idle': (1, 6, 6), 'move': (31, 8, 12),
          'fire': (61, 8, 24), 'death': (91, 16, 16)}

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
    v.co *= HEIGHT / height
    v.co.y -= .33

gun, sleeves = detach(soldier)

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


joint('pelvis', P['pelvis'])
joint('chest', P['chest'], 'pelvis')
joint('head', P['head'], 'chest')
joint('weapon', P['weapon'], 'chest')
for suffix in ('L', 'R'):
    for chain in [('pelvis', 'thigh', 'shin', 'boot'), ('chest', 'arm', 'forearm', 'hand')]:
        parent = chain[0]
        for segment in chain[1:]:
            name = segment + suffix
            joint(name, P[name], parent)
            parent = name
bpy.ops.object.mode_set(mode='OBJECT')
arm.display_type = 'STICK'
bones = rig.pose.bones


def ramp(a, b, value):
    t = max(0, min(1, (value-a)/(b-a)))
    return t*t*(3-2*t)


# Weights are functions of rest position, including across UV seams.
def weights(point, is_arm):
    x, y, z = point
    left = x > 0.
    side = 'L' if left else 'R'
    # The shin plates rise above the joint at the front of the knee.
    knee = P['shin'+side]
    shin = 1 - ramp(-.095, .082, z-knee.z+.43*min(0., y-knee.y))
    boot = 1 - ramp(.26, .47, z)
    leg = 1-ramp(1.10, 1.42, z)
    leg *= 1-ramp(.89, 1.18, z)*(1-ramp(.018, .184, abs(x))*ramp(-.50, -.30, y))
    head = ramp(2.04, 2.16, z)*(1-ramp(.21, .31, abs(x+.136)))*(1-ramp(-.21, -.018, y))
    # Leave the shoulder bells on the cuirass. Blend the grey sleeves
    # separately from the black gloves so both hands follow the stock.
    if is_arm:
        shoulder = ramp(1.79, 1.95, z)
        if left:
            lower = 1-ramp(-.54, -.325, y+.34*(z-1.48))
            glove = 1-ramp(-.72, -.575, y+.29*(z-1.46))
        else:
            lower = 1-ramp(-.415, -.157, y+.68*(z-1.67))
            glove = ramp(-.657, -.48, x)*(1-ramp(-.45, -.372, y))
        wrist = (1-shoulder)*(1-glove)
        return {'chest': shoulder, 'arm'+side: wrist*(1-lower),
                'forearm'+side: wrist*lower, 'hand'+side: (1-shoulder)*glove}
    trunk = 1-leg
    upper = ramp(1.23, 1.60, z)
    return {'pelvis': trunk*(1-upper), 'chest': trunk*upper*(1-head), 'head': trunk*upper*head,
            'thigh'+side: leg*(1-shin), 'shin'+side: leg*shin*(1-boot), 'boot'+side: leg*shin*boot}


for part in (soldier, sleeves):
    groups = {b.name: part.vertex_groups.new(name=b.name) for b in bones if b.name != 'weapon'}
    for vertex in part.data.vertices:
        for name, weight in weights(vertex.co, part == sleeves).items():
            if weight > 0:
                groups[name].add([vertex.index], weight, 'REPLACE')
    part.parent = rig
    part.modifiers.new('Skin', 'ARMATURE').object = rig

# The original scan has no surfaces behind the gun or inside the arm
# joints. Fit under-armour to the sockets exposed by the release animation.
def socket_pad(name, bone, center, radii, material):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=1.)
    part = bpy.context.object
    part.name = name
    part.scale = radii
    part.data.materials.append(material)
    for face in part.data.polygons:
        face.use_smooth = True
    part.parent = rig
    part.parent_type = 'BONE'
    part.parent_bone = bone
    part.location = Vector(center) - arm.bones[bone].tail_local


graphite = soldier.data.materials[-1]
socket_pad('Chest lining', 'chest', (-.096, -.197, 1.63), (.412, .217, .276), graphite)
for side in ('L', 'R'):
    shoulder = 'arm' + side
    elbow = 'forearm' + side
    glove = 'hand' + side
    socket_pad('Upper sleeve '+side, shoulder, P[shoulder].lerp(P[elbow], .42), (.148, .16, .216), graphite)
    socket_pad('Elbow joint '+side, elbow, P[elbow], (.099, .101, .107), graphite)
    socket_pad('Glove lining '+side, glove, P[glove], (.132, .14, .125), graphite)


# Rigid rifle and muzzle share one bone, including the independent drop.
gun.parent = rig
gun.parent_type = 'BONE'
gun.parent_bone = 'weapon'
gun.location = -arm.bones['weapon'].tail_local
socket = bpy.data.objects.new('Muzzle socket', None)
scene.collection.objects.link(socket)
socket.parent = gun
socket.location = P['muzzle']
socket.rotation_euler = AIM.to_track_quat('-Y', 'Z').to_euler()
fx = MuzzleFX(socket, HEIGHT)


def apply_pose(state, f):
    transforms = pose(state, f, STATES[state][1])
    for bone in bones:
        relative = transforms[bone.name]
        if bone.parent:
            relative = transforms[bone.parent.name].inverted() @ relative
        pivot = Matrix.Translation(P[bone.name])
        bone.matrix_basis = pivot.inverted() @ relative @ pivot
    fx.update(f if state == 'fire' else None)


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
scene.cycles.max_bounces = 3
scene.render.use_persistent_data = True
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
last_rotation = {}
for state, (start, count, _) in STATES.items():
    scene.timeline_markers.new(state, frame=start)
    for f in range(count):
        apply_pose(state, f)
        key = frame_id(state, f)
        for bone in bones:
            # Keep equivalent quaternion signs continuous in the editable
            # timeline, especially during the rifle's free spin.
            q = bone.rotation_quaternion.copy()
            if bone.name in last_rotation and q.dot(last_rotation[bone.name]) < 0:
                q.negate()
                bone.rotation_quaternion = q
            last_rotation[bone.name] = q
            for prop in ('location', 'rotation_quaternion'):
                bone.keyframe_insert(data_path=prop, frame=key)
        for obj in fx.parts:
            for prop in ('hide_render', 'hide_viewport'):
                obj.keyframe_insert(data_path=prop, frame=key)
        fx.light.data.keyframe_insert(data_path='energy', frame=key)

# The unused gap between shot and fall markers should not hold a lit flash.
fx.update(None)
for obj in fx.parts:
    for prop in ('hide_render', 'hide_viewport'):
        obj.keyframe_insert(data_path=prop, frame=frame_id('fire', STATES['fire'][1]))
fx.light.data.keyframe_insert(data_path='energy', frame=frame_id('fire', STATES['fire'][1]))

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
