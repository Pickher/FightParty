"""Replace the Coroner's pointed proboscis below the mouth with a muscular cup."""
import numpy as np

# A section from the narrow neck over the rolled lip, then inside the cavity.
# Radius, height above the sealing edge and longitudinal material coordinate.
PROFILE = np.array([
    (.024,.114,.23), (.030,.105,.26), (.031,.097,.29), (.027,.088,.31),
    (.029,.072,.34), (.037,.057,.37), (.050,.044,.40), (.065,.034,.44),
    (.074,.031,.47), (.080,.025,.51), (.082,.016,.54), (.081,.008,.57),
    (.075,.000,.60), (.066,.002,.63), (.060,.009,.66), (.054,.017,.70),
    (.043,.027,.74), (.031,.036,.79), (.022,.037,.82), (.016,.033,.85),
    (.011,.035,.88), (.008,.047,.94), (.004,.053,.98),
])
# Height loss around the assault trooper's convex belt relative to its crown.
# Measured in the carrier frame at the seated radius, starting on +X.
BELT = .001*np.array([17,18,18,15,14,19,25,33,24,19,20,10,
                      10,9,13,22,19,35,34,28,21,20,21,22])
N = len(BELT)
A = np.arange(N)*2*np.pi/N
SHAFT = 16


def ring(axis):
    right = np.array([1.,0.,0.])-axis*axis[0]
    right /= np.linalg.norm(right)
    return np.outer(np.cos(A),right)+np.outer(np.sin(A),np.cross(axis,right))


def tongue(start, tip, pitch, flare, length, seal, bow, pulse):
    """Sweep a tapered shaft along a cubic, tangent to the rotating bell."""
    normal = np.array([0., np.cos(pitch), -np.sin(pitch)])
    end = tip+normal*length*PROFILE[0,1]
    span = np.linalg.norm(end-start)
    a = start+np.array([0.,-.30,.16])*span
    if span>1.:
        # Keep the long cast clear of intervening ground units.
        a = start+.30*(end-start)+[0.,.26,0.]
    b = end+normal*min(.21*span,.135)
    rings = []
    for u in np.arange(1,SHAFT+1)/(SHAFT+1):
        v = 1.-u
        center = v**3*start+3*v*v*u*a+3*v*u*u*b+u**3*end
        tangent = 3*(v*v*(a-start)+2*v*u*(b-a)+u*u*(end-b))
        center[2] += bow*16*(u*v)**2
        tangent[2] += bow*32*u*v*(v-u)
        # Under tension the middle thins, leaving both insertions broad.
        radius = (.020+.004*u)-min(.007,.009*span)*np.sin(np.pi*u)
        # Longitudinal fibres and transverse folds soften as the shaft extends.
        # A short contraction moves up from the cup as the seal takes load.
        radius += .006*np.exp(-((u-pulse)/.15)**2)
        fibres = 1.+.052*np.cos(6*A+u)
        radius *= 1.+.095*np.cos(8*np.pi*u)*max(0.,1.-span)
        rings.append(center+radius*fibres[:,None]*ring(tangent/np.linalg.norm(tangent)))
    radial = ring(-normal)
    for radius,h,zone in PROFILE:
        # Stretch only the skirt. The fleshy neck keeps its diameter.
        width = radius*(1.+(flare-1.)*np.clip((zone-.28)/.16,0.,1.))
        ribs = .084*np.cos(8*A)*np.exp(-((zone-.39)/.082)**2)
        grooves = .004*np.cos(8*A)*np.exp(-((zone-.745)/.07)**2)
        fold = np.clip(1.-h/.05,0.,1.)*seal
        if zone>.60:
            # The inner lip sits higher on the rounded sides of the belt.
            fold *= .79
        rings.append(tip+radial*(width*(1.+ribs))[:,None]+
                     np.outer(length*h+grooves-BELT*fold,normal))
    return np.vstack([*rings,tip+normal*length*.055])


class Sucker:
    def __init__(self, source, p, original):
        # Cut once across the eight-sided neck, keeping its welded boundary.
        self.cut = np.zeros(len(p),dtype=bool)
        self.cut[original] = p[original,1]<.65
        faces = source.weld[source.faces]
        removed = faces[self.cut[faces].any(axis=1)]
        rim = np.unique(removed[~self.cut[removed]])
        assert len(rim)==8
        x,_,z = (p[rim]-p[rim].mean(0)).T
        self.root = rim[np.argsort(np.mod(np.arctan2(z,x)+.2,2*np.pi))]
        self.mesh = {}
        self.centers = {}

    def pose(self, name, points, tip, pitch, flare, length, seal, bow):
        self.centers[name] = tip
        pulse = {'Seal':.87,'Taut':.62,'Lift':.26,'HoldFast':.83,'Fasten':.83,'Rescue':.40,'Winch':.35}.get(name,-1.)
        self.mesh[name] = tongue(points[self.root].mean(0),tip,pitch,flare,length,seal,bow,pulse)

    def splice(self, s, poses, markers, mask):
        # Keep the existing split UV vertices everywhere except the removed
        # spike. The wing layers must contribute zero displacement to the cup.
        faces = s.faces[~self.cut[s.weld[s.faces]].any(axis=1)]
        keep, remap = np.unique(faces.ravel(),return_inverse=True)
        boundary = [np.flatnonzero(s.weld[keep]==i)[0] for i in self.root]
        count = len(keep)
        rows = SHAFT+len(PROFILE)
        rings = np.arange(count,count+rows*N).reshape(rows,N)
        added = []
        for j,idx in enumerate(boundary):
            nxt = boundary[(j+1)%8]
            q = rings[0,(3*j+np.arange(4))%N]
            added.extend([(idx,q[1],q[0]), (idx,nxt,q[1]),
                          (nxt,q[2],q[1]), (nxt,q[3],q[2])])
        for upper,lower in zip(rings,rings[1:]):
            for k in range(N):
                j = (k+1)%N
                added.extend([(upper[k],upper[j],lower[k]), (upper[j],lower[j],lower[k])])
        for k in range(N):
            added.append((rings[-1,k],rings[-1,(k+1)%N],count+rows*N))
        s.faces = np.vstack((remap.reshape(-1,3),added))
        for name in poses:
            poses[name] = np.vstack((poses[name][keep],self.mesh.get(name,self.mesh['Rest'])))
        # Keep Hook as the mechanical centre. Sample the actual rolled edge
        # and neck too, so the pressure stroke can be checked independently.
        markers['Hook'] = np.array([self.centers.get(k,(0.,0.,0.)) for k in poses])
        for label,row in [('Lip',SHAFT+12),('Neck',SHAFT)]:
            markers[label] = np.array([v[rings[row,0]] for v in poses.values()])
            markers[label][-8:] = 0.
        # Reuse the original tongue's PBR strip. UV2 distinguishes the new
        # mucosa from the positive wing mask, without adding a draw call.
        zone = np.r_[np.linspace(.01,.21,SHAFT),PROFILE[:,2]]
        u = np.repeat(.719+.112*zone**.55,N)
        v = np.tile(.128+.014*np.cos(A),rows)
        s.uv = np.vstack((s.uv[keep],np.column_stack((u,v)),[.84,.125]))
        folds = np.tile(-1.-.5*np.cos(8*A),rows)
        mask = np.vstack((mask[keep],np.column_stack((folds,np.repeat(zone,N))),[-1.,1.]))
        s.points = poses['Rest']
        _,s.first,weld = np.unique(s.points,axis=0,return_index=True,return_inverse=True)
        s.weld = weld.ravel()
        # The source GLB uses separate, tightly packed views for each array.
        attrs = s.primitive['attributes']
        for key,data in [('POSITION',s.points),('NORMAL',s.points),('TEXCOORD_0',s.uv)]:
            acc = s.doc['accessors'][attrs[key]]
            acc.update(count=len(data),bufferView=s._append(data.astype('<f4').tobytes()))
        assert len(s.points)<65536
        idx = s.doc['accessors'][s.primitive['indices']]
        idx.update(count=s.faces.size,bufferView=s._append(s.faces.astype('<u2').tobytes()))
        return mask
