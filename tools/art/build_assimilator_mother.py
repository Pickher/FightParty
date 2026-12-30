"""Pose the original continuous V4 mother. Run with Python 3 and NumPy."""
from math import sin, cos, tau

import numpy as np
from mother_fragments import BREAK, MotherSource


def rise(a, b, x):
    u = np.clip((x-a)/(b-a), 0., 1.)
    return u*u*(3.-2.*u)


# The mouth, dorsal vent and eye anchors use the very same deformation as
# the body. +Z is the broad seven-eyed crown. The intake opens towards -Z.
ANCHORS = {'Intake': (0., .146, -.903), 'Vent': (0., 1.137, -.153),
           'Crown': (0., .758, .84), 'Outlet': (0., .128, .869),
           'Flank': (-.85, .239, -.018)}


def rig(points):
    v = np.vstack([points, list(ANCHORS.values())])
    x, y, z = v.T
    a = np.abs(x)
    chest = rise(.04, .62, y)
    foot = 1.-rise(.045, .34, y)
    crown = rise(.46, .77, y)*rise(.09, .52, z)
    fringe = rise(.23, .72, a)*crown
    # The dorsal aperture already points slightly forwards at rest.
    h = y+.34*(z+.153)
    r = np.hypot(x, .945*(z+.153)-.326*(y-1.137))
    vent = rise(.77, 1.09, h)*(1.-rise(.22, .50, r))
    jaw = rise(.61, .85, -z)*(1.-rise(.13, .45, np.hypot(x, y-.146)))
    sac = rise(.10, .44, y)*(1.-rise(.54, .98, y))
    # The broad anterior apron raises at birth. A separate pocket along
    # the lower left flank accepts the rolling ammunition.
    apron = rise(.36, .82, z)*(1.-rise(.24,.54,y))*(1.-rise(.26,.68,a))
    pocket = rise(.50,.80,-x)*(1.-rise(.14,.50,y))*(1.-rise(.18,.53,abs(z)))
    brood = sac*rise(.28,.61,a)
    masks = np.stack([vent, jaw], axis=1)[:len(points)]

    def pose(*, breath=0., lift=0., yaw=0., fan=0., slant=0., intake=-.27,
             swallow=0., open_vent=-.32, push=0., aim=0., step=None,
             pouch=0., receive=0., birth=0., recoil=0., guard=0.):
        # Inflate the paired chambers in sequence, with the mass shifting from
        # the rear to the upper flanks before the launch muscles contract.
        swell = breath*.10*sac + .23*swallow*sac*rise(-.06, .61, -z)
        dx = x*(1.+swell)
        dy = y*(1.+.075*breath+.065*swallow)+.052*slant*x*chest
        dz = z*(1.+.63*swell)
        if step is not None:
            # A wave of unweighted contact travels from the head to the rear.
            # During the stance part, the local sole slides back by exactly
            # the root displacement, so the planted lip grips the ground.
            q = (step+.41*z+.064*x) % 1.
            phase = tau*q
            go = rise(.22, .78, q)
            arch = rise(.20, .47, q)*(1.-rise(.53, .80, q))
            dy += foot*arch*(.091+.03*np.sin(phase))
            dz += .8*(go-q)*foot+.073*np.sin(phase+.2)*(1.-foot)
            dx += .037*np.sin(phase-.42)*foot+.082*x*np.cos(phase)*foot
            dy += .061*sac*np.cos(phase-.4)
        # Plant the outer lip while the central conversion chamber dilates.
        # The centre valve spreads sideways as the roof lifts. Sink the
        # original luminous membrane inward to form an actual deep throat.
        dx += jaw*x*(.66 if intake<0. else .73)*intake
        dy += jaw*y*(.50 if intake<0. else .57)*intake
        dz -= jaw*(.113 if intake<0. else .095)*intake
        inside = rise(.52,.67,-z)*(1.-rise(.66,.86,-z))
        inside *= 1.-rise(.095,.26,np.hypot(x,y-.22))
        dz += .126*inside*max(intake,0.)
        # Reaction passes through the upper mantle only. The foot still
        # adheres to the ground while retreat and recoil overlap.
        dy += .172*pouch*brood
        dx += .104*pouch*np.sign(x)*brood
        shoulder = rise(.31,.91,y)
        dz -= .154*recoil*shoulder
        dy -= .098*recoil*shoulder
        dy += .156*receive*pocket*rise(.012,.16,y)
        dx += .143*receive*pocket
        dz += .23*receive*pocket*z
        dy += .16*birth*apron*rise(.018,.158,y)
        dx += .42*birth*x*apron
        dz += .112*birth*apron
        dy += guard*(.116*fringe+.058*crown)
        dx += guard*.186*fringe*x
        # Neck lift precedes a delayed opening of the two wing-like crests.
        dx += crown*yaw*(z-.24)*.27+fringe*x*fan*.14
        dz -= crown*yaw*x*.27
        dy += crown*(.116*lift+.058*slant*x)+.133*fan*fringe
        dz += crown*.066*lift-.109*fan*fringe
        # Separate aperture dilation from active extension and forward tilt.
        dx += vent*x*.46*open_vent
        dy += vent*(.267*push-.45*aim*(z+.153))
        dz += vent*(.327*open_vent*(z+.153)+.048*push+.013*aim)
        dx += .126*slant*chest
        return np.stack([dx, dy, dz], axis=1)

    return pose, masks


def build():
    source = MotherSource()
    pose, masks = rig(source.points)
    shapes = {
        'Rest': pose(),
        'Listen': pose(breath=.86, lift=.90, yaw=.94, fan=.32, slant=.38, open_vent=-.48),
        'Watch': pose(breath=.50, lift=.74, yaw=1., fan=.92, slant=.24, open_vent=-.16),
        'Relax': pose(breath=-.67, lift=-.58, yaw=-.48, fan=-.63, slant=-.44,
                      open_vent=-.55, intake=-.41),
        'Glance': pose(lift=.30, yaw=-.87, slant=-.33, fan=.32, intake=-.41)
    }
    move = []
    steps = 18
    for i in range(steps):
        phase = i/steps
        u = tau*phase
        key = f'Creep{i:02d}'
        shapes[key] = pose(step=phase, breath=.57*cos(u-.47), lift=.58*sin(u+.42),
                           fan=.42*sin(u-.67), slant=.75*sin(u), yaw=.53*sin(u+.77),
                           intake=-.35, open_vent=-.32+.14*cos(u))
        move.append((phase*1.8, key, 'linear'))
    move.append((1.8, move[0][1], 'linear'))

    shapes.update({
        'Open': pose(intake=1., breath=.15),
        'Pull': pose(intake=.82, breath=-.29, swallow=.32),
        'Gulp': pose(intake=-.56, swallow=1., breath=.38),
        'Fill': pose(swallow=.26, breath=.26, pouch=.44),
        'Work': pose(swallow=.45, slant=.17, pouch=.12),
        'Ready': pose(pouch=.61, birth=.24, lift=.16),
        'Deliver': pose(birth=1., lift=.56, fan=.36, breath=.38),
        'Spit': pose(birth=.60, breath=-.52, slant=-.27, lift=-.18),
        'Swell': pose(pouch=.68, breath=.17),
        'Pack': pose(pouch=.97, open_vent=-.53, push=.09),
        'Seal': pose(pouch=-.43, breath=-.17),
        'Empty': pose(open_vent=-.91, push=-.34),
        'Receive': pose(receive=1., slant=.24),
        'Feed': pose(receive=.34, pouch=.38),
        'Guard': pose(guard=1., lift=.47, fan=.4),
        'Fire': pose(open_vent=.92, push=.98, aim=.81, fan=.38),
        'Kick': pose(open_vent=.65, push=-.34, aim=-.17, recoil=1., fan=.54),
        'Rebound': pose(open_vent=.23, push=.23, aim=.15, lift=.29, fan=-.23),
        'Flinch': pose(breath=-.59, lift=-.48, yaw=.48, slant=.77, fan=-.49),
        'Counter': pose(breath=.24, lift=.24, yaw=-.45, slant=-.36, fan=.32),
        'Tense': pose(breath=-.69, lift=-.71, fan=-.58, open_vent=-.84,
                      push=-.42, pouch=-.27, slant=-.45),
        'Pressure': pose()*[1.16,1.16,1.14],
    })

    def conversion(seconds):
        return [(0.,'Open'),(.12,'Open'),(.30,'Pull'),(.57,'Gulp'),(.95,'Gulp'),
                (1.31,'Fill'),(seconds*.47,'Work'),(seconds*.67,'Fill'),
                (seconds*.82,'Work'),(seconds,'Ready')]

    # Every channel except the base gait is relative to Rest. The motion
    # controller can compose them without restarting any other clock.
    clips = {
        'idle': [(0.,'Rest'),(.83,'Listen'),(1.23,'Watch'),(2.04,'Relax'),
                 (2.71,'Glance'),(3.2,'Rest')],
        'move': move,
        'retreat': [(1.8-t, key, mode) for t,key,mode in reversed(move)],
        'receive': [(0.,'Rest'),(.28,'Open'),(.5,'Open')],
        'convert': conversion(5.),
        'convert_heavy': conversion(7.),
        'emerge': [(0.,'Ready'),(.115,'Deliver'),(.30,'Spit'),(.62,'Rest')],
        'hatch': [(0.,'Rest'),(3.1,'Swell'),(4.,'Rest'),(6.2,'Swell'),
                  (7.3,'Rest'),(9.77,'Pack'),(10.,'Seal')],
        'settle': [(0.,'Seal'),(.36,'Rest')],
        'load': [(0.,'Rest'),(.17,'Receive'),(.30,'Feed'),(.53,'Rest')],
        'alert': [(0.,'Rest'),(.18,'Guard')],
        'empty': [(0.,'Rest'),(.24,'Empty')],
        # Zero windup. The pressure peak is the launch event itself.
        'fire': [(0.,'Fire'),(.04,'Fire'),(.129,'Kick'),(.28,'Rebound'),(.59,'Rest')],
        'hit': [(0.,'Rest'),(.094,'Flinch'),(.28,'Counter'),(.58,'Rest')],
        'death': [(0.,'Rest'),(.102,'Tense'),(BREAK,'Pressure')]
    }
    count = len(source.points)
    source.burst(shapes,clips['death'],masks)
    markers = {name: np.array([v[count+i] for v in shapes.values()])
               for i, name in enumerate(ANCHORS)}
    geometry = {key: v[:count] for key, v in shapes.items()}
    source.write('mother', geometry, clips,
                 markers=markers, uv2=masks, name='Mother')


if __name__ == '__main__':
    build()
