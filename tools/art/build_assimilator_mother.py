"""Pose the original continuous V4 mother. Run with Python 3 and NumPy."""
from math import sin, cos, tau

import numpy as np
from assimilation_glb import Source


def rise(a, b, x):
    u = np.clip((x-a)/(b-a), 0., 1.)
    return u*u*(3.-2.*u)


# The mouth, dorsal vent and eye anchors use the very same deformation as
# the body. +Z is the broad seven-eyed crown. The intake opens towards -Z.
ANCHORS = {'Intake': (0., .146, -.903), 'Vent': (0., 1.137, -.153),
           'Crown': (0., .758, .84)}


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
    masks = np.stack([vent, jaw], axis=1)[:len(points)]

    def pose(*, breath=0., lift=0., yaw=0., fan=0., slant=0., intake=0.,
             swallow=0., open_vent=0., push=0., aim=0., step=None, collapse=0.):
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
        dx += jaw*x*.66*intake
        dy += jaw*y*.50*intake
        dz -= jaw*.113*intake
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
        if collapse:
            dx += collapse*(.17*x-.24*chest)
            dz += collapse*(.114*z-.115*chest)
            dy *= 1.-collapse*(.71-.081*x+.028*np.sin(6.*z))
        return np.stack([dx, dy, dz], axis=1)

    return pose, masks


def build():
    source = Source('同化之母')
    pose, masks = rig(source.points)
    shapes = {
        'Rest': pose(open_vent=-.32, intake=-.27),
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
        'Open': pose(intake=1., breath=.46, lift=.63, fan=.42, open_vent=-.68),
        'Pull': pose(intake=.94, breath=-.71, lift=-.54, fan=-.46, swallow=.37),
        'Gulp': pose(intake=-.69, swallow=1.08, breath=.68, lift=.55, fan=.97),
        'Fill': pose(intake=-.57, swallow=.28, breath=1.43, fan=.64, open_vent=-.65, push=.19),
        'Deliver': pose(intake=1.05, breath=.69, swallow=.51, slant=.35, open_vent=-.68),
        'Spit': pose(intake=.63, breath=-.87, slant=-.43, lift=-.38, fan=-.42),
        'Draw': pose(breath=1.11, lift=.86, fan=.84, intake=-.67, open_vent=.12, push=.19),
        'Brace': pose(breath=-1.06, lift=-.71, fan=-.62, intake=-.51,
                      open_vent=-.43, push=-.21, aim=.06),
        'Load': pose(open_vent=.82, push=.49, aim=.37, lift=-.21, fan=-.37),
        'Fire': pose(open_vent=.93, push=1., aim=.78, breath=.4, lift=.72, fan=.62),
        'Kick': pose(open_vent=.81, push=-.26, aim=-.35, breath=-1.44, lift=-.71, fan=.96),
        'Rebound': pose(open_vent=.38, push=.38, aim=.1, lift=.67, breath=.38, fan=-.28),
        'Flinch': pose(breath=-1.18, lift=-.62, yaw=.63, slant=1.06, fan=-.69, aim=-.26),
        'Counter': pose(breath=.41, lift=.47, yaw=-.61, slant=-.69, fan=.48, aim=.15),
        'Rupture': pose(intake=.70, breath=1.31, slant=-1.12, fan=.77, push=.52, open_vent=.76),
        'Fold': pose(breath=-.63, collapse=.43, fan=-.86, lift=-.86, slant=-.87, aim=-.17),
        'Gasp': pose(breath=.26, collapse=.56, fan=.11, slant=.52, lift=.44, push=.52),
        'Husk': pose(collapse=1., lift=-.58, fan=-.77, open_vent=-.77, intake=-.61),
    })
    clips = {
        'idle': [(0.,'Rest'),(.83,'Listen'),(1.23,'Watch'),(2.04,'Relax'),
                 (2.71,'Glance'),(3.2,'Rest')],
        'move': move,
        'convert': [(0.,'Rest'),(.47,'Open'),(.96,'Pull'),(1.14,'Gulp'),(1.57,'Fill'),
                    (1.81,'Gulp'),(2.03,'Deliver'),(2.26,'Spit'),(2.56,'Gulp'),(3.4,'Rest')],
        'hatch': [(0.,'Rest'),(.47,'Draw'),(.92,'Brace'),(1.10,'Load'),(1.2,'Fire','linear'),
                  (1.32,'Kick'),(1.58,'Rebound'),(2.15,'Relax'),(3.,'Rest')],
        'hit': [(0.,'Rest'),(.108,'Flinch'),(.33,'Counter'),(.59,'Relax'),(.8,'Rest')],
        'death': [(0.,'Rest'),(.17,'Flinch'),(.45,'Rupture'),(.89,'Fold'),(1.14,'Gasp'),
                  (1.72,'Husk'),(2.6,'Husk')]
    }
    count = len(source.points)
    markers = {name: np.array([v[count+i] for v in shapes.values()])
               for i, name in enumerate(ANCHORS)}
    source.write('mother', {key: v[:count] for key, v in shapes.items()}, clips,
                 markers=markers, uv2=masks, name='Mother')


if __name__ == '__main__':
    build()
