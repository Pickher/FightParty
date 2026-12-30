"""Bind the Coroner B specimen. All positions use +Z forward, +Y up."""
from math import sin, cos, tau
import numpy as np
from assimilation_glb import Source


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
        self.tips = {'Hook': self.tongue[np.argmin(y[self.tongue])]}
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
             hook=(0.,0.), drag=0., whip=0., stun=0., fall=0.):
        v = self.p.copy()
        x,y,z = self.p.T
        sack = smooth((abs(x)-.16)/.11)*smooth((y-.59)/.12)*smooth((.94-y)/.11)
        v[:,0] += np.sign(x)*sack*.033*breath
        v[:,1] += sack*.013*breath
        face = smooth((z-.15)/.29)*smooth((y-.58)/.10)
        face[self.tongue] = 1.
        v[:,1] += face*(.019*breath-.067*stun)
        v[:,0] -= face*.06*stun
        # Lengthen the tongue along the working shaft only. Keep the terminal
        # hook curved and the root attached to the rolling mouth.
        a = self.tongue
        w = smooth((.739-y[a])/.39)
        v[a,0] += .079*wave*w-.064*stun*w
        v[a,1] += w*(hook[0]+.026*wave)
        v[a,2] += w*(hook[1]-.11*drag)+.06*wave*np.sin(np.pi*w)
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
        self.poses[name] = v[self.s.weld]


def main():
    s = Source('验尸官')
    rig = Rig(s)
    p = rig.pose
    p('Rest')
    p('Breathe', wave=.8, breath=.88, whip=-.83)
    p('Taste', wave=-.96, breath=.31, spread=.19, whip=.47, hook=(-.08,.10))
    p('Glide', drag=1., wave=.48, whip=.83)
    p('Bank', drag=.8, wave=-.55, whip=-.73, breath=.56)
    p('Spot', breath=.81, spread=.51, hook=(.06,.10), whip=-.50)
    p('Reach', spread=1., hook=(-.412,.463), whip=.85, breath=-.32)
    p('Taut', spread=.93, hook=(-.305,.314), whip=.52, breath=.33)
    p('Tow', spread=.74, hook=(-.203,-.054), whip=-.51, breath=.74)
    p('Draw', spread=.35, hook=(-.026,-.325), breath=1., whip=-.87)
    p('Grip', hold=1., hook=(.087,-.123), breath=.73, whip=.36)
    p('Haul', hold=1., hook=(.13,-.075), whip=-.9, breath=1.)
    p('Sling', hold=1., hook=(.092,-.087), whip=.78, breath=.1)
    p('Uncoil', spread=.84, hook=(.096,.13), breath=-.27, whip=.72)
    p('Flinch', wave=.7, stun=1., spread=1.1, whip=1.03, hook=(.045,.04))
    p('Tremor', wave=-.79, breath=.8, stun=-.44, whip=-1.12)
    p('Plunge', drag=-.52, spread=.85, whip=-1., breath=-.83)
    p('Crumple', fall=1., spread=1., wave=-.18, whip=.71, breath=-1.)
    p('Still', fall=.91, spread=.89, wave=.37, whip=.48, breath=-1.)
    clips = {
        'idle': [(0.,'Rest'),(.65,'Breathe'),(1.44,'Taste'),(2.4,'Rest')],
        'move': [(0.,'Glide'),(.8,'Bank'),(1.6,'Glide')],
        'hook': [(0.,'Rest'),(.47,'Spot'),(.71,'Spot'),(.91,'Reach','linear'),
                 (1.06,'Reach'),(1.26,'Taut'),(1.52,'Tow'),(1.80,'Draw'),
                 (2.13,'Grip'),(2.65,'Haul'),(3.4,'Grip')],
        'carry': [(0.,'Grip'),(.65,'Haul'),(1.63,'Sling'),(2.4,'Grip')],
        'release': [(0.,'Grip'),(.63,'Haul'),(.94,'Grip'),(1.21,'Uncoil'),
                    (1.68,'Spot'),(2.4,'Rest')],
        'hit': [(0.,'Rest'),(.11,'Flinch'),(.31,'Tremor'),(.7,'Rest')],
        'death': [(0.,'Rest'),(.16,'Flinch'),(.51,'Plunge'),(.86,'Crumple'),
                  (1.03,'Still'),(1.25,'Crumple'),(1.61,'Still'),(2.2,'Still')]
    }
    # Relative wing shapes are an independent layer over the seven actions.
    for i in range(8):
        phase = tau*i/8
        rig.poses['Wing%d'%i] = rig.beat(.67*sin(phase),.35*cos(phase))
    def flap(clip, names, t, w):
        duration = clips[clip][-1][0]
        phase = t*round(duration*({'carry':11.,'move':10.}.get(clip,9.)))*8/duration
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
    s.write('coroner', rig.poses, clips, markers, rig.mask[s.weld], 'Coroner', overlay=flap)


if __name__=='__main__':
    main()
