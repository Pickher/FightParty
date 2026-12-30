"""Blast Rat. Bind the original four claws, mandibles and pressurized shell."""
from math import cos, sin, tau
from heapq import heappush, heappop

import numpy as np
from assimilation_glb import Source

STEP = .48
STRIDE = .72
RADIUS = .65
ROLL = .84
FRAMES = 24


def ease(x):
    t = np.clip(x, 0., 1.)
    return t*t*(3.-2.*t)


class Rat:
    def __init__(self, source):
        self.points = source.points
        # Trace distance along the welded skin so a claw can move away from
        # the belly without pulling the nearby underside of the sac with it.
        v, w = np.unique(self.points, axis=0, return_inverse=True)
        w = w.ravel()
        links = [{} for _ in v]
        for a,b,c in w[source.faces]:
            for i,j in [(a,b),(b,c),(c,a)]:
                if j not in links[i]:
                    links[i][j] = links[j][i] = np.linalg.norm(v[i]-v[j])

        def reach(seed, free, fixed):
            i = np.linalg.norm(v-seed,axis=1).argmin()
            dist = np.full(len(v), fixed)
            dist[i] = 0.
            todo = [(0., i)]
            while todo:
                d,j = heappop(todo)
                if d>dist[j]:
                    continue
                for k,length in links[j].items():
                    if d+length < dist[k]:
                        dist[k] = d+length
                        heappush(todo,(dist[k], k))
            return ease((fixed-dist[w])/(fixed-free))

        self.legs = []
        self.jaws = []
        for side in [-1.,1.]:
            for end in [1.,-1.]:
                seed = (.488*side,0.,.61) if end>0 else (.779*side,.004,-.386)
                claw = reach(seed,.116,.50 if end>0 else .535)
                self.legs.append((side,end,np.array(seed),claw))
            self.jaws.append((side,reach((.06*side,.118,.92), .078, .268)))
        self.fold = sum(limb[3] for limb in self.legs)
        x,y,z = self.points.T
        self.head = ease((z-.47)/.29)*ease((.43-np.abs(x))/.18)
        self.sac = ease((y-.19)/.56)*(1.-self.head)

    def pose(self, *, phase=None, puff=0., sniff=0., rock=0., bite=0., hit=0.,
             crouch=0., spring=0., fold=0., pack=0., split=0.):
        v = self.points.copy()
        x,y,z = self.points.T
        head,sac = self.head,self.sac
        if phase is not None:
            f = tau*phase
            # Weight passes diagonally. The soft chamber lags behind the feet.
            rock = .88*sin(f-.4)
            sniff = .52*cos(2.*f+1.1)
            bite = .35+.47*sin(f)
            puff = -.26*cos(2.*f-.56)
            spring = .024+.041*sin(f)**2
        v[:,0] += (.085*rock+.22*hit)*y + .085*sniff*head
        v[:,1] += .08*sniff*head+.055*rock*x
        v[:,2] += .028*sniff*head-.046*rock*x-.095*hit*y
        for side,weight in self.jaws:
            v[:,0] += side*weight*.054*bite
            v[:,1] -= weight*.018*bite
            v[:,2] += weight*.029*bite
        v[:,0] *= 1.+.145*puff*sac+.064*crouch
        v[:,1] *= 1.+.087*puff*sac-.15*crouch-.21*hit*np.exp(-((x+.48)**2+z*z)/.33)
        v[:,2] *= 1.+.131*puff*sac+.057*crouch
        v[:,1] += spring
        for side,end,toe,skin in self.legs:
            foot = self.points.copy()
            foot[:,1] -= toe[1]
            if phase is not None:
                # Stance covers exactly half a stride. The planted tip moves
                # backwards at the same speed as the actor moves forwards.
                q = (phase + (.5 if side*end<0. else 0.)) % 1.
                swing = max(0.,2.*q-1.)
                raise_by = sin(np.pi*swing)**2
                travel = STRIDE*(.25-q+ease(swing))
                foot[:,2] += travel
                foot[:,0] += side*.056*raise_by
                foot[:,1] += .145*raise_by
            foot[:,0] += side*.067*crouch
            v += skin[:,None]*(foot-v)
        if fold:
            # The head bows first, then the spread claws gather under the
            # carapace. Pressure from within rounds the whole shell.
            v[:,0] *= 1.-fold*(.085+.108*self.fold)
            v[:,2] *= 1.-fold*(.175+.12*self.fold+.085*head)
            v[:,1] += fold*(.096*self.fold-.054*head)
        if pack:
            v[:,1] -= RADIUS
            radii = np.linalg.norm(v,axis=1)
            shell = RADIUS+.068*np.tanh(4.*(radii-.66))
            v *= (1.+pack*(shell/radii-1.))[:,None]
            v[:,1] += RADIUS
        if split:
            v[:,0] *= 1.+.47*split
            v[:,2] *= 1.+.34*split
            v[:,1] *= 1.-.91*split
        v[:,1] -= v[:,1].min()
        return v


def animation(rig):
    p = rig.pose
    table = dict(Rest=p(), Sniff=p(sniff=.84, rock=.47, puff=.55, bite=.86),
                 Air=p(sniff=.16, rock=.24, puff=.87, bite=.24),
                 Scent=p(sniff=-.63, rock=-.64, puff=-.45, bite=.64),
                 Brace=p(crouch=.83,puff=.48,sniff=-.72),
                 Huddle=p(fold=.70,crouch=.17,sniff=-.62,pack=.2),
                 Ball=p(fold=1.,pack=1.),
                 Shock=p(rock=.49,hit=.96,crouch=.21,bite=.82),
                 Jolt=p(rock=-.85,hit=-.23,puff=.30,sniff=.45),
                 Swell=p(puff=1.32,bite=1.,sniff=.79,crouch=.16),
                 Pressure=p(puff=1.94,bite=.83,sniff=.37,crouch=-.22),
                 Pop=p(puff=.20,split=.98,crouch=.37))
    for i in range(FRAMES):
        table[f'Step{i:02}'] = p(phase=i/FRAMES)
    clips = {
        'idle': [(0.,'Rest'),(.6,'Air'),(.82,'Sniff'),(1.12,'Air'),(1.84,'Scent'),(2.4,'Rest')],
        'move': [(i*STEP/FRAMES,f'Step{i%FRAMES:02}','linear') for i in range(FRAMES+1)],
        'curl': [(0.,'Rest'),(.19,'Brace'),(.33,'Huddle'),(.47,'Ball'),(1.,'Ball')],
        'hit': [(0.,'Rest'),(.105,'Shock'),(.25,'Jolt'),(.43,'Scent'),(.68,'Rest')],
        'burst': [(0.,'Rest'),(.29,'Swell'),(.44,'Brace'),(.57,'Pressure'),
                  (.61,'Pressure'),(.69,'Pop'),(1.75,'Pop')]
    }
    # A rolling shell is not quite a perfect sphere. Bake the changing
    # contact height around its axle, keeping the studio ground at Y=0.
    pivot = np.array([0., RADIUS, 0.])
    names = ['Ball']
    for i in range(1,FRAMES):
        angle = tau*i/FRAMES
        c, s = cos(angle), sin(angle)
        turn = np.array([[1.,0.,0.],[0.,c,-s],[0.,s,c]])
        v = (table['Ball']-pivot) @ turn.T
        v[:,1] -= v[:,1].min()
        names.append(f'Spin{i:02}')
        table[names[-1]] = v
    clips['roll'] = [(i*ROLL/FRAMES,pose,'linear') for i,pose in enumerate(names+['Ball'])]
    return table,clips


def build():
    source = Source('爆鼠')
    rig = Rat(source)
    poses,clips = animation(rig)
    # Contact points on the actual claws, usable for footfall effects.
    markers = {}
    for side,end,toe,_ in rig.legs:
        label = ('Fore' if end>0 else 'Hind')+('L' if side<0 else 'R')
        tip = np.linalg.norm(source.points-toe,axis=1).argmin()
        markers[label] = [v[tip] for v in poses.values()]
    source.write('blastrat', poses, clips, markers=markers, name='Blastrat')


if __name__ == '__main__':
    build()
