"""Pose a two-handed gunner. Rest pivots are in Blender space, forward -Y, Z up.

Return rest-to-pose matrices. Keep the rifle and both gloves together, solve
the limbs from the grips and the foot plants rather than swinging rigid legs.
The sprite player applies world travel and the incoming hit vector.
"""
from math import atan2, cos, sin, sqrt, tau
from mathutils import Euler, Matrix, Vector, Quaternion

T = Matrix.Translation
UP = Vector((0, 0, 1))


def rotate(pivot, x=0., y=0., z=0.):
    return T(pivot) @ Euler((x, y, z)).to_matrix().to_4x4() @ T(-pivot)


def curve(keys, frame):
    """Hermite interpolation with flat tangents at the ends of a one-shot."""
    i = int(frame)
    t = frame - i
    def key(j):
        return keys[max(0, min(len(keys) - 1, j))]
    a, b, c, d = (key(j) for j in range(i - 1, i + 3))
    return b + .5 * t * (c-a + t * (2*a-5*b+4*c-d + t*(3*(b-c)+d-a)))


def stride(keys, phase):
    return curve([keys[-1], *keys, *keys[:2]], 1 + (phase % 1) * len(keys))


def limb(start, middle, end, origin, goal, pole):
    """Two-link IK. Clamp the goal to keep the armour rigid at full reach."""
    upper, lower = middle - start, end - middle
    a, b = upper.length, lower.length
    direction = goal - origin
    distance = min(a + b - .0001, max(abs(a - b) + .0001, direction.length))
    direction.normalize()
    along = (a*a - b*b + distance*distance) / (2*distance)
    bend = (pole - direction * pole.dot(direction)).normalized()
    joint = origin + along*direction + sqrt(max(0, a*a - along*along))*bend
    tip = origin + distance*direction
    top = T(origin) @ upper.rotation_difference(joint-origin).to_matrix().to_4x4() @ T(-start)
    bottom = T(joint) @ lower.rotation_difference(tip-joint).to_matrix().to_4x4() @ T(-middle)
    return top, bottom, tip


# Pivots on the 2.6-unit red armour scan. Anatomical left is +X.
HEIGHT = 2.6
AIM = Vector((.899, -.436, .045)).normalized()
YAW = atan2(AIM.x, -AIM.y)
P = {key: Vector(value) for key, value in {
    "pelvis": (-.068, .024, 1.278), "chest": (-.083, 0., 1.415),
    "head": (-.136, -.267, 2.115), "weapon": (-.37, -.44, 1.56),
    "muzzle": (.975, -1.145, 1.625),
    "thighL": (.23, .09, 1.304), "thighR": (-.388, -.03, 1.31),
    "shinL": (.295, -.018, .96), "shinR": (-.45, -.105, 1.0),
    "bootL": (.46, .213, .29), "bootR": (-.46, -.034, .29),
    "armL": (.505, -.209, 1.971), "armR": (-.753, -.085, 1.97),
    "forearmL": (.54, -.425, 1.488), "forearmR": (-.73, -.298, 1.681),
    "handL": (.448, -.709, 1.426), "handR": (-.413, -.525, 1.465),
}.items()}


def pose(state, frame, count):
    """Offsets are fractions of the standing height. Angles are in radians."""
    t = frame / count
    phase = tau*t
    sway, breath = sin(phase), cos(phase)
    step = state == "move"
    dead = state == "death"
    fall = frame * 15 / (count-1)
    h = HEIGHT
    p = P
    base, neck, butt = p["pelvis"], p["head"], p["weapon"]
    result = {}
    release = 0.
    if dead:
        # First the chest snaps back, then the legs lift. Land on the pack,
        # rebound once, twist onto one shoulder and let the feet drop last.
        pitch = curve([0, -.05, -.20, -.40, -.61, -.82, -1., -1.18,
                       -1.37, -1.58, -1.44, -1.48, -1.57, -1.545, -1.56, -1.56], fall)
        lift = curve([0, .116, .204, .258, .273, .245, .183, .079, -.063,
                      -.29, -.24, -.245, -.299, -.29, -.301, -.301], fall)
        twist = curve([0, -.13, -.22, -.28, -.22, -.14, -.02, .12, .22,
                       .36, .30, .25, .20, .175, .17, .17], fall)
        hips = T(UP*(h*lift)) @ rotate(base, pitch, twist, -.45*twist)
        arch = curve([0, -.35, -.44, -.34, -.16, .03, .13, .17, .11,
                      -.08, .11, .06, .01, 0, 0, 0], fall)
        chest = hips @ rotate(base, arch, -.39*twist, .4*twist)
        head = chest @ rotate(neck, -.65*arch + .125*min(fall, 2), .12*twist, .7*twist)
        fling = curve([0, -.08, -.46, -.68, -.84, -.9, -.72, -.5,
                       -.31, -.07, -.19, -.13, .08, .04, .09, .09], fall)
        weapon = chest @ rotate(butt, .55*fling, .52*fling, .14*fling)
        # The rifle clears both hands on the third frame. Rotate it around
        # its mass centre, then let it hit the ground independently of the pack.
        if fall > 2:
            release = min(1., (fall-2)/4)
            release *= release*(3-2*release)
            center = butt.lerp(p["muzzle"], .46)
            start = pose("death", 2, 16)["weapon"]
            airborne = min((fall-2)/9, 1.)
            travel = min((fall-2)/11, 1.)
            landing = Vector((-.513*h, -.289*h, .052*h))
            destination = (start @ center).lerp(landing, travel*(1.55-.55*travel))
            destination.z = ((start @ center).z*(1-airborne) + landing.z*airborne
                             + 1.75*h*airborne*(1-airborne)
                             + h*curve([0, .054, .03, .004, 0], max(fall-11, 0)))
            axis = Quaternion((0, 0, 1), YAW)
            turn = (start.to_quaternion() @ axis).slerp(Euler((0, -1.57, -.28)).to_quaternion(), airborne)
            spin = Quaternion((0,1,0), -tau*airborne + curve([0,.22,.11,-.02,0], max(fall-11,0)))
            weapon = T(destination) @ (turn @ spin @ axis.inverted()).to_matrix().to_4x4() @ T(-center)
    elif step:
        # Opposite rotations of chest and pelvis keep the muzzle centred.
        roll = sin(phase-.3)
        hips = T(Vector((.032*roll, 0, -.045 + .019*cos(2*phase+.85)))*h) @ rotate(base, 0, .05*roll, .113*breath)
        chest = T(hips @ base - base) @ rotate(p["chest"], .088+.028*sin(2*phase), -.042*roll, -.135-.095*breath)
        head = chest @ rotate(neck, -.091, .036*roll, .109+.081*breath)
        weapon = chest @ rotate(butt, .052+.04*sin(2*phase-.55), .046, -.054+.066*breath)
    elif state == "fire":
        kick = stride([1., .27, .65, .09, .96, .48, .8, .17], t)
        hips = T(Vector((0., .012*kick, -.093))) @ rotate(base, 0., 0., -.33)
        chest = T(Vector((.03, .065*kick, -.087))) @ rotate(base, .12-.062*kick, -.055, -.756+.018*sway)
        head = chest @ rotate(neck, -.112+.023*kick, -.048, .686-.018*sway)
        # The imported gun points across the chest. First remove its rest
        # yaw, then bring the stock to the shoulder along the shot axis.
        mount = Vector((-.52, -.04+.119*kick, 1.792+.018*kick))
        pitch = Euler((.054-.041*kick, -.022, 0.)).to_matrix().to_4x4()
        weapon = T(mount) @ pitch @ Matrix.Rotation(-YAW, 4, 'Z') @ T(-butt)
    else:
        hips = T(Vector((.010*sway, 0., -.005+.005*breath))*h)
        chest = hips @ rotate(p["chest"], .016+.018*sway, -.012*sway, .048*sway)
        head = chest @ rotate(neck, -.028+.03*breath, .018*sway, .223*sin(phase+.5))
        weapon = chest @ rotate(butt, .037+.022*sin(phase-.52), .025, .03*sway)
    result.update(pelvis=hips, chest=chest, head=head, weapon=weapon)

    for side, suffix in [(1, "L"), (-1, "R")]:
        hip, knee, ankle, shoulder, elbow, hand = (p[part+suffix] for part in
            ("thigh", "shin", "boot", "arm", "forearm", "hand"))
        if dead:
            kick = curve([0, .17, .38, .67, .86, .91, .74, .61, .4, .29,
                          .38, .24, .13, .07, .03, .03], max(0, fall-(.9 if side < 0 else 0)))
            splay = min(1., fall/8)
            fold = min(1., max(0., (fall-9)/4)) * (.37 if side == 1 else .06)
            thigh = hips @ rotate(hip, -kick*(.78+.26*side) - fold + (.053-.208*side)*splay, -.23*splay*side, .1*splay*side)
            shin = thigh @ rotate(knee, kick*(.84-.33*side) + fold*1.4)
            boot = shin @ rotate(ankle, .22*kick, 0, side*.34*splay)
        else:
            origin = hips @ hip
            pitch = yaw = 0.
            if step:
                u = (t + (.5 if side < 0 else 0.)) % 1
                # From heel strike through toe-off and folded-leg recovery.
                dy = stride([-.17, -.085, .0, .085, .169, .157, .016, -.121], u)
                dz = stride([.019, .0, .0, .014, .102, .166, .115, .048], u)
                pitch = stride([-.19, 0., 0., .085, .54, .74, .31, -.075], u)
                goal = Vector((.397*side-.04, .083+dy*h, ankle.z+dz*h))
                yaw = -.125*side
            elif state == "fire":
                goal = ankle + Vector((.03*side, -.10*side, 0))
                yaw = -.27
            else:
                goal = ankle
            thigh, shin, foot = limb(hip, knee, ankle, origin, goal, Vector((.10*side if state != "fire" else -.27,-1,0)))
            boot = T(foot-ankle) @ rotate(ankle, pitch, 0, yaw)
        result["thigh"+suffix] = thigh
        result["shin"+suffix] = shin
        result["boot"+suffix] = boot
        grip = weapon @ hand
        if release:
            drop = min((fall-2)/9, 1.)
            reach = chest @ (shoulder + Vector((side*(.06+.075*sin(drop*3.14)), -.177+.143*drop, -.224))*h)
            grip = (start @ hand).lerp(reach, release)
        # Preserve the authored elbow bend in the chest's frame.
        span = hand - shoulder
        pole = elbow - shoulder - (elbow - shoulder).project(span)
        top, lower, tip = limb(shoulder, elbow, hand, chest @ shoulder, grip,
                               chest.to_3x3() @ pole)
        result["arm"+suffix] = top
        result["forearm"+suffix] = lower
        if release:
            grip_rotation = start.to_quaternion().slerp(lower.to_quaternion(), release)
            result["hand"+suffix] = T(tip) @ grip_rotation.to_matrix().to_4x4() @ T(-hand)
        else:
            result["hand"+suffix] = weapon
    return result
