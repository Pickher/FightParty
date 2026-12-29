"""Flight rigs for the Expedition VTOL and the twin-boom cruiser. Forward is +Z."""
from rig import Rig, rot, smooth, np, pi, tau, sin, cos

SIDES = (('L', 1), ('R', -1))
# Deck pivot (absolute x, y, z), twin-barrel midpoint and parked azimuth, bow to stern.
DECK = (
    ((.295, .354, .391), (.359, .402, .508), .50),
    ((.298, .387, -.014), (.360, .434, .098), .52),
    ((.321, .372, -.396), (.437, .402, -.310), .89),
)


def kick(u, start, rise=.028, recover=.125):
    """Quick recoil followed by a slower hydraulic return."""
    return smooth(start, start+rise, u) * smooth(start+recover, start+rise, u)


def _side(point, sign):
    return (point[0]*sign, *point[1:])


def _fit(r, parts):
    # Each moving assembly gets its own hard edge; UV seams share the same joint.
    labels = np.zeros(len(r.faces), dtype=int)
    for i, (_, mask) in enumerate(parts.items(), 1):
        labels[mask] = i
    labels = r.split(labels)
    keys = ['Hull'] + list(parts)
    if len(np.unique(labels)) != len(keys):
        raise ValueError('The aircraft topology no longer matches its joint map.')
    return {name: (labels == i).astype(float) for i, name in enumerate(keys)}


def _hinge(r, panel, parent, anchor):
    # A static cuff closes the hinge while airborne. Once hit, its parent
    # fracture joint detaches the cuff and the moving panel as a single piece.
    r.bone(panel+'Mount', parent, anchor)
    r.bone(panel, panel+'Mount', anchor)


def _cuff(w, panel, amount):
    w[panel+'Mount'] = w[panel]*(1.-amount)
    w[panel] *= amount


def _transport(r):
    x, y, z = r.v[r.faces].mean(axis=1).T
    parts = {}
    for side, sign in SIDES:
        wing, pod, fin = 'Wing'+side, 'Pod'+side, 'Rudder'+side
        _hinge(r, wing, 'Hull', (.247*sign, .432, -.23))
        _hinge(r, pod, wing, (.634*sign, .404, -.211))
        r.bone(fin, 'Hull', (.179*sign, .484, -.712))
        parts[wing] = (x*sign > .262) & (z < .018) & (z > -.58)
        parts[pod] = (x*sign > .561) | ((x*sign > .539) & (y < .358))
        parts[fin] = (x*sign > .125) & (z < -.581) & (y > .507)
        r.socket('Engine'+side, pod, (.643*sign, .242, -.21))
    r.bone('Gimbal', 'Hull', (0, .123, .504))
    r.bone('Cannon', 'Gimbal', (0, .06, .526))
    parts['Gimbal'] = (y < .121) & (z > .34)
    parts['Cannon'] = (y < .086) & (z > .605)
    r.socket('Muzzle', 'Cannon', (0, .052, .748))
    w = _fit(r, parts)
    x, y, _ = r.v.T
    for side, s in SIDES:
        w['Hull'] += w['Rudder'+side] * smooth(.57, .497, y)
        w['Rudder'+side] *= smooth(.497, .57, y)
        _cuff(w, 'Wing'+side, smooth(.315, .432, x*s))
        _cuff(w, 'Pod'+side, smooth(.586, .617, x*s))
    r.weights(w)


def _transport_pose(action, u):
    t = tau*u
    heave = .45 + .024*sin(t)
    pitch, yaw, bank = .023*sin(t), .024*sin(t), .025*sin(2*t)
    flap = .044*sin(t)
    tilt, differential = .045*sin(t*2), .035*sin(t)
    rudder = .04*sin(t)
    azimuth, elevation = .44*sin(t), .12+.1*sin(2*t)
    setback = recoil = 0.
    if action == 'move':
        # Convert lift to forward thrust; independent servo trims counter body roll.
        tilt = .96 + .10*sin(2*t)
        pitch, bank = .115+.047*sin(t), .115*sin(t)
        yaw, azimuth, elevation = -.026*sin(t), .12*sin(t), .03
        flap, rudder = -.077+.034*cos(2*t), -.14*sin(t)
    elif action == 'turn':
        ease = sin(u*pi)**2
        bank, yaw = .58*ease-.105*sin(2*t), -.46*ease
        tilt, differential = .56*ease, .37*sin(t)
        pitch += .096*sin(t)
        flap -= .12*ease
        azimuth, rudder = .39*ease, -.31*sin(t)
    elif action == 'land':
        squat = smooth(.03, .42, u)*smooth(.97, .61, u)
        # Brake, flare, settle on the downwash, vector out of the hover.
        heave -= .372*squat
        pitch += -.135*sin(t) + .055*kick(u, .40, .06, .14)
        tilt += -.51*sin(t)
        flap += .21*squat
        rudder += .18*sin(t)
        azimuth *= 1.-squat
        elevation *= 1.-squat
    elif action == 'fire':
        track = smooth(.0, .2, u)*smooth(1., .73, u)
        recoil = sum(kick(u, i, .028, .12) for i in (.24, .36, .48, .60))
        setback = .021*track + .015*recoil
        pitch -= .045*track+.026*recoil
        azimuth = .28*sin(t)*(1.-track)
        elevation += track*(.195-elevation) - .069*recoil
        tilt += .30*track
        flap += .08*track
    elif action == 'death':
        fall = smooth(.0, .44, u)
        pitch += .265*fall - .23*smooth(.56, .90, u)
        bank += .54*fall + 1.05*smooth(.36, .82, u)
        yaw -= .36*smooth(.1, .93, u)
        heave -= 1.52*u*u
        tilt += .84*fall
    pose = {
        'Hull': (rot(pitch, yaw, bank), (0, heave, -setback)),
        'Gimbal': rot(elevation, azimuth),
        'Cannon': (rot(), (0, 0, -.052*recoil)),
    }
    for side, s in SIDES:
        pose['Wing'+side] = rot(z=s*flap)
        pose['Pod'+side] = rot(x=tilt + s*differential, z=-s*flap-.55*bank)
        pose['Rudder'+side] = rot(y=rudder, z=.39*rudder)
    return pose


def _star(r):
    x, y, z = r.v[r.faces].mean(axis=1).T
    parts = {}
    for side, s in SIDES:
        a = x*s
        bow, drive = 'Boom'+side, 'Drive'+side
        _hinge(r, bow, 'Hull', (.334*s, .26, -.162))
        _hinge(r, drive, 'Hull', (.339*s, .255, -.739))
        parts[bow] = (a > .121) & (z > -.182)
        parts[drive] = (a > .155) & (z < -.714)
        r.socket('Engine'+side, drive, (.339*s, .254, -.951))
        for i, (base, muzzle, _) in enumerate(DECK):
            name = 'Battery'+str(i)+side
            r.bone(name, bow if i < 2 else 'Hull', _side(base, s))
            r.socket('Muzzle'+str(i)+side, name, _side(muzzle, s))
        for prefix, pivot, parent in [('ForeGuard', .36, bow), ('AftGuard', -.43, 'Hull')]:
            name = prefix + side
            r.bone(name, parent, (.331*s, .101, pivot))
            if prefix == 'ForeGuard':
                parts[name] = (a > .117) & (abs(z-pivot) < .205) & (y < .104)
            else:
                outside = np.abs(r.v[r.faces, 0]).min(axis=1) > .356
                inner = np.abs(r.v[r.faces, 0]).max(axis=1) < .312
                parts[name] = ((a > .117) & (z > -.509) & (z < -.246) & (outside | inner)
                               & (r.v[r.faces, 1].max(axis=1) < .107))
    w = _fit(r, parts)
    x, y, z = r.v.T
    for side, s in SIDES:
        a = s*x
        _cuff(w, 'Boom'+side, smooth(.055, .276, z))
        _cuff(w, 'Drive'+side, smooth(-.831, -.933, z))
        # A local rectangle isolates the barrels from the wedge-shaped deck.
        # Move the head above each turret bearing; the pedestal stays fixed.
        for i, (base, _, angle) in enumerate(DECK):
            dx, dz = a-base[0], z-base[2]
            along = dx*sin(angle)+dz*cos(angle)
            across = dx*cos(angle)-dz*sin(angle)
            hot = (along > -.068) & (along < .168) & (abs(across) < .057)
            hot &= y > (.370, .405, .389)[i]
            name = 'Battery'+str(i)+side
            w[name] = hot.astype(float)
            for layer in ('Hull','Boom'+side,'Boom'+side+'Mount'):
                w[layer][hot] = 0.
    # Stroke the narrow, coaxial section only. The rearmost band stays inside the breech.
    r.bone('Rail', 'Hull', (0, .189, .263))
    w['Rail'] = w['Hull']*smooth(.277, .51, r.v[:, 2])
    w['Hull'] -= w['Rail']
    r.socket('Lance', 'Rail', (0, .188, .598))
    r.weights(w)


def _star_pose(action, u):
    t = tau*u
    heave = .56 + .016*sin(t)
    pitch, yaw, roll = .015*sin(t), .013*sin(t), .018*sin(2*t)
    splay = stroke = track = setback = thrust = 0.
    if action == 'move':
        pitch += .063+.025*sin(2*t)
        roll += .064*sin(t)
        thrust = .085+.030*sin(2*t)
        splay = .029+.016*sin(t)
    elif action == 'turn':
        lean = sin(pi*u)**2
        yaw, roll = .46*lean, -.41*lean+.07*sin(2*t)
        thrust = .16*sin(t)
        pitch += .068*sin(t)
    elif action == 'fire':
        track = smooth(0., .222, u)*smooth(1., .805, u)
        pulse = sum(kick(u, .25+i*.1) for i in range(6))
        pitch -= .018*pulse
        setback = .014*pulse
        thrust = .052*track
    elif action == 'lance':
        # Unlock both bows before running the spinal gun out on its slide.
        opened = smooth(.036, .31, u)*smooth(.99, .745, u)
        run = smooth(.177, .411, u)*smooth(.872, .70, u)
        impulse = kick(u, .52, .045, .187)
        splay = .174*opened + .028*impulse
        stroke = .297*run - .136*impulse
        setback = .186*kick(u, .52, .082, .415) - .018*run
        pitch += .022*run-.105*kick(u, .52, .059, .346)
        thrust = .129*opened
    elif action == 'death':
        heave -= .94*u*u
        pitch += .29*smooth(.15, .65, u)-.26*smooth(.62, .92, u)
        yaw += .31*u
        roll += .26*sin(2*t)*smooth(.86, .16, u) + .23*smooth(0., .67, u)
    pose = {
        'Hull': (rot(pitch, yaw, roll), (0, heave, -setback)),
        'Rail': (rot(), (0, 0, stroke)),
    }
    for side, s in SIDES:
        pose['Boom'+side] = rot(y=s*splay)
        pose['Drive'+side] = rot(x=.018*sin(t)-.3*pitch, y=s*thrust-.52*yaw)
        for i, (_, _, park) in enumerate(DECK):
            fire = .25+i*.1
            recoil = kick(u, fire)+kick(u, fire+.3) if action == 'fire' else 0.
            angle = .20*sin(t+i*2)*(1.-track) - (park+.073)*track
            pose['Battery'+str(i)+side] = (rot(-.070*recoil-.058*track, s*angle), (0, .003*recoil, -.021*recoil))
        pose['ForeGuard'+side] = rot(y=s*(.183*sin(t)+.25*track))
        pose['AftGuard'+side] = rot(y=s*(-.16*sin(t)-.24*track))
    return pose


# (port release, starboard release), impulse and angular travel in world axes.
BREAKS = {
    'Pod': ((.20, .35), (.91, .51, -.59), (5.2, -2.4, 4.7)),
    'Wing': ((.34, .42), (1.17, .17, .55), (-2.2, 1.4, 3.4)),
    'Drive': ((.33, .19), (.90, .34, -.59), (-2.1, 1.6, 3.3)),
    'Boom': ((.21, .29), (.94, .22, .38), (.52, .67, -2.8)),
}


def _world(r, pose):
    chain = {}
    for bone, (R, t) in r.transforms(pose).items():
        A, b = chain.get(r.parent[bone], (np.eye(3), 0.))
        chain[bone] = A@R, A@t+b
    return chain


def _crash(r, sampler):
    # Record the inertial frame at each hardpoint at the moment it tears off.
    pieces = {}
    group = {}
    for name in r.bones:
        if name.endswith('Mount'):
            times, speed, spin = BREAKS[name[:-6]]
            left = name[-6] == 'L'
            when = times[0 if left else 1]
            a, x = _world(r, sampler('death', when))[name]
            sign = 1. if left else -1.
            pieces[name] = when, a, x, speed*np.array([sign, 1., 1.]), spin*np.array([1., sign, sign])
            group[name] = name
        else:
            group[name] = group.get(r.parent[name], 'Hull')
    owners = np.array(list(group.values()))[r.joints[:, 0]]
    sections = {owner: np.where(owners == owner)[0] for owner in np.unique(owners)}

    def crash(u):
        # Slow the last part of the roll as the airframe comes to rest.
        t = u - 2.5*max(u-.8, 0.)**2
        pose = sampler('death', t)
        chain = _world(r, pose)
        for name, (start, R, x, speed, spin) in pieces.items():
            q = t-start
            if q <= 0.:
                continue
            A, b = chain[r.parent[name]]
            target = x+q*speed - (0, 4.9*q*q, 0)
            rest = r.bones[name] - r.bones[r.parent[name]]
            pose[name] = A.T@rot(*(q*spin))@R, A.T@(target-b)-rest
            chain = _world(r, pose)
        # Fit the whole underside of each rigid wreck to the ground. Counter
        # the parent's displacement for fragments already free of it.
        row = np.array([np.r_[A[1], x[1]-A[1]@r.bones[k]] for k, (A,x) in chain.items()])
        planes = (r.blend[:, :, None]*row[r.joints]).sum(1)
        heights = np.sum(planes[:, :3]*r.v, axis=1)+planes[:, 3]
        lift = {k:max(0., .002-heights[indices].min()) for k,indices in sections.items()}
        for k in ('Hull', *pieces):
            if k not in pose:
                continue
            parent = r.parent[k]
            inherited = 0. if k == 'Hull' else lift[group[parent]]
            R, offset = pose[k]
            pose[k] = R, np.asarray(offset)+chain[parent][0][1]*(lift[k]-inherited)
        return pose
    return crash


def build(key):
    r = Rig(key)
    r.bone('Root', None, (0., 0., 0.))
    r.bone('Hull', 'Root', (0., .32 if key == 'transport' else .25, -.085))
    r.socket('Core', 'Hull', r.bones['Hull'])
    if key == 'transport':
        _transport(r)
        pose = _transport_pose
        durations = dict(idle=2.4, move=1.6, turn=1.6, fire=1.2, land=2.4, death=1.8)
    elif key == 'star':
        _star(r)
        pose = _star_pose
        durations = dict(idle=3.2, move=2., turn=2.4, fire=1.6, lance=2., death=2.2)
    else:
        raise ValueError(key)
    for name, duration in durations.items():
        sample = _crash(r, pose) if name == 'death' else lambda u, state=name: pose(state, u)
        r.clip(name, duration, sample)
    return r.save()
