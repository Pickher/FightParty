"""Foot placement and two-handed carbine control for the Dot expedition trooper.

Cycles are in place, facing +X. Ramp clips use a vertical root; advance its
origin by 1.26 horizontal metres per cycle and sample the floor under it.
"""
from math import atan, cos, sin, tau
import numpy as np

GRADE = .948 / 2.868
# Toe-to-heel contact outline of the two boots relative to the ankle (metres).
SOLE = np.array([[.2398, -.1474], [.2281, -.1552], [.1773, -.163],
                 [-.0842, -.163], [-.0998, -.1591]])


def _plant(rig, clip, t, side):
    """Anchor each contact in the moving floor frame, then roll over the toe."""
    wounded = clip == 'limp'
    start = 0. if side > 0 else (.343 if wounded else .5)
    u = (t - start) % 1.
    if wounded:
        # The right boot takes little weight and brushes the ground in recovery.
        stance, first, height, push, strike = (
            (.415, .207, .048, .185, .015) if side > 0 else
            (.716, .271, .119, .475, .103))
        length = .99
    else:
        stance = .434 if clip == 'move' else .452
        length = 1.26
        first = .5*length*stance - .042
        height = {'move': .157, 'exit': .178, 'board': .218, 'cabin': .154}[clip]
        push, strike = .575, .113

    rise = (u - stance) / (1. - stance)
    swing = rig.smooth(0., 1., rise)
    contact = first - length * (u - swing)
    lift = height * sin(.5*tau*max(0.,rise))
    if wounded and side > 0:
        contact -= .064 * sin(tau*swing)**2 * (1.-swing)
    # Foot angle is measured from the ground, including during descent.
    toe = rig.smooth(.59*stance, stance+.046, u) * (1.-rig.smooth(.21, .82, rise))
    heel = 1.-rig.smooth(.0, .105, u) + rig.smooth(.66, .96, rise)
    pitch = strike*heel - push*toe
    h = np.max(-SOLE[:,0]*sin(pitch) - SOLE[:,1]*cos(pitch))
    pivot = -.084 if pitch > 0. else .202
    dx = pivot*(1.-cos(pitch)) - .16*sin(pitch)

    slope = {'board': GRADE, 'exit': -GRADE}.get(clip, 0.)
    a = atan(slope)
    x = contact + dx*cos(a) - h*sin(a)
    y = contact*slope + dx*sin(a) + h*cos(a) + lift
    width = .126 if not wounded else (.161 if side > 0 else .135)
    z = side * (width + .017 * lift / height)
    return np.array([x, y, z]), rig.rot(z=a+pitch)


def stride(rig, clip, t):
    """Build absolute bone frames; each leg and both arms solve to fixed targets."""
    rot, bones = rig.rot, rig.S
    u = tau*t
    step = cos(u)
    weight = cos(u - 1.21)
    spring = cos(2.*u + .39)
    if clip == 'limp':
        # The torso buckles during the short injured contact, then the healthy
        # leg catches it and holds the body up during a much longer recovery.
        load = (.5+.5*cos(u-.98))**3
        recover = (.5+.5*cos(u-4.14))**2
        pelvis = np.array([-.051*load, .934-.098*load+.038*recover,
                           .046*load-.062*recover])
        hip = rot(.083*load-.026*recover, .106*step, -.034*load)
        chest = rot(.189*load-.049*recover, -.215-.094*step, -.164-.203*load)
        head = rot(.14*load-.03, .042*weight, -.024-.25*load)
        grip = np.array([.313-.022*load-.017*step, .046-.013*load, .091+.038*load])
        rifle = rot(y=.975-.119*step) @ rot(-.066-.13*load, 0., -.272-.252*load)
    elif clip in ('cabin','board','exit'):
        climb = clip == 'board'
        drop = clip == 'exit'
        pelvis = np.array([.013 if drop else -.024,
                           (.892 if climb else .882)+.024*spring, .041*weight])
        hip = rot(.025*weight, .127*step, -.119 if climb else -.066)
        chest = rot(.055*weight, -.193-.107*step, (-.456 if climb else -.351)+.032*spring)
        head = rot(.031*weight, -.024*step, (-.246 if drop else -.119)+.021*spring)
        grip = np.array([.348-.015*step, .061+.014*spring, .074-.023*step])
        rifle = rot(y=1.041-.089*step) @ rot(-.097, 0., (-.329 if drop else -.162)+.048*weight)
    else:
        pelvis = np.array([0., .971+.028*spring, .033*weight])
        hip = rot(.022*weight, .135*step, -.036)
        chest = rot(.044*weight, -.194-.132*step, -.172+.029*spring)
        head = rot(.02*weight, -.021*step, -.032+.013*spring)
        grip = np.array([.278-.019*step, .048+.024*cos(2.*u-.32), .076-.032*step])
        rifle = rot(y=.791-.134*step) @ rot(-.058, 0., -.183+.073*weight)

    torso = pelvis + hip @ (bones['Chest'] - bones['Hips'])
    neck = torso + chest @ (bones['Head'] - bones['Chest'])
    weapon = torso + grip
    result = {'Root': (np.zeros(3), rig.I), 'Hips': (pelvis, hip),
              'Chest': (torso, chest), 'Head': (neck, head), 'Carbine': (weapon, rifle)}
    for tag, side in [('R',1),('L',-1)]:
        target, boot = _plant(rig, clip, t, side)
        leg = ['Thigh'+tag, 'Shin'+tag, 'Boot'+tag]
        rig.reach(result, leg, target, np.array([1., 0., .104*side]), boot)
        arm = ['Upper'+tag, 'Fore'+tag, 'Hand'+tag]
        wrist, hand = ((np.array([-.088, 0., .04]), rig.I) if side > 0 else
                       (np.array([.24, -.047, -.078]), rig.frame(rig.Z,rig.X)))
        rig.reach(result, arm, weapon + rifle @ wrist, np.array([-.36,-1.,side*.36]),
                  rifle @ hand @ rig.FINGERS[tag].T)
    return result
