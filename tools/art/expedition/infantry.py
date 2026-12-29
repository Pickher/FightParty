"""Expedition infantry. Source frame is +Z forward and +Y up, distances in metres."""
from scipy.spatial.transform import Rotation
from rig import Rig, rot, smooth, np, pi, tau, sin, cos

SIDES = (('R', -1), ('L', 1))
I = np.eye(3)


def align(a, b):
    """Shortest rotation from one limb direction to another, preserving twist."""
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    x, y, z = np.cross(a, b)
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return I + k + k @ k / (1. + a @ b)


def mix(a, b, amount):
    return a @ Rotation.from_rotvec(Rotation.from_matrix(a.T @ b).as_rotvec()*amount).as_matrix()


def pulse(x, a, b, c, d):
    return smooth(a, b, x) * smooth(d, c, x)


def sleeves(r, heavy):
    """Trace the forearm islands before weighting. Preserve the source UV seams."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    p, inverse = np.unique(r.v.round(5), axis=0, return_inverse=True)
    faces = inverse[r.faces].reshape(-1,3)
    edges = np.sort(np.column_stack((faces.ravel(),np.roll(faces,1,axis=1).ravel())),axis=1)
    pairs = np.lexsort(edges.T).reshape(-1,2)
    if not np.all(edges[pairs[:,0]] == edges[pairs[:,1]]):
        raise ValueError('Expected the original closed armour mesh')
    first, second = pairs.T//3
    center = p[faces].mean(axis=1)
    low = center[:,1] < (1.151 if heavy else 1.287)
    link = low[first] & low[second]
    if not heavy:
        # The left cuff and the rear belt pouch share this 8-edge bridge.
        # Trace its two sides independently, then cap each newly exposed surface.
        if len(p)!=4226:
            raise ValueError('The cuff seam is specific to the Expedition medic source')
        rim = [3574,3598,3697,3824,3842,3788,3825,3658]
        seam = {tuple(sorted((a,b))) for a,b in zip(rim,rim[1:]+rim[:1])}
        link &= [tuple(e) not in seam for e in edges[pairs[:,0]]]
    graph = coo_matrix((np.ones(link.sum()),(first[link],second[link])),shape=(len(faces),)*2)
    _, groups = connected_components(graph)
    # The two arms and (for the medic) the separate emitter.
    seeds = low & (abs(center[:,0]-(0. if heavy else .047))>(.67 if heavy else .332)) & (center[:,1]>.626)
    sleeve = np.isin(groups,groups[seeds])
    if not heavy:
        tag = r.split(sleeve.astype(int))
        caps = []
        coordinates = r.v.round(5)
        for side in (0,1):
            boundary = [np.where((p[i]==coordinates).all(1)&(tag==side))[0][0] for i in rim]
            if not side:
                boundary.reverse()
            # Give the caps their own ivory texture patch, since the contact
            # contour crosses several unrelated UV islands in the source.
            center_index = len(r.v)
            panel = [center_index+j+1 for j in range(len(boundary))]
            caps.extend([center_index,a,b] for a,b in zip(panel,panel[1:]+panel[:1]))
            ring = r.v[boundary]
            patch = np.vstack((ring.mean(0),ring))
            r.v = np.vstack((r.v, patch))
            r.uv = np.vstack((r.uv, r.uv[boundary[0]]+(patch[:,1:]-patch[0,1:])*.022))
            normal = np.array([.8,.6,0.],dtype=r.n.dtype)
            r.n = np.vstack((r.n, np.tile(-normal if side else normal,(len(patch),1))))
        r.faces = np.vstack((r.faces,caps))
        return np.append(tag,np.repeat([0,1],len(rim)+1))
    return np.isin(inverse.ravel(),faces[sleeve])


def bind(r, heavy):
    """Separate the armour shells along the actual creases, not material islands."""
    mid = 0. if heavy else .047
    r.bone('Root', None, (0, 0, 0))
    r.bone('Hips', 'Root', (mid, .924, -.018) if heavy else (mid, 1.015, -.009))
    r.bone('Chest', 'Hips', (mid, 1.088, -.012) if heavy else (mid, 1.19, 0))
    r.bone('Head', 'Chest', (mid, 1.452, .175) if heavy else (mid, 1.61, .01))
    r.socket('Reactor', 'Chest', (mid, 1.31, -.494) if heavy else (mid, 1.39, -.281))
    for tag, s in SIDES:
        r.bone('Thigh'+tag, 'Hips', (.207*s, .914, -.012) if heavy else (mid+.116*s, 1.009, -.008))
        r.bone('Shin'+tag, 'Thigh'+tag, (.307*s, .608, .097) if heavy else (mid+.151*s, .622, .033))
        r.bone('Boot'+tag, 'Shin'+tag, (.369*s, .243, .006) if heavy else (mid+.2*s, .199, -.035))
        if heavy:
            r.bone('Upper'+tag, 'Chest', (.464*s, 1.438, -.007))
            r.bone('Fore'+tag, 'Upper'+tag, (.573*s, 1.16, .014))
            r.socket('Muzzle'+tag, 'Fore'+tag, (.741*s, .634, .199))
        else:
            r.bone('Upper'+tag, 'Chest', (mid+.186*s, 1.46, -.004))
            r.bone('Fore'+tag, 'Upper'+tag, (mid+.257*s, 1.25, -.006))
            r.bone('Hand'+tag, 'Fore'+tag, (mid+.365*s, 1.013, .033))
    if not heavy:
        r.socket('Muzzle', 'HandR', (-.421, .729, .255))
    sleeve = sleeves(r,heavy)
    x, y, z = r.v.T
    a = abs(x - mid)
    if heavy:
        outline = np.interp(y, [.575,.74,.91,1.,1.123,1.22,1.37,1.50,1.62],
                            [.546,.490,.454,.401,.389,.403,.384,.349,.356])
        arm = smooth(outline-.083,outline+.092,a)*smooth(.564,.607,y)
        arm *= (1.-smooth(.216,.337,-z-.75*(a-.39))) * smooth(1.67,1.584,y-.29*(a-.359))
        arm = np.where(y<1.104,sleeve,arm)
        elbow = smooth(1.247,1.087,y-.47*(a-.573)+.24*(z-.014))
        # Helmet is inset in a fixed raised collar.
        head = smooth(1.425,1.478,y)*smooth(.158,.093,a)*smooth(.072,.157,z)*smooth(1.70,1.627,y)
        chest = smooth(.991,1.127,y-.15*z)
        leg = smooth(1.032,.824,y-.23*a)*smooth(.067,.204,a)
        leg = np.maximum(leg, smooth(.649,.579,y))
        knee = smooth(.751,.458,y-.098*z) * smooth(.032,.069,a)
        boot = smooth(.333,.198,y+.19*z)
    else:
        outline = np.interp(y,[.776,.977,1.112,1.202,1.324,1.417,1.506,1.588],
                            [.307,.303,.252,.207,.165,.153,.145,.147])
        arm = smooth(outline-.046,outline+.04,a)*smooth(1.599,1.526,y)
        arm *= 1.-smooth(.085,.167,-z)
        arm = np.where(y<1.234,sleeve,arm)
        elbow = smooth(1.30,1.198,y-.335*(a-.257))
        hand = smooth(1.047,.992,y-.2*(a-.365))
        head = smooth(1.568,1.631,y)*smooth(-.143,-.094,z)*smooth(.193,.128,a)
        chest = smooth(1.152,1.288,y+.08*z)
        leg = smooth(1.107,.941,y)*smooth(.026,.100,a)
        leg = np.maximum(leg, smooth(.932,.829,y))
        knee = smooth(.715,.536,y-.12*z)
        boot = smooth(.264,.161,y+.16*z)
    torso = 1.-arm
    weights = {'Head':torso*head, 'Chest':torso*(1.-head)*chest,
               'Hips':torso*(1.-chest)*(1.-leg)}
    for tag, s in SIDES:
        side = (x-mid)*s > 0
        foot = side*torso*leg
        weights['Thigh'+tag] = foot*(1.-knee)
        weights['Shin'+tag] = foot*knee*(1.-boot)
        weights['Boot'+tag] = foot*knee*boot
        weights['Upper'+tag] = side*arm*(1.-elbow)
        weights['Fore'+tag] = side*arm*elbow*(1. if heavy else 1.-hand)
        if not heavy:
            weights['Hand'+tag] = side*arm*elbow*hand
    r.weights(weights)


def two_link(first, second, target, pole):
    """Bend the knee or elbow towards its pole, including the outward rest splay."""
    dist = np.linalg.norm(target)
    axis = target / dist
    d = np.clip(dist, abs(np.linalg.norm(first)-np.linalg.norm(second))+.001,
                np.linalg.norm(first)+np.linalg.norm(second)-.001)
    along = (first@first - second@second + d*d)/(2.*d)
    plane = pole - axis*(pole@axis)
    upper = along*axis + plane*np.sqrt(max(0.,first@first-along**2))/np.linalg.norm(plane)
    return align(first,upper), align(second, d*axis-upper)


class Suit:
    def __init__(self, r):
        self.r = r
        self.heavy = r.key == 'demolisher'
        bind(r, self.heavy)
        self.b = r.bones
        self.soles = {}
        for tag, s in SIDES:
            boot = self.b['Boot'+tag]
            self.soles[tag] = r.v[((r.v[:,0]-self.b['Hips'][0])*s>0)&(r.v[:,1]<.19)]-boot

    def stance(self, q, shift, walk):
        """Contact-constrained gait. The support boot travels linearly past the hips."""
        p = self.b
        heavy = self.heavy
        hip = q['Hips']
        feet = {}
        for tag, s in SIDES:
            thigh, shin, ankle = p['Thigh'+tag], p['Shin'+tag], p['Boot'+tag]
            phase = (walk + (.5 if s>0 else 0.))%1. if walk is not None else 0.
            contact = .55 if heavy else .52
            step = (.302 if heavy else .37) if walk is not None else 0.
            t = max(0.,(phase-contact)/(1.-contact))
            if phase < contact:
                stride = step*(1.-2.*phase/contact)
            else:
                stride = step*(2.*smooth(0.,1.,t)-1.) - .044*sin(tau*t)
            # Push off toe-first, roll onto the heel, then set the sole flat.
            toe = (pulse(phase,.39,.54,.61,.8)*(.21 if heavy else .42)
                   - (smooth(.84,.97,phase) + smooth(.12,0.,phase))*(.08 if heavy else .16))
            boot = rot(x=toe) if walk is not None else I
            lift = (.158 if heavy else .20)*sin(pi*t)**1.5
            goal = ankle + [0, -ankle[1]-np.min(self.soles[tag]@boot[1])+lift, stride]
            delta = goal - (p['Hips']+hip@(thigh-p['Hips'])+shift)
            a, b = shin-thigh, ankle-shin
            reach = np.linalg.norm(a)+np.linalg.norm(b)-.003
            shift[1] += min(0.,delta[1]+np.sqrt(max(.001,reach*reach-delta[0]**2-delta[2]**2)))
            feet[tag] = (a,b,goal,boot,s)
        for tag,(a,b,goal,boot,s) in feet.items():
            target = goal - p['Hips'] - hip@(p['Thigh'+tag]-p['Hips']) - shift
            thigh, shin = two_link(a,b,target,np.array([s*.127,0,1.]))
            q['Thigh'+tag], q['Shin'+tag], q['Boot'+tag] = thigh, shin, boot

    def heavy_arms(self, q, u, state, breath):
        charge = state=='overload'
        vent = pulse(u,.18,.38,.61,.96) if charge else 0.
        brace = pulse(u,.00,.16,.22,.34) if charge else 0.
        for tag, s in SIDES:
            fire = state == 'fire_'+tag.lower()
            lift = pulse(u,.0,.288,.53,.991) if fire else 0.
            recoil = pulse(u,.326,.395,.421,.625) if fire else 0.
            swing = s*cos(tau*u-.22) if state=='move' else 0.
            backswing = pulse(u,.06,.32,.47,.93) if state.startswith('fire') and not fire else 0.
            upper = rot(-.078-.338*swing-.843*lift+.478*recoil+.25*backswing-.36*vent,
                        -.055*s, s*(-.037+.16*vent+.067*brace))
            q['Upper'+tag] = q['Chest']@upper
            fore = rot(-.41+.029*breath-.341*swing-.41*backswing-.61*brace-.84*vent,
                       -s*.295,-s*.558+s*.31*vent)
            axis = self.r.sockets['Muzzle'+tag][1]-self.b['Fore'+tag]
            aim = align(axis, np.array([-.131*s,.062+.33*recoil,1.]))
            q['Fore'+tag] = mix(q['Chest']@fore,aim,lift)

    def medic_arms(self, q, u, state, breath):
        ready = pulse(u,.00,.22,.785,.998) if state=='heal' else 0.
        steady = pulse(u,.08,.278,.782,.958) if state=='heal' else 0.
        arm_swing = (cos(tau*u-.28) if state=='move' else .037*breath)
        chest = q['Chest']
        for tag, s in SIDES:
            upper = chest@rot(-.093-.56*s*arm_swing,0,-s*.18)
            fore = chest@rot(-.345-.405*s*arm_swing,-s*.136,-s*.207)
            palm = fore@rot(.056,-s*.06,s*.04)
            if tag=='R':
                upper = mix(upper, rot(-.727,.059,.543),ready)
                fore = mix(fore, align(self.b['HandR']-self.b['ForeR'],[.127,.168,1.]),ready)
                axis = np.array([-.086,-.168,.099])
                palm = mix(palm, align(axis, [.085,-.142+.025*cos(4*tau*u),1.]),ready)
            else:
                # The support hand moves under the emitter as the beam stabilises.
                p = self.b
                right_wrist = (chest@(p['UpperR']-p['UpperL']) +
                               q['UpperR']@(p['ForeR']-p['UpperR']) +
                               q['ForeR']@(p['HandR']-p['ForeR']))
                target = right_wrist + [.143,-.075,-.074]
                a,b = two_link(p['ForeL']-p['UpperL'],p['HandL']-p['ForeL'],target,
                               np.array([.54,-1.,.28]))
                upper = mix(upper,a,steady)
                fore = mix(fore,b,steady)
                palm = mix(palm,align([0.,-1.,.013],[-.75,.55,.57]),steady)
            q['Upper'+tag], q['Fore'+tag], q['Hand'+tag] = upper, fore, palm

    def live(self, state, u):
        heavy = self.heavy
        breath, step = sin(tau*u), cos(tau*u)
        moving = state=='move'
        q = {'Root': I}
        if moving:
            # Forward leg and opposite arm travel together. Weight shifts over the
            # support foot, with the torso counter-rotating against the pelvis.
            down = .5+.5*cos(tau*2.*u-.49)
            hip = rot(0.,.11*step,.046*breath)
            shift = np.array([-(.072 if heavy else .044)*breath,
                              (-.085-.048*down) if heavy else (-.058-.051*down),-.024])
            chest = rot((.145 if heavy else .113)-.044*down,
                        -(.144 if heavy else .159)*cos(tau*u-.16), .057*breath)
            head = rot(.036-.029*down,-.041*step,.013*breath)
        else:
            hip = I
            shift = np.array([.013*breath,-.018+.007*breath,0.])
            chest = rot(.018*(step-1.), .03*breath, -.017*breath)
            head = rot(-.038*breath,.124*sin(tau*u)*smooth(.52,.12,abs(u-.46)),.017*breath)
            if state.startswith('fire'):
                side = 1. if state=='fire_r' else -1.
                raise_arm = pulse(u,.028,.289,.49,.97)
                kick = pulse(u,.329,.406,.41,.643)
                shift += [-.068*side*raise_arm,-.091*raise_arm-.041*kick,.081*raise_arm-.112*kick]
                chest = rot(.137*raise_arm-.239*kick,side*(.298*raise_arm-.204*kick),
                            -.068*side*raise_arm)
                head = rot(-.086*kick,.032*side*raise_arm,0.)
            elif state=='overload':
                coil = pulse(u,0.,.177,.203,.325)
                vent = pulse(u,.2,.322,.59,.953)
                shift += [0.,-.119*coil-.042*vent,.018*coil]
                chest = rot(.183*coil-.135*vent, .082*vent*sin(3*tau*u),0)
                head = rot(.22*coil-.226*vent,0.,0.)
            elif state=='heal':
                ready = pulse(u,0.,.214,.782,.99)
                shift += [-.044*ready,-.063*ready,.045*ready]
                chest = rot(.131*ready,.20*ready,.026*ready)
                head = rot(.113*ready,.015*ready,-.046*ready)
        q.update(Hips=hip, Chest=chest, Head=head)
        self.stance(q, shift, u if moving else None)
        if heavy:
            self.heavy_arms(q,u,state,breath)
        else:
            self.medic_arms(q,u,state,breath)
        return q,shift

    def fallen(self, u):
        q, shift = self.live('idle',0.)
        def set_angle(bone, angle, a, b):
            q[bone] = mix(q[bone],rot(*angle),smooth(a,b,u))
        if self.heavy:
            kick = pulse(u,.01,.145,.16,.33)
            fall = smooth(.129,.576,u)
            bounce = pulse(u,.57,.627,.637,.76)
            shift[2] -= .092*kick+.428*fall
            shift[0] += .068*fall
            set_angle('Hips',(-1.36,0.,.08),.119,.58)
            set_angle('Chest',(-1.56+.207*bounce,.087,-.082),.093,.57)
            q['Chest'] = rot(-.283*kick)@q['Chest']
            set_angle('Head',(-1.49,.142,-.21),.115,.613)
            for tag,s in SIDES:
                t = u+.026*s
                bend = pulse(t,.066,.23,.34,.534)
                rise = pulse(t,.418,.583,.67,.874)
                set_angle('Thigh'+tag,(-1.35+.075*s,0.,s*.086),.138,.59)
                set_angle('Shin'+tag,(-1.285,0.,s*.038),.16,.64)
                set_angle('Boot'+tag,(-1.305,.02*s,s*.226),.179,.64)
                q['Thigh'+tag] = rot(-.571*bend-.26*rise)@q['Thigh'+tag]
                q['Shin'+tag] = rot(.423*bend-.236*rise)@q['Shin'+tag]
                q['Boot'+tag] = rot(.437*bend-.369*rise)@q['Boot'+tag]
                out = pulse(t,.049,.239,.346,.866)
                set_angle('Upper'+tag,(-.372,s*.33,s*.559),.205,.827)
                set_angle('Fore'+tag,(-.723-.019*s,s*.183,s*.162),.214,.903)
                q['Upper'+tag] = rot(-.91*out,0,s*.45*out)@q['Upper'+tag]
                q['Fore'+tag] = rot(-1.35*out,0,s*.18*out)@q['Fore'+tag]
        else:
            hit = pulse(u,.0,.121,.149,.306)
            kneel = pulse(u,.093,.364,.414,.654)
            drop = smooth(.307,.769,u)
            shift[2] += -.091*hit+.251*kneel+.583*drop
            shift[0] -= .076*drop
            set_angle('Hips',(1.55,0.,-.07),.324,.8)
            set_angle('Chest',(1.606,.118,-.151),.306,.757)
            set_angle('Head',(1.644,.104,-.336),.304,.824)
            q['Chest'] = rot(-.263*hit+.331*kneel)@q['Chest']
            q['Head'] = rot(-.181*hit+.56*kneel)@q['Head']
            for tag,s in SIDES:
                t = u+.055*s
                tuck = pulse(t,.129,.341,.447,.778)
                set_angle('Thigh'+tag,(1.48-.077*s,0.,s*.07),.388,.859)
                q['Thigh'+tag] = rot(-.522*tuck)@q['Thigh'+tag]
                set_angle('Shin'+tag,(1.617,0.,s*.105),.16-.042*s,.42-.042*s)
                set_angle('Boot'+tag,(1.41,-.157*s,.296*s),.13-.037*s,.391-.037*s)
                set_angle('Upper'+tag,(-.902-.221*s,s*.76,.173*s),.32,.774)
                set_angle('Fore'+tag,(-1.304+.068*s,-s*.553,.121*s),.373,.804)
                set_angle('Hand'+tag,(-1.03-.071*s,s*.356,.44*s),.348,.89)
        # Resolve the earliest contact against the actual boots, knees and pack.
        centers = {'Root': np.zeros(3)}
        for name,parent in self.r.parent.items():
            if parent:
                centers[name] = centers[parent]+q[parent]@(self.b[name]-self.b[parent])
        rows = np.array([q[name][1] for name in self.b])
        offsets = np.array([centers[name][1]-q[name][1]@self.b[name] for name in self.b])
        heights = np.einsum('ijk,ik->ij',rows[self.r.joints],self.r.v)+offsets[self.r.joints]
        shift[1] = -np.min((heights*self.r.blend).sum(axis=1))
        return q,shift

    def sample(self, state, u):
        q,shift = self.fallen(u) if state=='death' else self.live(state,u)
        local = {k:q[parent].T@q[k] for k,parent in self.r.parent.items() if parent}
        local['Hips'] = (local['Hips'],shift)
        return local


def build(key):
    r = Rig(key)
    suit = Suit(r)
    durations = (dict(idle=2.4, move=.84, fire_r=.96, fire_l=.96, overload=1.2, death=1.36)
                 if suit.heavy else dict(idle=2.6, move=.76, heal=1.8, death=1.44))
    for state,duration in durations.items():
        r.clip(state,duration,lambda u,clip=state:suit.sample(clip,u))
    r.save()
    return r
