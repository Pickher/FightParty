"""Bind the Coroner B specimen. All positions use +Z forward, +Y up."""
from math import sin, cos, tau
import numpy as np
from assimilation_glb import Source
from coroner_sucker import Sucker


def smooth(x):
    u = np.clip(x, 0., 1.)
    return u*u*(3.-2.*u)


def rotate(v, axis, angle):
    axis = np.asarray(axis)/np.linalg.norm(axis)
    a = np.asarray(angle)[...,None]
    return v*np.cos(a)+np.cross(axis,v)*np.sin(a)+(v@axis)[:,None]*axis*(1.-np.cos(a))


class Rig:
    def __init__(self, s):
        self.s = s
        self.p = s.points[s.first]
        links = [set() for _ in self.p]
        for i,j,k in s.weld[s.faces]:
            links[i].update((j,k))
            links[j].update((k,i))
            links[k].update((i,j))

        def part(cut, end):
            # Cut at the narrow joint, then follow the mesh rather than a box.
            tip = np.linalg.norm(self.p-end, axis=1).argmin()
            assert cut[tip]
            found = {tip}
            stack = [tip]
            while stack:
                for n in links[stack.pop()]:
                    if cut[n] and n not in found:
                        found.add(n)
                        stack.append(n)
            return np.array(sorted(found))

        x,y,z = self.p.T
        self.tongue = part((z>.43)&(y<.80), (.045,.423,.68))
        self.tail = part((z<-.125)&(abs(x)<.20), (.12,.14,-.33))
        self.pairs = []
        self.wings = []
        self.mask = np.zeros((len(x),2))
        self.sucker = Sucker(s,self.p,self.tongue)
        self.tips = {}
        for side, letter in [(-1,'L'),(1,'R')]:
            wing = part((y>.815)&(x*side>.245)&(z<.062), (.94*side,1.1,-.61))
            self.wings.append((wing,side))
            span = (x[wing]*side-.235)*.73+(.043-z[wing])*.68
            self.mask[wing,0] = smooth((span-.055)/.18)
            self.mask[wing,1] = np.clip(span,0.,1.)
            # The two short labial palps flank the tongue. Four longer,
            # load-bearing arms close around the breastplate and the knees.
            for row, (px,pz) in enumerate([(.31,.2),(.17,-.01),(.18,.34)]):
                ids = part(y<.625,(side*px,.15,pz))
                self.pairs.append((ids,side,row))
                self.tips[('Front','Rear','Palp')[row]+letter] = ids[y[ids].argmin()]
        assert len(self.tongue)==196 and len(self.tail)>740
        assert len(set().union(*(set(q) for q,_,_ in self.pairs)))==sum(len(q) for q,_,_ in self.pairs)
        self.poses = {}

    def beat(self, angle, twist):
        v = self.p.copy()
        for ids,d in self.wings:
            root = np.array([d*.232,.974,.042])
            arm = v[ids]-root
            radius = (arm[:,0]*d-arm[:,2])*.707
            w = smooth((radius-.025)/.173)
            # The trailing edge twists at stroke reversal, while the wing root
            # is pinned to the unmodified outer shell of the thorax.
            arm = rotate(arm, [d*.74,0,-.67], twist*d*w)
            arm = rotate(arm, [.67,0,d*.74], angle*w*(.88+.12*radius))
            v[ids] = root+arm
        return v[self.s.weld]

    def pose(self, name, *, wave=0., breath=0., spread=0., hold=0.,
             drag=0., whip=0., stun=0., fall=0., cup=None,
             pitch=.66, flare=.82, length=1., seal=0., bow=0.):
        v = self.p.copy()
        x,y,z = self.p.T
        sack = smooth((abs(x)-.16)/.11)*smooth((y-.59)/.12)*smooth((.94-y)/.11)
        v[:,0] += np.sign(x)*sack*.033*breath
        v[:,1] += sack*.013*breath
        face = smooth((z-.15)/.29)*smooth((y-.58)/.10)
        face[self.tongue] = 1.
        v[:,1] += face*(.019*breath-.067*stun)
        v[:,0] -= face*.06*stun
        a = self.tail
        bend = smooth((-.13-z[a]+.83*(.73-y[a]))/.91)
        v[a] = [.0,.72,-.17]+rotate(v[a]-[.0,.72,-.17], [1,0,0], bend*(.64*drag+.22*wave+.4*stun+.14*hold))
        v[a,0] += bend*(.225*whip+.075*np.sin(6.*y[a])*wave)
        for ids,side,row in self.pairs:
            u = np.clip((.621-y[ids])/.51,0.,1.)
            w = smooth(u)
            v[ids,0] += side*(.20*spread+.045*wave*(row-1))*w
            v[ids,2] -= (.245*drag+.047*side*whip)*w
            v[ids,1] += (.076*spread+.063*wave*side+.075*drag)*w
            # Wrap under the passenger from both sides. The paired palps
            # fold back against the chin, clear of the lifting tongue.
            if row == 2:
                v[ids,2] += .115*w*(spread+hold)
                v[ids,1] += .213*w*hold
            else:
                target_z = (.426 if row==0 else -.045)+(-1 if row==0 else 1)*.192*smooth((u-.56)/.41)
                target_x = np.full_like(u, side*(.342 if row==0 else .178))
                target_y = .622-.534*u+.038*smooth((u-.81)/.19)
                q = (smooth(u/.54)*hold)[:,None]
                rest = self.p[ids]
                delta = np.stack([target_x,target_y,target_z],axis=1)-rest
                # Preserve each segment's cross section along the wrap.
                center = rest.copy()
                for k in (0,2):
                    center[:,k] = np.interp(u,np.arange(11)*.1,
                        [rest[np.abs(u-b)<.076,k].mean() if np.any(np.abs(u-b)<.076)
                         else rest[np.abs(u-b).argmin(),k] for b in np.arange(11)*.1])
                delta[:,[0,2]] += (rest-center)[:,[0,2]]
                v[ids] += q*delta
        if fall:
            # Body lands on its side. The lower appendages fold along the
            # floor instead of penetrating it as the thorax loses height.
            # Keep the collapse monotone in height. Each limb sweeps to its
            # own side, including the two that straddle the local Z origin.
            direction = np.ones(len(v))
            direction[self.tail] = -1.
            for ids,_,row in self.pairs:
                if row==1: direction[ids] = -1.
            v[:,2] += .44*fall*np.maximum(0.,.55-v[:,1])*direction
            height = np.interp(v[:,1],[0.,.18,.58,.82,1.3],[0.,.064,.20,.33,.804])
            v[:,1] += fall*(height-v[:,1])
            v[:,1] -= v[:,1].min()
        if cup is None:
            cup = (.075*wave-.08*stun,.35+.035*wave,.705-.12*drag)
        if fall:
            cup = (.12*wave,.071,.89)
            pitch, length = 1.35,.68
        self.sucker.pose(name,v,np.array(cup),pitch,flare,length,seal,bow)
        self.poses[name] = v[self.s.weld]


def main():
    s = Source('验尸官')
    rig = Rig(s)
    p = rig.pose
    p('Rest')
    p('Breathe', wave=.8, breath=.88, whip=-.83)
    p('Taste', wave=-.96, breath=.31, spread=.19, whip=.47, cup=(-.08,.29,.78), pitch=1.06, flare=.96)
    p('Glide', drag=1., wave=.48, whip=.83)
    p('Bank', drag=.8, wave=-.55, whip=-.73, breath=.56)
    p('Spot', breath=.81, spread=.51, cup=(0.,.421,.786), pitch=1.05, whip=-.50)
    p('Cast', spread=.86, cup=(-.032,.219,.965), pitch=.46, flare=.92, whip=.48)
    # Seat the mouth on the belt. Compress it with no movement of the
    # sealing edge, then draw the neck up before the weight comes off the floor.
    contact = (-.048,-.0364,1.121)
    p('Reach', spread=1., cup=(-.048,-.043,1.121), pitch=0., flare=.79, whip=.85, breath=-.32)
    p('Seal', spread=1., cup=contact, pitch=0., flare=1., length=.52, seal=1.,
      bow=.057, breath=-.94, whip=.75)
    p('Taut', spread=.96, cup=contact, pitch=0., flare=1., length=.85, seal=1.,
      bow=-.025, breath=.14, whip=.56)
    p('Lift', spread=.89, cup=(-.048,.076,.985), pitch=0., flare=1., seal=1.,
      whip=.21, breath=.43)
    p('Tow', spread=.74, cup=(-.048,.186,.61), pitch=0., flare=1., seal=1.,
      whip=-.51, breath=.74)
    p('Draw', spread=.35, cup=(-.048,.325,.229), pitch=0., flare=1., length=.86,
      seal=1., breath=1., whip=-.87)
    seat = (-.048,.3296,.191)
    p('Seat', spread=.16, hold=.28, cup=seat, pitch=0., flare=1., length=.77,
      seal=1., breath=.96, whip=-.55)
    p('Clamp', hold=1., cup=seat, pitch=0., flare=1., length=.72, seal=1.,
      breath=.79, whip=.2)
    p('Peel', hold=1., cup=(-.04,.409,.24), pitch=.64, flare=.88, length=.78,
      seal=.34, breath=.73, whip=.36)
    p('Recoil', hold=1., cup=(-.017,.5,.617), pitch=.98, flare=.77, length=.78,
      breath=.64, whip=.62, bow=.054)
    p('Grip', hold=1., cup=(.014,.431,.585), pitch=.67, flare=.73, breath=.73, whip=.36)
    p('Haul', hold=1., cup=(.055,.471,.63), pitch=.81, flare=.74, whip=-.9, breath=1.)
    p('Sling', hold=1., cup=(-.04,.44,.593), pitch=.61, flare=.75, whip=.78, breath=.1)
    p('Uncoil', spread=.84, cup=(.06,.435,.83), pitch=.82, breath=-.27, whip=.72)
    p('Flinch', wave=.7, stun=1., spread=1.1, whip=1.03, cup=(-.14,.436,.784))
    p('Tremor', wave=-.79, breath=.8, stun=-.44, whip=-1.12)
    p('Plunge', drag=-.52, spread=.85, whip=-1., breath=-.83)
    p('Crumple', fall=1., spread=1., wave=-.18, whip=.71, breath=-1.)
    p('Still', fall=.91, spread=.89, wave=.37, whip=.48, breath=-1.)
    # Reference length for an eight-grid cast. The renderer retargets the
    # same continuous mesh to the chosen enemy or the belt of the fallen.
    p('Brace', spread=.60, breath=.92, cup=(0.,.515,.704), pitch=1.48, whip=-.67)
    p('Lash', spread=.97, breath=-.35, cup=(0.,.44,2.48), pitch=1.45, whip=.88)
    p('Latch', spread=.82, breath=-.55, cup=(0.,.28,4.2), pitch=1.57, flare=.85)
    p('HoldFast', spread=.56, breath=.56, cup=(0.,.28,4.12), pitch=1.57, flare=1.,
      seal=1., length=.55, whip=.91)
    p('Winch', spread=.22, breath=1., cup=(0.,.61,3.42), pitch=1.57, flare=1.,
      seal=1., length=.94, whip=-.80)
    p('Heave', spread=.18, breath=1.16, cup=(0.,.80,2.82), pitch=1.57, flare=1.,
      seal=1., length=.84, whip=-.61)
    # Peel at the apex. The curling lip outruns the airborne victim.
    p('Unseal', spread=.38, breath=.66, cup=(.064,.87,2.21), pitch=1.30,
      flare=.73, length=1.05, bow=-.06, whip=.28)
    p('Flick', wave=-.48, cup=(-.16,.72,1.04), pitch=1.16, flare=.76,
      length=.83, bow=.05, whip=.95)
    p('Dive', spread=.97, breath=-.36, cup=(-.024,.22,2.56), pitch=.81, whip=.95)
    p('Find', spread=1., breath=-.51, cup=(-.048,-.45,4.39), pitch=0., flare=.83)
    p('Fasten', spread=1., breath=-.91, cup=(-.048,-.45,4.39), pitch=0., flare=1.,
      length=.56, seal=1., bow=.05, whip=.78)
    p('Rescue', spread=.87, breath=1., cup=(-.048,.13,2.42), pitch=0., flare=1.,
      length=.94, seal=1., whip=-.83)
    # Opposing flank contractions vent the gas, independently of the wings.
    p('Inflate', spread=.78, breath=1.94, whip=-.87, cup=(0.,.45,.74))
    p('Vent', spread=1., breath=-1.28, drag=.37, whip=1., cup=(.03,.48,.715))
    p('Purge', wave=-.72, spread=.66, breath=-.57, whip=-1., cup=(-.09,.39,.65))
    clips = {
        'idle': [(0.,'Rest'),(.65,'Breathe'),(1.44,'Taste'),(2.4,'Rest')],
        'move': [(0.,'Glide'),(.8,'Bank'),(1.6,'Glide')],
        'hook': [(0.,'Rest'),(.47,'Spot'),(.71,'Spot'),(.81,'Cast','linear'),
                 (.91,'Reach','linear'),(1.,'Seal'),(1.11,'Taut'),(1.30,'Lift'),
                 (1.53,'Tow'),(1.80,'Draw'),(1.91,'Seat'),(2.05,'Clamp'),
                 (2.14,'Peel'),(2.29,'Recoil'),(2.47,'Grip'),(2.77,'Haul'),(3.4,'Grip')],
        'carry': [(0.,'Grip'),(.65,'Haul'),(1.63,'Sling'),(2.4,'Grip')],
        'release': [(0.,'Grip'),(.63,'Haul'),(.94,'Grip'),(1.21,'Uncoil'),
                    (1.68,'Spot'),(2.4,'Rest')],
        'capture': [(0.,'Rest'),(.32,'Brace'),(.4,'Brace'),(.57,'Lash','linear'),
                    (.75,'Latch','linear'),(.798,'HoldFast'),(.93,'Winch','linear'),
                    (1.074,'Heave','linear'),(1.12,'Unseal','linear'),(1.205,'Flick'),
                    (1.28,'Recoil'),(1.44,'Taste'),(1.72,'Rest'),(2.54,'Breathe'),(3.25,'Rest')],
        'retrieve': [(0.,'Rest'),(.31,'Brace'),(.4,'Brace'),(.58,'Dive','linear'),
                     (.75,'Find','linear'),(.79,'Fasten'),(.92,'Rescue'),(1.05,'Clamp'),
                     (1.115,'Peel'),(1.21,'Recoil'),(1.29,'Grip'),(1.85,'Haul'),(2.4,'Grip')],
        'vent': [(0.,'Rest'),(.36,'Breathe'),(.4,'Breathe'),(.465,'Flinch'),
                 (.55,'Inflate'),(.67,'Vent'),(.83,'Purge'),(1.08,'Tremor'),(1.31,'Rest'),
                 (2.05,'Glide'),(2.88,'Bank'),(3.73,'Breathe'),(4.66,'Taste'),(5.85,'Rest')],
        'hit': [(0.,'Rest'),(.11,'Flinch'),(.31,'Tremor'),(.7,'Rest')],
        'death': [(0.,'Rest'),(.16,'Flinch'),(.51,'Plunge'),(.86,'Crumple'),
                  (1.03,'Still'),(1.25,'Crumple'),(1.61,'Still'),(2.2,'Still')]
    }
    # Relative wing shapes are an independent layer over all actions.
    for i in range(8):
        phase = tau*i/8
        rig.poses['Wing%d'%i] = rig.beat(.67*sin(phase),.35*cos(phase))
    def flap(clip, names, t, w):
        # A single continuous pull. Round the intermediate keys with
        # quadratic arcs instead of bringing the load to rest at each one.
        if clip=='hook':
            guides = [(at,label) for at,label,*_ in clips[clip] if 1.11<=at<=1.91]
            for j,(at,label) in enumerate(guides):
                before,prev = guides[max(0,j-1)]
                after,nxt = guides[min(len(guides)-1,j+1)]
                lo,hi = .5*(before+at),.5*(after+at)
                inside = (t>=lo)&(t<hi)
                u = (t[inside]-lo)/(hi-lo)
                w[inside] = 0.
                w[inside,names.index(prev)] += .5*(1.-u)**2
                w[inside,names.index(label)] += .5+u*(1.-u)
                w[inside,names.index(nxt)] += .5*u*u
        duration = clips[clip][-1][0]
        phase = t*round(duration*({'carry':11.,'move':10.,'capture':11.,'retrieve':11.,'vent':10.}.get(clip,9.)))*8/duration
        if clip=='death':
            phase = np.minimum(t,.53)*68.
        k = np.floor(phase).astype(int)
        strength = 1.-smooth((t-.13)/.43) if clip=='death' else 1.
        w[np.arange(len(t)), -8+k%8] = strength*(1.-(phase-k))
        w[np.arange(len(t)), -8+(k+1)%8] = strength*(phase-k)
    markers = {label: np.asarray([v[s.first[i]] for v in rig.poses.values()])
               for label,i in rig.tips.items()}
    # Absolute-position tracks use the base marker only once.
    for track in markers.values():
        track[-8:] = 0.
    mask = rig.sucker.splice(s,rig.poses,markers,rig.mask[s.weld])
    s.write('coroner', rig.poses, clips, markers, mask, 'Coroner', overlay=flap)


if __name__=='__main__':
    main()
