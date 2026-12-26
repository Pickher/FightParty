"""Three one-shot reactions for the Dot suit, in metres with +X forward."""
from functools import lru_cache
from math import sin, cos, pi, tau
import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation


def _mix(a, b, t):
    if t <= 0.:
        return a
    if t >= 1.:
        return b
    delta = Rotation.from_matrix(a.T @ b).as_rotvec()
    return a @ Rotation.from_rotvec(delta*t).as_matrix()


def _child(r, pose, bone, rotation):
    parent = r.PARENT[bone]
    p, axes = pose[parent]
    pose[bone] = (p + axes @ (r.S[bone]-r.S[parent]), rotation)


def _torso(r, pelvis, hip, chest, head):
    pose = {'Root': (np.zeros(3),r.I), 'Hips': (pelvis,hip)}
    _child(r,pose,'Chest',chest)
    _child(r,pose,'Head',head)
    return pose


@lru_cache(maxsize=1)
def _contact_data(r):
    """Skin the contact samples using the very same seam weights as the export."""
    def read(path):
        doc, blob = r.load(path)
        attrs = doc['meshes'][0]['primitives'][0]['attributes']
        def vec3(key):
            acc = doc['accessors'][attrs[key]]
            view = doc['bufferViews'][acc['bufferView']]
            offset = view.get('byteOffset',0) + acc.get('byteOffset',0)
            return np.frombuffer(blob,'<f4',3*acc['count'],offset).reshape(-1,3)
        return vec3('POSITION'), vec3('NORMAL')
    p,n = read(r.SOURCE)
    matrix = r.rot(y=pi/2)
    p[:] = p @ matrix.T
    n[:] = n @ matrix.T
    joints,weights = r.skin(p,n)
    rest = np.array(list(r.S.values()))
    points = (p[:,None,:]-rest[joints])*weights[:,:,None]
    gun, _ = read(r.DIR/'carbine.glb')
    return joints, weights, points, gun


def _land(r, pose, airborne=0.):
    # Use the lowest *skinned* vertex. The contact switches between boots, knees,
    # elbows and shoulder plates and cannot be estimated from the pelvis alone.
    joints, weights, points, _ = _contact_data(r)
    origins = np.array([pose[k][0][1] if k in pose else 0. for k in r.S])
    vertical = np.array([pose[k][1][1] if k in pose else r.Y for k in r.S])
    y = (np.einsum('ijk,ijk->i',vertical[joints],points)
         + np.einsum('ij,ij->i',origins[joints],weights))
    offset = (.002 + airborne - y.min())*r.Y
    for k in pose:
        if k != 'Root':
            pose[k] = pose[k][0]+offset, pose[k][1]


def _drop(r, pose, start, clip, t):
    # The rifle leaves the hands, tumbles, skips once and settles on its side.
    delay, floor, end, yaw, height = {
        'death': (.04,.684,(-.13,.0,.856),.25,.136),
        'burn': (.032,.185,(.47,.0,-.917),1.77,.039),
        'corrode': (.107,.294,(.52,.0,-.63),.66,.0),
    }[clip]
    u = np.clip((t-delay)/(floor-delay),0.,1.)
    p0,axes = start['Carbine']
    p = p0*(1.-u)+np.asarray(end)*u
    rot = _mix(axes,r.rot(y=yaw) @ r.rot(x=pi*.5),u) @ r.rot(z=.84*sin(pi*u))
    skip = np.clip((t-floor)/((floor-delay)*.286),0.,1.)
    arc = 4.*skip*(1.-skip)
    p += np.array([.052,0.,.089 if clip=='death' else -.06])*skip
    rot = rot @ r.rot(z=.127*arc,x=-.21*arc)
    _,_,_,gun = _contact_data(r)
    low = .001 - (gun @ rot[1]).min()
    p[1] = max(low, p0[1]*(1.-u*u)+low*u*u + 4.*height*u*(1.-u)) + .05*arc
    pose['Carbine'] = p,rot


def _impact(r, start, t):
    # A short upward impulse to the sternum, with a lagging pelvis and a
    # second, much smaller contact at the back of the helmet.
    rot, ease = r.rot, r.smooth
    flight = min(1.,t/.681)
    wind = ease(.009,.724,t)
    throw = sin(pi*flight)
    bounce = sin(pi*np.clip((t-.681)/.211,0.,1.))
    hip = rot(-.083*wind+.096*throw,.045*wind,1.556*wind-.067*bounce)
    chest = hip @ rot(.129*wind,.152*throw,.533*throw+.071*bounce)
    head = chest @ rot(-.067*wind,.614*wind,-.306*throw+.068*wind-.13*bounce)
    chest = _mix(start['Chest'][1],chest,ease(0.,.09,t))
    head = _mix(start['Head'][1],head,ease(0.,.09,t))
    pose = _torso(r,r.S['Hips'].copy(),hip,chest,head)
    for side,s in (('R',1),('L',-1)):
        leg = [rot(-s*.215*wind,-s*.083*wind,
                   throw*(.843+.354*s)+(.194+.085*s)*wind+.061*bounce*(1.-s)),
               rot(0,0,-.88*throw-(.283+.151*s)*wind-.079*bounce*(1.-s)),
               rot(0.,0.,-.286*throw+.061*wind)]
        arm = [rot(-s*(.415+.14*s)*wind,-.122*s*throw,.82*throw-(.263+.083*s)*wind),
               rot(s*.34*wind,-.17*s*wind,.66*throw-(.086+.064*s)*wind),
               rot(0.,0.,-.41*throw-.126*wind)]
        release = ease(.008,.271+.037*s,t)
        for joint,delta in zip(('Thigh','Shin','Boot','Upper','Fore','Hand'),leg+arm):
            bone = joint+side
            parent = r.PARENT[bone]
            local = start[parent][1].T @ start[bone][1]
            _child(r,pose,bone,pose[parent][1] @ _mix(local,delta,release))
    _land(r,pose,1.024*flight*(1.-flight)+.048*bounce)
    return pose


# Right and left wrist goals in the shoulder frame. Alternate striking the
# burning shoulder, shielding the face and reaching for the floor.
def _keys(rows):
    data = np.array(rows)
    return PchipInterpolator(data[:,0],data[:,1:],axis=0)


_BURN = _keys([
    (0.,   .34,-.24,-.07,   .27,-.42,.11),
    (.11,  .24,.36,.29,     .13,-.24,-.34),
    (.196, .20,.03,-.339,   .31,.21,-.14),
    (.252, .236,-.21,-.246, .193,.402,-.17),
    (.319, .18,-.19,.378,   .244,.018,.376),
    (.368, .21,-.374,.13,   .242,-.242,.206),
    (.45,  .287,.273,-.124, .31,.099,-.373),
    (.522, .19,.338,.304,   .223,.33,.133),
    (.603, .086,.108,.46,   .263,.212,.06),
    (.687, .37,-.203,.15,   .33,-.312,.138),
    (.758, .336,-.255,.148, .386,-.196,-.11),
    (.82,  .369,.211,.078,  .29,.181,-.141),
    (.904, .022,.396,.155,  .04,.285,-.235),
    (.95,  .012,.414,.143,  .028,.281,-.244),
    (1.,   .012,.414,.143,  .028,.281,-.244),
])

_CORRODE = _keys([
    (0.,   .34,-.24,-.07,   .27,-.42,.11),
    (.11,  .298,-.258,-.102,.253,-.418,.094),
    (.211, .223,.139,-.174, .231,-.247,.252),
    (.28,  .205,.105,-.209, .23,-.233,.236),
    (.421, .261,-.092,-.221,.198,-.317,.183),
    (.515, .341,-.211,.124, .177,-.36,.225),
    (.642, .334,-.296,.012, .191,-.271,.201),
    (.775, .448,-.037,-.025,.214,-.238,.147),
    (.857, .32,.186,-.037,  .253,-.313,.108),
    (.908, .317,.177,-.052, .253,-.314,.108),
    (1.,   .317,.177,-.052, .253,-.314,.108),
])


def _arms(r, pose, start, t, burn):
    goals = (_BURN if burn else _CORRODE)(t)
    chest = pose['Chest'][1]
    drop = r.smooth(.027,.123,t) if burn else r.smooth(.095,.215,t)
    for side,s,goal in (('R',1,goals[:3]), ('L',-1,goals[3:])):
        bones = ['Upper'+side,'Fore'+side,'Hand'+side]
        upper, fore, hand = bones
        shoulder = pose['Chest'][0] + chest @ (r.S[upper]-r.S['Chest'])
        target = shoulder + chest @ goal
        # The elbow opens laterally when the arms catch the falling chest.
        fall = r.smooth(.67,.87,t) if burn else r.smooth(.40,.763,t)
        # The clavicle frame aligns +X with the wrist goal. Transport the
        # elbow pole with it, so overhead swings cannot cross an IK singularity.
        aim = chest @ r.align(r.X,goal)
        pole = aim @ np.array([0.,-.65+.62*fall,s*(.81+.48*fall)])
        if not burn and s > 0:
            pole = aim @ np.array([0.,-.76,.55-.65*fall])
        r.reach(pose,bones,target,pole,r.I)
        normal = r.unit(np.cross(pole,aim[:,0]))
        for a,b in ((upper,fore),(fore,hand)):
            axis = pose[b][0]-pose[a][0]
            axes = r.frame(axis,normal) @ r.frame(r.S[b]-r.S[a],r.Z).T
            pose[a] = pose[a][0], axes
        pose[hand] = pose[hand][0], pose[fore][1] @ r.rot(x=.28*s,z=.107)
        if drop < 1.:
            for bone in bones:
                _child(r,pose,bone,_mix(start[bone][1],pose[bone][1],drop))


def _stumble(r, start, t, burn):
    rot, ease = r.rot, r.smooth
    if burn:
        panic = ease(.0,.096,t)*(1.-ease(.543,.708,t))
        sway = sin(3.79*tau*t)*panic
        kneel = ease(.538,.697,t)
        tip = ease(.746,.912,t)
        tilt = -.112*kneel-1.404*tip
        hip = rot(.047*sway,.221*sway+.153*tip,tilt)
        spine = (.245*cos(4.21*tau*t)-.053)*panic-.214*kneel*(1.-tip)
        chest = hip @ rot(.26*sway,.326*sway-.132*tip,spine-.09*tip)
        head = chest @ rot(-.123*sway,.353*sway+.997*tip,.231*panic-.269*kneel+.369*tip)
        shift = np.array([.084*sway-.136*kneel+.352*tip,-.082*panic,.13*sway+.11*tip])
    else:
        recoil = ease(.005,.114,t)*(1.-ease(.115,.247,t))
        clutch = ease(.107,.308,t)*(1.-ease(.69,.856,t))
        twitch = sin(tau*8.33*t)*clutch
        kneel = ease(.336,.555,t)
        tip = ease(.59,.854,t)
        # The lower leg, pelvis and shoulder settle at different bank angles.
        # Keep the outer hip and helmet supported in the held conversion pose.
        roll = rot(x=1.53*tip)
        hip = rot(x=1.13*tip) @ rot(.039*twitch,-.117*clutch,-.155*clutch-.163*tip)
        chest = hip @ rot(.086*twitch+.571*tip,.17*clutch-.055*twitch+.088*tip,
                          .139*recoil-.558*clutch-.316*tip)
        head = chest @ rot(.097*twitch+.738*tip,.183*clutch-.217*tip,-.294*clutch-.194*tip)
        shift = np.array([-.136*clutch-.139*kneel,-.113*clutch,.053*twitch+.434*tip])
    chest = _mix(start['Chest'][1],chest,ease(0.,.105,t))
    head = _mix(start['Head'][1],head,ease(0.,.105,t))
    pose = _torso(r,r.S['Hips']+shift,hip,chest,head)
    _arms(r,pose,start,t,burn)

    for side,s in (('R',1),('L',-1)):
        bones = ['Thigh'+side,'Shin'+side,'Boot'+side]
        boot = r.S[bones[-1]].copy()
        if burn:
            step = ease(.055,.202,t) if s>0 else ease(.206,.352,t)
            recover = ease(.37,.456,t) if s>0 else ease(.463,.594,t)
            boot += np.array([.201*s*(step-recover), .132*sin(pi*step)+.116*sin(pi*recover),
                              .061*s*(step-recover)])
        else:
            recoil_step = ease(.055,.205,t) if s>0 else ease(.186,.32,t)
            boot[0] += s*.109*recoil_step
        r.reach(pose,bones,boot,np.array([1.,0.,s*.104]),r.I)
        if burn:
            upper = rot(-.051*s,.07*s,.074+.072*s-(1.592+.09*s)*tip)
            lower = rot(.087*s,.019*s,-1.393-.115*tip)
            ankle = rot(0.,.11*s,-2.381-.31*tip)
        else:
            upper = roll @ rot((-.16+.173*s)*tip,.08*s,.455+.21*s+(.56+.10*s)*tip)
            lower = roll @ rot((-.111+.224*s)*tip,.094*s,-1.32+.767*tip)
            ankle = roll @ rot((-.111+.224*s)*tip,.05*s,-2.32+1.635*tip)
        for name,rotation in zip(bones,[upper,lower,ankle]):
            _child(r,pose,name,_mix(pose[name][1],rotation,kneel))
    _land(r,pose)
    return pose


def fall(rig, clip, t):
    """Supply absolute frames to the same skin and weapon rig as the live clips."""
    if clip not in ('death','burn','corrode'):
        raise ValueError(clip)
    t = min(max(float(t),0.),1.)
    start = rig.pose('idle',0.)
    pose = (_impact(rig,start,t) if clip=='death'
            else _stumble(rig,start,t,clip=='burn'))
    _drop(rig,pose,start,clip,t)
    return pose
