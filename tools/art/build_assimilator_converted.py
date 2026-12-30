"""Bind the two converted infantry and graft the expedition issue weapons.

Python 3, NumPy, SciPy. Both Rodin meshes face +Z, with the soldier's right
hand on -X. Pivots are measured in unscaled source coordinates. Each GLB
contains the complete skin, weapon surfaces, muzzle bones and animation.
"""
from math import sin, cos, acos, tau
from pathlib import Path
import json
import struct

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial.transform import Rotation

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / 'assets/models'
FORCES = ROOT / 'data/forces'
X, Y, Z = np.eye(3)
I = np.eye(3)
SIDES = [('R', -1), ('L', 1)]


def unit(v):
    return v/max(1.e-9, np.linalg.norm(v))


def rot(x=0., y=0., z=0.):
    return Rotation.from_euler('xyz', [x, y, z]).as_matrix()


def align(a, b):
    a, b = unit(a), unit(b)
    return Rotation.from_rotvec(unit(np.cross(a,b))*acos(np.clip(a@b,-1.,1.))).as_matrix()


def smooth(a, b, t):
    u = np.clip((t-a)/(b-a), 0., 1.)
    return u*u*(3.-2.*u)


def pulse(t, a, b, c):
    return smooth(a,b,t)*smooth(c,b,t)


def forearms(p, faces, height):
    # Weld in a temporary graph only. Cutting below the shoulder separates the
    # fingers from the kneecap even where they overlap in a front projection.
    weld = np.unique(p,axis=0,return_inverse=True)[1].ravel()
    low = weld[faces[np.all(p[faces,1]<height,axis=1)]]
    graph = coo_matrix((np.ones(low.size), (low.ravel(),np.roll(low,1,axis=1).ravel())),
                       shape=(weld.max()+1,)*2)
    label = connected_components(graph,directed=False)[1][weld]
    groups = [label==label[np.argmax(p[:,0]*s)] for _,s in SIDES]
    assert not np.any(groups[0] & groups[1])
    return groups


class Rig:
    def __init__(self, heavy):
        self.heavy = heavy
        self.slug = 'assimilator_converted_' + ('demolisher' if heavy else 'assault')
        self.body = FORCES/'同化者'/('同化爆破手' if heavy else '同化突击部队')/'source'
        self.weapon = (FORCES/'远征军/爆破手/source/model_source.glb' if heavy else
                       MODELS/'expedition_assault/carbine.glb')
        self.scale = 2.25/1.765 if heavy else 1.
        self.periods = dict(zip(('idle','move','attack','hit','death'),
                                (2.6,1.44,1.94,.83,2.54) if heavy else (2.4,1.16,1.43,.68,2.15)))
        self.pivots = {}
        self.parents = {}
        self.centroid = np.zeros(3) if heavy else np.array([.212,0.,-.411])
        self.bone('Root', None, self.centroid)
        if heavy:
            self.bone('Hips','Root',(0,.927,-.045))
            self.bone('Chest','Hips',(0,1.08,-.02))
            self.bone('Head','Chest',(-.023,1.41,.192))
            for side,s in SIDES:
                self.leg(side,(.245*s,.87,-.026),(.345*s,.556,.084),(.396*s,.195,-.042))
                self.arm(side,(.485*s,1.36,-.078),(.637*s,1.104,-.024))
                self.bone('Muzzle'+side,'Fore'+side,np.array([.637*s,1.104,-.024])+
                          .784*unit(np.array([.168*s,-.526,.185])))
        else:
            self.bone('Hips','Root',(.213,.945,-.455))
            self.bone('Chest','Hips',(.212,1.147,-.40))
            self.bone('Head','Chest',(.32,1.52,-.218))
            self.leg('R',(.098,.936,-.396),(.012,.612,-.229),(-.117,.165,-.249))
            self.leg('L',(.34,.939,-.53),(.425,.574,-.345),(.47,.168,-.595))
            self.arm('R',(-.074,1.417,-.314),(-.238,1.2,-.084))
            self.arm('L',(.52,1.389,-.553),(.59,1.103,-.67))
            self.bone('HandL','ForeL',(.647,.844,-.636))
            self.bone('Carbine','ForeR',(-.321,1.034,.191))
            self.bone('MuzzleR','Carbine',(-.321,1.102,.701))

    def bone(self, name, parent, point):
        self.pivots[name] = (np.array(point)-self.centroid)*self.scale
        self.parents[name] = parent

    def leg(self, key, a,b,c):
        self.bone('Thigh'+key,'Hips',a)
        self.bone('Shin'+key,'Thigh'+key,b)
        self.bone('Boot'+key,'Shin'+key,c)

    def arm(self, key, a,b):
        self.bone('Upper'+key,'Chest',a)
        self.bone('Fore'+key,'Upper'+key,b)

    def skin(self, p, n, faces):
        x,y,z = p.copy().T
        h = self.heavy
        arms = forearms(p,faces,1.095 if h else 1.24)
        # Bury the old, fused proxy barrels inside the organic cuff, preserving
        # a sealed stump around the new rigid weapon instead of a cut seam.
        if h:
            for (key,s),mask in zip(SIDES,arms):
                base = np.array([.638*s,1.104,-.024])
                axis = unit(np.array([.184*s,-.415,.47]))
                u = (p-base)@axis
                # Retain the silver nozzle, aligned to the donor cuff. The
                # middle section is tucked inside its replacement armour.
                bore = unit(np.array([.168*s,-.526,.185]))
                frame = align(axis,bore)
                barrel = base+(p-base)@frame.T+.086*bore
                neck = base+.124*bore+.20*(barrel-base)
                f = smooth(.18,.42,u)[:,None]
                p += (mask*smooth(.03,.21,u))[:,None]*(neck+f*(barrel-neck)-p)
                n[mask] = n[mask]@frame.T
            arm = np.where(y<1.052,arms[0]|arms[1],smooth(.383,.548,abs(x)))
            arm *= smooth(1.73,1.46,y)
            head = smooth(1.38,1.58,y)*smooth(.27,.145,abs(x))*smooth(.0,.16,z)
            trunk = smooth(.88,1.16,y)
            legs = smooth(.982,.71,y)
            half = x>0.
        else:
            axis = unit(np.array([-.33,-.17,.62]))
            grip = np.array([-.321,1.034,.191])
            d = (p-grip)@axis
            pinch = arms[0]*smooth(-.015,.22,d)
            p += pinch[:,None]*(grip+.037*axis-.93*p-.07*grip)
            shoulder = np.where(x>.22,smooth(.455,.567,x),smooth(.088,-.093,x))
            arm = np.where(y<1.20,arms[0]|arms[1],shoulder)*smooth(1.607,1.346,y)
            head = smooth(1.44,1.62,y)*smooth(-.413,-.258,z)*smooth(.14,.26,x)
            trunk = smooth(.96,1.31,y)
            legs = smooth(1.041,.86,y)
            half = x>.21
        legs *= 1.-arm
        torso = (1.-arm-legs)*trunk
        w = {'Chest':torso*(1.-head),'Head':torso*head,'Hips':1.-arm-legs-torso}
        for k,(side,s) in enumerate(SIDES):
            frac = (half if s>0 else ~half)
            foot = frac*legs
            knee = smooth(.67,.48,y+.09*z) if h else smooth(.681,.514,y-.026*z)
            ankle = smooth(.31,.197,y) if h else smooth(.236,.14,y)
            w['Thigh'+side] = foot*(1.-knee)
            w['Shin'+side] = foot*knee*(1.-ankle)
            w['Boot'+side] = foot*knee*ankle
            limb = arm*np.where(y< (1.052 if h else 1.20),arms[k],frac)
            if h:
                elbow = smooth(1.215,1.045,y-.27*z)
            else:
                elbow = smooth(1.33,1.095,y-.24*z) if s<0 else smooth(1.186,1.025,y)
            wrist = smooth(.91,.768,y) if not h and s>0 else 0.
            w['Upper'+side] = limb*(1.-elbow)
            w['Fore'+side] = limb*elbow*(1.-wrist)
            if not h and s>0:
                w['HandL'] = limb*elbow*wrist
        p[:] = (p-self.centroid)*self.scale
        self.soles = {side:p[(y<.121)&(half if s>0 else ~half)] for side,s in SIDES}
        return w

    def transplant(self,p,n,f):
        if self.heavy:
            # Port each original gauntlet and its luminous cooling cells.
            masks = forearms(p,f,1.20)
            f = f[np.all((masks[0]|masks[1])[f],axis=1)]
            for (side,s),m in zip(SIDES,masks):
                p[m] -= [.573*s,1.16,.014]
                p[m] *= self.scale
                p[m] += self.pivots['Fore'+side]
            return f, {'Fore'+side:m for (side,_),m in zip(SIDES,masks)}
        r = rot(y=-tau/4)
        p[:] = p@r.T+self.pivots['Carbine']
        n[:] = n@r.T
        return f, {'Carbine':np.ones(len(p))}

    def step(self, side, s, pose, phase, mode, fall, crouch):
        h = self.heavy
        body = self.pivots
        hip,knee,foot = 'Thigh'+side,'Shin'+side,'Boot'+side
        start = pose['Hips'][0]+pose['Hips'][1]@(body[hip]-body['Hips'])
        u,v = body[knee]-body[hip], body[foot]-body[knee]
        a,b = np.linalg.norm(u), np.linalg.norm(v)
        target = body[foot].copy()
        toe = 0.
        if mode=='move':
            duty = .61 if h else (.67 if s<0 else .56)
            t = (phase+(.5 if s>0 else 0.))%1.
            swing = max(0.,(t-duty)/(1.-duty))
            target[2] = (.032 if h else .008)+(.83 if h else .94)*(smooth(0.,1.,swing)-t+duty/2.)
            target[0] *= (.87 if h else .76)
            lift = sin(swing*tau/2)**2
            target[1] += lift*(.143 if h else (.087 if s<0 else .176))
            target[0] += s*.033*lift
            toe = (.135 if h else .29)*sin(tau*swing)
        sole = rot(x=toe,y=-.19*fall*s)
        target[1] -= ((self.soles[side]-body[foot])@sole.T+body[foot])[:,1].min()
        target[2] -= (.27 if h else .41)*crouch
        vec = target-start
        axis = unit(vec)
        d = np.clip(np.linalg.norm(vec),abs(a-b)+.001,a+b-.002)
        pole = Z+s*X*(.31 if h else .13)
        proj = (a*a-b*b+d*d)/(2*d)
        joint = start+proj*axis+unit(pole-axis*(axis@pole))*np.sqrt(max(0.,a*a-proj*proj))
        pose[hip] = start,align(u,joint-start)
        pose[knee] = joint,align(v,target-joint)
        pose[foot] = target,sole

    def pose(self, mode, time):
        h = self.heavy
        rest = self.pivots
        t = time/self.periods[mode]
        f = tau*t
        walk = mode=='move'
        shooting = mode=='attack'
        down = mode=='death'
        hit = pulse(t,0.,.129,.52)-.32*pulse(t,.25,.55,.89) if mode=='hit' else 0.
        crouch = smooth(.06,.39,t) if down else 0.
        fall = smooth(.295,.626,t) if down else 0.
        impact = pulse(t,.618,.663,.745) if down else 0.
        flinch = pulse(t,0.,.078,.205) if down else 0.
        aim = 0.
        if shooting:
            aim = smooth(.026,.44 if h else .372,time)*smooth(self.periods[mode]-.04,1.22 if h else .89,time)
        release = smooth(.385,.718,t) if down else 0.
        curl = crouch-.92*release
        shot = [.58,1.06] if h else [.46,.60,.74]
        kicks = [pulse(time,u,u+(.066 if h else .031),u+(.326 if h else .141)) if shooting else 0. for u in shot]
        kick = sum(kicks)
        twist = (kicks[0]-kicks[1]) if h else kick
        wave = sin(f)
        beat = sin(2*f)
        strain = pulse(t,.61,.68,.76)-.46*pulse(t,.68,.74,.91) if mode=='idle' else 0.
        if walk:
            lateral = -(.082 if h else .093)*sin(f-.32)
            sink = (.074 if h else .102)+(.037 if h else .048)*sin(f*2+.61)+(.011 if h else .026)*cos(f)
            pitch = .08+.045*beat
            yaw = (.115 if h else .16)*cos(f+.25)
        else:
            lateral = .02*wave+.047*hit+.031*twist
            sink = .024-.015*wave+.068*aim+.026*kick+.067*hit+.046*flinch+.255*curl
            pitch = .042*wave-.225*hit-.16*flinch+.087*aim-.096*kick+.14*curl-.17*release
            yaw = .049*wave-.13*hit+.114*twist+.089*strain
        hips = rest['Hips']+np.array([lateral,-sink,-.054*aim-.074*hit-.04*kick-.09*curl])
        hip = rot(x=-.32*curl,y=-yaw*.39,z=-lateral*.54)
        chest = hips+hip@(rest['Chest']-rest['Hips'])
        upper = rot(pitch,yaw+(.0 if h else .186*aim),lateral*.98+.075*hit+.055*strain)
        headrot = upper@rot(-.051*wave+.14*strain+.165*hit+.16*aim,
                              -.132*wave-yaw*.53-.336*aim*(not h),.072*beat+.14*strain)
        head = chest+upper@(rest['Head']-rest['Chest'])
        pose = {'Root':(np.zeros(3),I),'Hips':(hips,hip),'Chest':(chest,upper),'Head':(head,headrot)}
        for j,(side,s) in enumerate(SIDES):
            self.step(side,s,pose,t,mode,fall,curl)
            arm,fore = 'Upper'+side,'Fore'+side
            shoulder = chest+upper@(rest[arm]-rest['Chest'])
            kick_j = kicks[j] if h else kick
            if not h and s>0:
                arm_r = upper@rot(-.48*sin(f-.26) if walk else .13*wave+.296*aim+.18*hit+.36*release,
                                  z=.087*wave+.19*hit+.24*crouch)
                fore_r = arm_r@rot(-.099-.176*wave-.335*hit-.42*curl+.12*release,z=.11*strain)
                elbow = shoulder+arm_r@(rest[fore]-rest[arm])
                pose[arm] = shoulder,arm_r
                pose[fore] = elbow,fore_r
                hand = elbow+fore_r@(rest['HandL']-rest[fore])
                pose['HandL'] = hand,fore_r@rot(.27*beat+.42*strain,z=.11*wave)
                continue
            swing = (.234 if h else .162)*s*sin(f-.24) if walk else .054*s*wave
            arm_r = upper@rot(swing-(.62 if h else .46)*aim+.258*kick_j+.225*hit,
                              -.17*s*aim, s*(.134*aim+.19*crouch))
            arm_r = arm_r@rot((.68 if h else .55)*release,z=s*(.21 if h else .35)*release)
            elbow = shoulder+arm_r@(rest[fore]-rest[arm])
            pose[arm] = shoulder,arm_r
            if h:
                # Alternating fire braces the off hand for the second shot.
                to = np.array([-.108*s,-.43+.062*s*wave,1.])
                to[1] += -.26*swing+.452*aim+.218*kick_j+.205*hit-.484*crouch
                to[0] += .195*s*(1.-aim)+.065*wave*(1.-aim)
                to += release*(np.array([.49*s,-.96,-.34])-to)
                fore_r = align(rest['Muzzle'+side]-rest[fore],to)
                pose[fore] = elbow,fore_r
                muzzle = elbow+fore_r@(rest['Muzzle'+side]-rest[fore])
            else:
                to = np.array([(-.187+.078*wave)*(1.-aim)+.021*kick,
                               (-.31+.098*wave-.18*swing)*(1.-aim)+.115*kick+.35*hit-.21*crouch,1.])
                to += release*(np.array([-.641,-.864,-.133])-to)
                barrel = align(Z,to)
                fore_r = align(rest['Carbine']-rest[fore],to+Y*(.38*aim-.118))
                pose[fore] = elbow,fore_r
                grip = elbow+fore_r@(rest['Carbine']-rest[fore])
                pose['Carbine'] = grip,barrel
                muzzle = grip+barrel@(rest['MuzzleR']-rest['Carbine'])
            pose['Muzzle'+side] = muzzle,align(Z,to)
        if down:
            # Fold onto the knees, then roll over one shoulder. Compute the
            # floor contact from the actual weighted surfaces on every sample.
            spin = rot((-1.43 if h else -1.60)*fall+.059*impact,.19*fall,(.095 if h else .086)*fall)
            pivot = hips+np.array([-.12*fall if h else .147*fall,0.,-.405*fall])
            for k,(q,r) in pose.items():
                if k!='Root':
                    pose[k] = pivot+spin@(q-hips),spin@r
            if fall>.65:
                self.settle(pose,smooth(.468,.717,t))
            low = min((coords@pose[k][1][1]+pose[k][0][1]).min() for k,coords in self.support.items())
            for k in pose:
                if k!='Root':
                    pose[k] = pose[k][0]+Y*(.025*impact-low),pose[k][1]
        return pose

    def settle(self, pose, blend):
        # Let boots, hands and barrels come to rest on the same plane as
        # the back. Rotate chains at the hip or shoulder, never scale limbs.
        def surface(k):
            point,frame = pose[k]
            return self.support[k]@frame.T+point
        ground = min(surface(k)[:,1].min() for k in ('Hips','Chest','Head'))
        for side,s in SIDES:
            limb = ['Upper'+side,'Fore'+side]
            if self.heavy or s<0:
                limb += ['Muzzle'+side]
            if not self.heavy:
                limb += ['Carbine' if s<0 else 'HandL']
            for chain in (limb,['Thigh'+side,'Shin'+side,'Boot'+side]):
                start = pose[chain[0]][0]
                delta = np.concatenate([surface(k) for k in chain if k in self.support])-start
                axis = unit(np.cross(Y,delta.mean(0)))
                lo,hi = -.91,.91
                for _ in range(9):
                    angle = (lo+hi)/2.
                    row = Rotation.from_rotvec(axis*angle).as_matrix()[1]
                    if (delta@row).min()+start[1]>ground+.01:
                        lo = angle
                    else:
                        hi = angle
                r = Rotation.from_rotvec(axis*blend*lo).as_matrix()
                for name in chain:
                    point,frame = pose[name]
                    pose[name] = start+r@(point-start),r@frame

    def local(self, mode, time):
        absolute = self.pose(mode,time)
        values = {}
        for k,parent in self.parents.items():
            point,axes = absolute[k]
            if parent:
                base,frame = absolute[parent]
                point,axes = frame.T@(point-base),frame.T@axes
            values[k] = point,Rotation.from_matrix(axes).as_quat()
        return values


class SkinFile:
    def __init__(self, rig):
        self.rig = rig
        self.blob = bytearray()
        self.primitives = []
        self.doc = {k:[] for k in ('bufferViews','accessors','images','textures','materials','animations')}
        self.nodes = [dict(name='Converted',mesh=0,skin=0)]
        self.doc.update(asset=dict(version='2.0',generator='FightParty / converted infantry'),
                        scene=0,scenes=[dict(nodes=[0,1])],nodes=self.nodes,
                        meshes=[dict(name='Infantry',primitives=self.primitives)],
                        samplers=[dict(magFilter=9729,minFilter=9987,wrapS=10497,wrapT=10497)])
        self.joints = {k:i for i,k in enumerate(rig.pivots,1)}
        self.support = {}
        self.surface(rig.body/'model_source.glb', False)
        self.surface(rig.weapon, True)
        rig.support = {k:np.concatenate(parts)-rig.pivots[k] for k,parts in self.support.items()}

    def view(self, data):
        self.blob.extend(bytes(-len(self.blob)%4))
        views = self.doc['bufferViews']
        views.append(dict(buffer=0,byteOffset=len(self.blob),byteLength=len(data)))
        self.blob.extend(data)
        return len(views)-1

    def store(self, array, kind, dtype='<f4', bound=False):
        a = np.ascontiguousarray(array,dtype=dtype)
        assert np.isfinite(a).all()
        acc = dict(bufferView=self.view(a.tobytes()),componentType={'u1':5121,'<u2':5123,'<f4':5126}[dtype],
                   count=len(a),type=kind)
        if bound or kind=='SCALAR':
            acc.update(min=np.atleast_1d(a.min(axis=0)).tolist(),max=np.atleast_1d(a.max(axis=0)).tolist())
        self.doc['accessors'].append(acc)
        return len(self.doc['accessors'])-1

    def texture(self, data, mime):
        at = len(self.doc['textures'])
        self.doc['images'].append(dict(bufferView=self.view(data),mimeType=mime))
        self.doc['textures'].append(dict(source=at,sampler=0))
        return dict(index=at)

    def surface(self, path, weapon):
        raw = path.read_bytes()
        end = 20+struct.unpack_from('<I',raw,12)[0]
        src = json.loads(raw[20:end])
        def block(i):
            desc = src['bufferViews'][i]
            start = end+8+desc.get('byteOffset',0)
            return raw[start:start+desc['byteLength']]
        def read(i):
            a = src['accessors'][i]
            dtype = {5123:'<u2',5126:'<f4'}[a['componentType']]
            return np.frombuffer(block(a['bufferView']),dtype,offset=a.get('byteOffset',0)).reshape(a['count'],-1)
        p,n,uv,faces = read(0).astype(float),read(1).astype(float),read(2),read(3).reshape(-1,3)
        if weapon:
            faces,w = self.rig.transplant(p,n,faces)
        else:
            assert len(p)==(9497 if self.rig.heavy else 7529)
            w = self.rig.skin(p,n,faces)
        used,indices = np.unique(faces,return_inverse=True)
        p = p[used]
        influences = np.zeros((len(p),len(self.joints)))
        for k,values in w.items():
            influences[:,self.joints[k]-1] = values[used]
        assert np.allclose(influences.sum(1),1.) and influences.min()>-1.e-6
        ids = np.argsort(-influences,axis=1)[:,:4]
        weights = np.take_along_axis(influences,ids,axis=1).clip(0.,1.)
        for k,i in self.joints.items():
            where = ids[:,0]==i-1
            if np.any(where):
                self.support.setdefault(k,[]).append(p[where])
        attrs = dict(POSITION=self.store(p,'VEC3',bound=True),NORMAL=self.store(n[used],'VEC3'),
                     TEXCOORD_0=self.store(uv[used],'VEC2'),JOINTS_0=self.store(ids,'VEC4','u1'),
                     WEIGHTS_0=self.store(weights/weights.sum(1,keepdims=True),'VEC4'))
        mat = src['materials'][0]
        for group in (mat,mat['pbrMetallicRoughness']):
            for prop,value in group.items():
                if prop.endswith('Texture'):
                    img = src['images'][src['textures'][value['index']]['source']]
                    group[prop] = self.texture(block(img['bufferView']),img['mimeType'])
        if not weapon or self.rig.heavy:
            mat.update(emissiveTexture=self.texture(path.with_name('texture_emissive.png').read_bytes(),'image/png'),
                       emissiveFactor=[.81,.79,.55] if not weapon else [.62,.89,1.])
        mat['name'] = 'Expedition' if weapon else 'Assimilated'
        self.doc['materials'].append(mat)
        self.primitives.append(dict(attributes=attrs,indices=self.store(indices.ravel(),'SCALAR','<u2'),
                                    material=int(weapon)))

    def build(self):
        rig = self.rig
        inverse = np.tile(np.eye(4),(len(self.joints),1,1))
        bind = rig.local('idle',0.)
        for k,i in self.joints.items():
            inverse[i-1,3,:3] = -rig.pivots[k]
            p,q = bind[k]
            self.nodes.append(dict(name=k,translation=p.tolist(),rotation=q.tolist()))
            parent = rig.parents[k]
            if parent:
                self.nodes[self.joints[parent]].setdefault('children',[]).append(i)
        self.doc['skins'] = [dict(name='InfantryRig',skeleton=1,joints=list(self.joints.values()),
                                  inverseBindMatrices=self.store(inverse,'MAT4'))]
        for mode,duration in rig.periods.items():
            clip = dict(name=mode,samplers=[],channels=[])
            stamps = np.linspace(0.,duration,round(60.*duration)+1)
            times = self.store(stamps,'SCALAR')
            keys = [rig.local(mode,t) for t in stamps]
            for k,i in self.joints.items():
                if k=='Root':
                    continue
                for component,path in enumerate(('translation','rotation')):
                    a = np.array([key[k][component] for key in keys])
                    if component:
                        for row in range(1,len(a)):
                            if a[row-1]@a[row]<0.:
                                a[row] *= -1.
                    clip['channels'].append(dict(sampler=len(clip['samplers']),target=dict(node=i,path=path)))
                    track = self.store(a,'VEC4' if component else 'VEC3')
                    clip['samplers'].append(dict(input=times,output=track,interpolation='LINEAR'))
            self.doc['animations'].append(clip)
        self.blob.extend(bytes(-len(self.blob)%4))
        self.doc['buffers'] = [dict(byteLength=len(self.blob))]
        meta = json.dumps(self.doc,separators=(',',':')).encode()
        meta += b' '*(-len(meta)%4)
        out = MODELS/rig.slug/(rig.slug+'.glb')
        out.parent.mkdir(exist_ok=True)
        out.write_bytes(struct.pack('<4sIII4s',b'glTF',2,28+len(meta)+len(self.blob),len(meta),b'JSON')
                        +meta+struct.pack('<I4s',len(self.blob),b'BIN\0')+self.blob)
        print(out.name,len(self.joints),'joints',out.stat().st_size,'bytes')


if __name__=='__main__':
    for heavy in (False,True):
        SkinFile(Rig(heavy)).build()
