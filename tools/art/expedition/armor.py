"""Rig the Expedition rocket carrier and sidecar flamethrower. +Z is forward."""
from rig import Rig, rot, smooth, np, pi, tau, sin, cos


# Diffuse samples inside the original atlas' rubber and unpainted metal islands.
# These are used only for new tread cleats and the previously hidden axle backs.
RUBBER = {'tank': (.33267, .19744), 'pyro': (.56133, .31109)}
STEEL = (.46191, .76435)
SIDE = ((-1, 'L'), (1, 'R'))
BANK = ((-.54, 'Back'), (.46, 'Fore'))
LINKS = 18


def envelope(t, start, up, down, end):
    return smooth(start, up, t) * smooth(end, down, t)


def ring(t):
    """Damped response to an impact with an initially stationary spring."""
    x = max(0., t)
    return sin(29.*x) * np.exp(-10.*x)


class Detail:
    """Append low-poly inserts without changing normals or UVs on the source."""
    def __init__(self, r, bind):
        self.r, self.bind = r, bind
        self.vertices = []
        self.faces = []
        self.labels = []
        self.normals = []
        self.uv = []

    def plate(self, pts, joint, steel=False):
        index = len(self.r.v) + len(self.vertices)
        normal = np.cross(pts[1]-pts[0], pts[2]-pts[0])
        normal /= np.linalg.norm(normal)
        self.vertices.extend(pts)
        self.labels.extend([joint] * len(pts))
        self.normals.extend([normal] * len(pts))
        uv = STEEL if steel else RUBBER[self.r.key]
        for n in range(len(pts)):
            theta = tau*n / len(pts)
            self.uv.append(uv + .00036*np.array([cos(theta), sin(theta)]))
        for n in range(2, len(pts)):
            self.faces.append([index, index+n-1, index+n])

    def crown(self, name):
        # A fused GLB has no rubber behind the mudguard. Extend the opposite
        # contact patch around the axle with its original tread UVs and rim.
        r = self.r
        base = r.bones[name]
        island = self.bind[name][r.faces].all(1)
        _,y,z = (r.v[r.faces].mean(1)-base).T
        visible = y < -.045*np.abs(z)
        faces = r.faces[island & visible]
        if not len(faces):
            return
        verts, inv = np.unique(faces,return_inverse=True)
        self.faces.extend(len(r.v)+len(self.vertices)+inv.reshape(-1,3))
        self.vertices.extend(base+(r.v[verts]-base)*[.961,-.989,-.989])
        self.normals.extend(r.n[verts]*[1,-1,-1])
        self.uv.extend(r.uv[verts])
        self.labels.extend([name]*len(verts))

    def drum(self, name, width, radius, sides=14):
        # The source is a closed surface fused to its fenders. Seal the
        # missing part of each tyre behind the fork when separating it.
        theta = np.arange(sides) * (tau / sides)
        outline = np.column_stack((np.zeros(sides), radius*np.cos(theta), radius*np.sin(theta)))
        center = self.r.bones[name]
        a, b = [center + outline + [s * width/2., 0, 0] for s in (-1, 1)]
        self.plate(a[::-1], name)
        self.plate(b, name)
        for j in range(sides):
            self.plate(np.array([a[j-1], a[j], b[j], b[j-1]]), name)

    def ram(self, s):
        # Telescoping steel piston between the hull socket and raised rack.
        theta = np.arange(10)*tau/10.
        shape = np.column_stack((np.sin(theta),np.zeros(10),np.cos(theta)))
        for joint,radius,y0,y1 in (('Hull',.112,.674,.86),('Rack'+('R' if s>0 else 'L'),.072,.702,.986)):
            a = shape*radius + [.503*s,y0,-.419]
            b = shape*radius + [.503*s,y1,-.419]
            self.plate(a[::-1],joint)
            self.plate(b,joint)
            for j in range(10):
                self.plate(np.array([a[j-1],a[j],b[j],b[j-1]]),joint,steel=joint!='Hull')

    def tooth(self, name, angle):
        size = np.array([.106,.012,.035])
        p = self.r.bones[name] + (np.array([
            [-1,-1,-1],[1,-1,-1],[1,1,-1],[-1,1,-1],
            [-1,-1, 1],[1,-1, 1],[1,1, 1],[-1,1, 1]
        ]) * size) @ rot(x=angle).T
        for j,face in enumerate(([4,5,6,7],[0,3,2,1],[0,4,7,3],[1,2,6,5],
                                 [0,1,5,4],[2,3,7,6])):
            self.plate(p[face],name,steel=(j==5))

    def finish(self):
        r = self.r
        r.v = np.vstack((r.v, self.vertices))
        r.n = np.vstack((r.n, self.normals))
        r.uv = np.vstack((r.uv, self.uv))
        r.faces = np.vstack((r.faces, self.faces))
        extra = np.array(self.labels)
        r.weights({k:np.r_[self.bind.get(k, np.zeros(len(r.v)-len(extra))), extra==k] for k in r.bones})


def belt(phase):
    """Arc-length parameterisation of a closed track around two road wheels."""
    rad, run = .19, .285
    half = pi * rad + run
    t = ((phase % 1.) % 1.) * 2. * half  # a tiny negative phase can round up to 1
    sign = 1 if t < half else -1
    t %= half
    if t < run:
        return sign * np.array([0.,rad,t-run*.5]), (0. if sign == 1 else pi)
    a = (t-run)/rad
    return sign * np.array([0., rad*cos(a), run*.5+rad*sin(a)]), a+(0 if sign == 1 else pi)


def tank(r):
    r.bone('Root',None,(0,0,0))
    r.bone('Hull','Root',(0,.49,0))
    r.socket('Blast','Hull',(0,.76,-.33))
    x,y,z = r.v[r.faces].mean(1).T
    groups = np.zeros(len(x), dtype=int)
    names = ['Hull']
    for s,suffix in SIDE:
        pod = 'Rack'+suffix
        r.bone(pod,'Hull',(.503*s,.923,-.419))
        r.socket('Exhaust'+suffix,'Hull',(.36*s,.62,-.91))
        for row in range(2):
            for col in range(2):
                idx = row*4 + col*2 + int(s>0)
                r.socket('Muzzle'+str(idx),pod,((.455+.099*col)*s,1.029-.094*row,.003))
        # The front edge of each octagonal rack almost touches the windshield.
        launcher = (s*x>.309) & (y>.825) & (z<.016) & ((z>-.674)|(y>.89))
        groups[launcher] = len(names)
        names.append(pod)
        for zz,bank in BANK:
            truck = bank+suffix
            r.bone(truck,'Root',(.55*s,.201,zz))
            base = (s*x>.321)&(y<.478)&(np.abs(z-zz)<.389)
            groups[base] = len(names)
            names.append(truck)
            for j,off in enumerate((-.1425,.1425)):
                name = truck+'Hub'+str(j)
                r.bone(name,truck,(s*.68,.193,zz+off))
                hub = ((y-.193)**2 + (z-zz-off)**2 < .122**2) & (s*x>.638)
                groups[hub] = len(names)
                names.append(name)

    seg = r.split(groups)
    detail = Detail(r,{k:seg==i for i,k in enumerate(names)})
    links = []
    for s,suffix in SIDE:
        detail.ram(s)
        for zz,bank in BANK:
            truck = bank+suffix
            for j in range(LINKS):
                phase = j/LINKS
                point, a = belt(phase)
                name = truck+'Tread'+str(j)
                r.bone(name,truck,r.bones[truck]+point)
                detail.tooth(name,a)
                links.append((s,name,phase,point,a))
    detail.finish()

    def pose(action,u):
        t = tau*u
        drive = action=='move'
        steer = action=='turn'
        idle = action=='idle'
        fire = action=='fire'
        down = action=='death'
        swivel = .86*sin(pi*u)**2 if steer else 0.
        brace = envelope(u,0,.17,.75,.995) if fire else 0.
        # All eight ignitions drive the same spring-loaded suspension. The
        # recoil on the launch rails is much faster than the hull's reaction.
        pulse = [0.,0.]
        heave = 0.
        if fire:
            for j in range(8):
                delay = u - (.20+.07*j)
                pulse[j%2] += envelope(delay,-.006,.026,.03,.105)
                heave += ring(delay*1.8)
        heave *= smooth(1.,.92,u)
        travel = u if drive else 0.
        pitch = .046*sin(2*t) if drive else 0.
        roll = .027*sin(t) if drive else .024*sin(t)*steer
        bob = .017*sin(2*t+.9) if drive else .005*sin(t)*idle
        blast = smooth(.175,.25,u) if down else 0.
        settle = smooth(.255,.56,u) if down else 0.
        shock = blast - settle
        pose = {'Root':rot(y=swivel),
                'Hull':(rot(x=pitch-.042*heave+.026*brace-.18*shock+.054*settle,
                            z=roll+.023*(pulse[0]-pulse[1])-.078*settle),
                        (0,bob-.036*brace-.012*heave+.124*shock-.050*settle,-.03*heave))}
        for s,suffix in SIDE:
            left = s<0
            kick = pulse[int(s>0)]
            if down:
                h = np.clip((u-(.173 if left else .22))/.55,0.,1.)
                lift = 4*h*(1-h)*(.46 if left else .33)
                bounce = .053*abs(sin(23*(u-.72))) * envelope(u,.72,.79,.81,.99)
                rail = (rot(-2.99*h,s*.79*h,s*3.19*h),
                        (s*.74*h, lift-(.791 if left else .53)*h+bounce, s*.59*h))
            else:
                scan = (.095+.024*s)*sin(t) if idle else .026*sin(t)*drive
                rail = (rot(x=-.24*brace-.055*kick+scan-.54*pitch,
                            y=-.19*swivel-s*.067*brace, z=-roll*.48),
                        (s*.053*brace, .106*brace+.007*kick, -.095*kick))
            pose['Rack'+suffix] = rail
            advance = travel - swivel*s*.55/(2*(.285+pi*.19))
            for zz,bank in BANK:
                truck = bank+suffix
                bounce = .013*(1.-cos(2*t+zz*2+s)) if drive else 0.
                pose[truck] = (rot(x=.043*sin(t*2+zz*2+s)*drive,
                                  y=s*blast*zz*.64,z=.18*s*blast),
                               (s*(.036*brace+.303*blast),bounce+.094*shock+.024*blast,zz*.42*blast))
                for j in range(2):
                    pose[truck+'Hub'+str(j)] = rot(x=tau*2*advance)
        if drive or steer:
            for s,name,phase,rest,angle in links:
                advance = travel - swivel*s*.55/(2*(.285+pi*.19))
                point,a = belt(phase+advance)
                pose[name] = rot(x=a-angle), point-rest
        return pose
    return pose


def pyro(r):
    # Sidecar and motorcycle can separate, but both are children of the same
    # inertial frame so the driver's steering also carries his passenger.
    r.bone('Root',None,(0.,0.,0.))
    r.bone('Bike','Root',(.37,.3,-.08))
    r.bone('Fork','Bike',(.375,.746,.437))
    r.bone('FrontWheel','Fork',(.375,.299,.649))
    r.bone('RearWheel','Bike',(.375,.296,-.545))
    r.bone('Sidecar','Root',(-.283,.3,-.211))
    r.bone('SideWheel','Sidecar',(-.68,.261,-.258))
    r.bone('Rider','Bike',(.372,.78,-.171))
    r.bone('RiderHead','Rider',(.375,1.117,.013))
    r.bone('Gunner','Sidecar',(-.293,.648,-.429))
    r.bone('GunnerHead','Gunner',(-.286,.929,-.424))
    r.bone('Burner','Gunner',(-.24,.707,-.205))
    r.socket('Muzzle0','Burner',(-.143,.707,.161))
    r.socket('Blast','Sidecar',(-.264,.743,-.705))
    r.socket('ExhaustR','Bike',(.586,.512,-.93))
    r.socket('ExhaustL','Sidecar',(-.442,.463,-.83))

    # Rolling tyres use their own seam vertices; armour, mudguards and brakes
    # belong to the frame. The rider's hands share the fork transform.
    x,y,z = r.v[r.faces].mean(1).T
    labels = np.zeros(len(x),dtype=int)
    labels[x<.055] = 1
    def round_part(name, halfwidth, radius):
        dx,dy,dz = (r.v-r.bones[name]).T
        # Reject any triangle running into a frame brace or the mudguard.
        return ((np.abs(dx)<halfwidth) & (dy**2+dz**2<radius**2))[r.faces].all(1)
    front = round_part('FrontWheel',.126,.305)
    fork = (np.abs(x-.375)>.079) & (np.abs(z-.641+.41*(y-.29))<.067) & (y>.244)
    labels[(np.hypot(z-.649,y-.299)>.202) & front & ~fork & ((y<.465)|(z>.72)) & ((z>.437)|(y<.277))] = 2
    back = round_part('RearWheel',.133,.305)
    labels[(np.hypot(z+.545,y-.296)>.21) & back & (y<.48)] = 3
    side = round_part('SideWheel',.119,.269)
    labels[side & (y<.464)] = 4
    part = r.split(labels)
    # The outer contact surface must be concentric once the wheels roll.
    # Retain the sculpted sidewalls and the fixed blue brake rotor.
    for id_,wheel,radius in ((2,'FrontWheel',.297),(3,'RearWheel',.294),(4,'SideWheel',.259)):
        center = r.bones[wheel][1:]
        yz = r.v[part==id_,1:] - center
        length = np.linalg.norm(yz,axis=1,keepdims=True)
        scale = 1. + smooth(.91*radius,.99*radius,length)*(radius/np.maximum(length,.001)-1.)
        r.v[part==id_,1:] = center + yz*scale
    x,y,z = r.v.T
    bike,car = (part==0).astype(float),(part==1).astype(float)
    handle = smooth(.238,.311,z) * smooth(.801,.89,y)
    fork = smooth(.35,.47,z) * smooth(.30,.22,np.abs(x-.376))
    fork = bike*np.maximum(handle, fork)
    torso = (bike-fork)*smooth(.787,.951,y)
    neck = torso*smooth(1.055,1.178,y)*smooth(.207,.153,np.abs(x-.369))
    passenger = car*smooth(.617,.793,y)*smooth(-.72,-.573,z)
    aim = car*smooth(.536,.643,y)*smooth(-.33,-.136,z)*smooth(.916,.798,y)
    passenger *= 1.-aim
    jaw = passenger*smooth(.875,.988,y)*smooth(.231,.157,np.abs(x+.296))
    bind = {
        'Bike':bike-torso-fork, 'Fork':fork, 'Rider':torso-neck, 'RiderHead':neck,
        'Sidecar':car-passenger-aim,'Gunner':passenger-jaw,'GunnerHead':jaw,
        'Burner':aim,'FrontWheel':part==2,'RearWheel':part==3,'SideWheel':part==4,
    }
    detail = Detail(r,bind)
    detail.crown('FrontWheel')
    detail.crown('RearWheel')
    detail.drum('FrontWheel',.074,.277,18)
    detail.drum('RearWheel',.078,.279,18)
    detail.drum('SideWheel',.11,.243,18)
    detail.finish()

    def pose(action,u):
        t = tau*u
        drive, turn, fire, idle = (action==n for n in ('move','turn','fire','idle'))
        swing = sin(t)*turn
        travel = t*drive + .46*(1-cos(t))*turn
        # Fork leads the frame, the two riders lean into the bend with
        # different inertia. Keep handlebars attached to the front assembly.
        steer = .184*swing + .021*sin(t)*drive
        yaw = .73*sin(pi*u)**2*turn
        lean = -.062*swing + .019*sin(2*t)*drive
        rough = sin(2*t)*drive
        bounce = drive*(.016*(1-cos(2*t))+.008*sin(4*t))
        engine = .012*sin(4*t)*idle
        brace = envelope(u,.006,.164,.799,.98)*fire
        jet = envelope(u,.155,.195,.769,.826)*fire
        aim = brace * (.222*sin((u-.204)*tau*1.17)-.092)
        kick = jet*(.5+.32*sin(t*6)+.18*sin(t*10))
        glance = .28*sin(t)*idle
        # The gunner sweeps the torch independently while the driver ducks.
        pose = {
            'Root':rot(y=yaw),
            'Bike':(rot(.035*rough-.028*jet,0.,lean),(0.,bounce+.007*jet,0)),
            'Fork':(rot(-.019*rough,steer,0.),(0,-.009*rough,0)),
            'Rider':(rot(.079*drive+.05*rough+.152*brace+engine,.094*swing,-.076*swing),
                     (0.,-.022*drive-.015*rough,.023*drive)),
            'RiderHead':rot(-.039*drive-.055*rough-.084*brace,.238*swing-.43*glance-.115*brace,
                             .078*swing+.038*sin(t)*idle),
            'Sidecar':(rot(.026*rough-.027*kick,0.,lean*.51-.025*kick),
                       (0.,.75*bounce+.009*kick,-.026*kick)),
            'Gunner':rot(.03*rough+.023*sin(2*t)*idle-.037*brace-.056*kick,
                         -.225*swing+.235*glance+.33*aim,-.08*swing-.05*aim),
            'GunnerHead':rot(-.037*rough+.19*brace-.021*sin(2*t)*idle,
                             .032*drive+.365*swing+.74*glance+.57*aim,.08*swing),
            'Burner':(rot(-.022*brace-.027*kick-.016*rough,
                          .67*aim-.093*swing,0.),(0,.043*brace,-.019*kick)),
            'FrontWheel':rot(x=travel), 'RearWheel':rot(x=travel),
            'SideWheel':rot(x=travel+.29*sin(t)*turn),
        }
        if action=='death':
            # The fuel rack erupts first. The sidecar kicks out, then the
            # unsupported bike tips over and skids while the wheel coasts.
            a = smooth(.142,.262,u)
            b = smooth(.285,.559,u)
            c = smooth(.235,.71,u)
            skid = smooth(.169,.806,u)
            recoil = ring(1.6*(u-.551))
            lift = .296*(a-b)
            pose.update({
                'Bike':(rot(-.21*lift,-.417*skid,-1.292*c+.104*recoil),
                        (.33*skid,.45*lift+.228*c+.025*recoil,.255*skid)),
                'Rider':rot(.52*c-.29*lift,.143*a,-.216*skid),
                'RiderHead':rot(.311*c,-.35*c,.195*c),
                'Fork':rot(.103*b,-.406*a),
                'Sidecar':(rot(.424*(a-b),.636*skid,.419*skid),
                           (-.457*skid,lift+.048*recoil+.134*b,-.241*skid)),
                'Gunner':rot(.702*b-.206*lift,-.203*skid,.17*c),
                'GunnerHead':rot(.197*b,-.287*a,-.264*skid),
                'Burner':rot(-.459*b,.21*b,-.21*skid),
                'FrontWheel':rot(x=tau*skid),'RearWheel':rot(x=2*tau*skid),
                'SideWheel':rot(x=-.833*tau*skid),
            })
        return pose
    return pose


def build(key):
    r = Rig(key)
    pose = {'tank':tank,'pyro':pyro}[key](r)
    for name,seconds in (('idle',2.4),('move',.8),('turn',1.6),('fire',1.8),('death',1.6)):
        r.clip(name,seconds,lambda u,action=name:pose(action,u))
    return r.save()
