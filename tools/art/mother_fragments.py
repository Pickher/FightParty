"""Split the original skin only along tear lines. Keep the same UV islands,
triangle count and smooth normals until the instant of rupture.
"""
import numpy as np
from assimilation_glb import Source

BREAK = .32
EYES = [(0., .761, .824, .132)] + [
    (side*x, y, z, radius) for side in (-1, 1)
    for x, y, z, radius in ((.317, .685, .668, .054),
                            (.424, .753, .586, .080),
                            (.551, .851, .430, .093))]


def unit(v):
    return v/np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1.e-9)


def tear_groups(centers):
    # Roughly equal solid angles. Distort the boundary a little so that the
    # mantle splits between neighbouring folds rather than into regular tiles.
    k = np.arange(52)
    y = (k+.5)*2/len(k)-1.
    h = np.sqrt(1.-y*y)
    axes = np.column_stack((h*np.cos(2.4*k), y, h*np.sin(2.4*k)))
    direction = (centers-[0., .44, 0.])*[1., 1.43, 1.]
    direction += .047*np.sin(np.roll(centers, 1, axis=1)*17.+centers*5.)
    group = len(EYES)+np.argmax(direction@axes.T, axis=1)
    for i, (x, y, z, radius) in enumerate(EYES):
        group[np.linalg.norm(centers-[x, y, z], axis=1)<radius] = i
    return group


class MotherSource(Source):
    def __init__(self):
        super().__init__('同化之母')
        faces = self.faces
        groups = tear_groups(self.points[faces].mean(axis=1))
        keys = np.column_stack((faces.ravel(), np.repeat(groups, 3)))
        pairs, indices = np.unique(keys, axis=0, return_inverse=True)
        original, self.piece = pairs.T
        self.faces = indices.reshape(-1, 3).astype('<u2')
        self.points = self.points[original]
        self.uv = self.uv[original]
        self.smooth = self.weld[original]
        self.first, self.weld = np.unique(np.column_stack((self.smooth,self.piece)),
                                         axis=0, return_index=True, return_inverse=True)[1:]
        self.weld = self.weld.ravel()
        # The first four views are the original attribute and index buffers.
        # Leave embedded PBR image views unchanged.
        attrs = self.primitive['attributes']
        for name, data in [('POSITION',self.points), ('NORMAL',self._normals(self.points)),
                           ('TEXCOORD_0',self.uv), ('indices',self.faces)]:
            element = name=='indices'
            acc = self.doc['accessors'][self.primitive['indices'] if element else attrs[name]]
            acc['count'] = data.size if element else len(data)
            acc['bufferView'] = self._append(data.astype('<u2' if element else '<f4').tobytes())
            self.doc['bufferViews'][acc['bufferView']]['target'] = 34963 if element else 34962

    def _normals(self, points):
        n = np.zeros_like(points)
        a, b, c = points[self.faces].transpose(1, 0, 2)
        areas = np.cross(b-a, c-a)
        seam = self.smooth
        if hasattr(self,'broken') and id(points) in self.broken:
            seam = self.weld
        for col in self.faces.T:
            np.add.at(n, seam[col], areas)
        return unit(n[seam])

    def burst(self, shapes, keys, masks):
        # Eye patches also travel in the standalone GLB. At runtime the
        # shader hands them off to complete eyeballs with iris and sclera.
        masks[self.piece<len(EYES),0] = -1.
        swollen = shapes['Pressure']
        patches = np.unique(self.piece)
        rng = np.random.default_rng(9274)
        times = [.035,.08,.14,.21,.29,.37,.45,.53,.61,.70,.80,.91,1.04,1.20,1.42,1.68]
        frames = np.tile(swollen, (len(times),1,1))
        for k in patches:
            vertices = np.flatnonzero(self.piece==k)
            pts = swollen[vertices]
            center = (pts.max(axis=0)+pts.min(axis=0))*.5
            rel = pts-center
            eye = k<len(EYES)
            floor = center[1]<.13
            angle = np.arctan2(center[0],center[2])+rng.uniform(-.32,.32)
            radial = np.array([np.sin(angle),0.,np.cos(angle)])
            reach = rng.uniform(1.04,1.97)
            start = rng.uniform(.0,.022)
            flight = rng.uniform(.44,.87) if not floor else rng.uniform(.23,.43)
            if eye:
                angle = [-.13,-.97,-1.36,-1.68,.65,1.08,1.53][k]
                radial = np.array([np.sin(angle),0.,np.cos(angle)])
                reach, flight, start = 1.72, .84, 0.
            target = radial*reach
            target[1] = .045
            axis = unit(rng.uniform(-1.,1.,3))
            speed = rng.uniform(3.1,8.5)
            # A torn patch of muscle curls inwards at the edges. Bend it
            # before rotating so even a side view retains a rounded profile.
            outward = unit(center-[0.,.44,0.])
            across = rel-np.outer(rel@outward,outward)
            curvature = np.sum(across*across,axis=1)
            curl = np.outer(.048-.17*np.clip(curvature/.087,0.,1.),outward)
            if eye: curl *= .23
            gravity = 13.5
            for frame, t in zip(frames,times):
                age = max(t-start,0.)
                u = min(age/flight,1.)
                after = max(0.,age-flight)
                drift = min(1.,after/.35)
                # Each thrown lobe spins about its own centre. It folds as
                # pressure escapes, skids outwards on contact and sinks.
                a = speed*(min(age,flight)+.14*drift)
                folded = rel+curl*min(age/.18,1.)
                r = folded*np.cos(a)+np.cross(axis,folded)*np.sin(a)
                r += np.outer(folded@axis,axis)*(1.-np.cos(a))
                r *= 1.-(.14 if eye else .45)*min(1.,age/.28)
                drift_u = 1.-(1.-u)**1.48
                p = center*(1.-drift_u)+target*drift_u
                p[1] = center[1]*(1.-u)+target[1]*u
                p[1] += .5*gravity*flight*flight*u*(1.-u)
                p += .19*radial*(1.-(1.-drift)**2)
                r[:,1] *= 1.-.87*np.clip((u-.84)/.16,0.,1.)
                p[1] = max(p[1], -r[:,1].min()+.005)
                sink = min(1.,after/.54)
                frame[vertices] = p+r*(1.-.86*sink)-[0.,.24*sink,0.]
        for i, (frame,t) in enumerate(zip(frames,times)):
            name = 'Burst%02d'%i
            shapes[name] = frame
            keys.append((BREAK+t,name,'linear'))
        keys.append((2.6, name))

    def write(self, slug, poses, clips, **kwargs):
        self.broken = {id(poses[k]) for k in poses if k.startswith('Burst')}
        return super().write(slug, poses, clips, **kwargs)
