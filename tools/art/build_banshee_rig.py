"""Articulate the uploaded Banshee gunship. Run with Python 3, NumPy and SciPy.

The undivided scan already contains open ducts, blades, hub caps and four rocket wells
on each pack. +Z in the scan becomes the game's +X nose; starboard is called P (+Z).
"""
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation

from build_marauder_rig import divide, mark
from hellbat_mech_joints import split_joint
from hellbat_mech_paint import _material
from paint_terran_units import write_textured_rig
from rigid_glb import Rig, face_normals, load_surface, matrix
from viking_panels import join, loft, surfaces

DIR = Path(__file__).resolve().parents[2] / "assets/models/banshee"
X, Y, Z = np.eye(3)
ARMOR, NAVY, FRAME, EDGE, BORE, STRIPE, IVORY, GLASS, BLUE = range(9)
MATERIALS = [
    _material("Storm blue ceramic", (89, 111, 137), .44, .44),
    _material("Ink blue nacelles", (53, 68, 88), .46, .49),
    _material("Turbine gunmetal", (60, 67, 72), .61, .49),
    _material("Brushed alloy", (153, 165, 168), .67, .38),
    _material("Launch well liner", (24, 32, 38), .19, .64),
    _material("Squadron ochre", (201, 138, 63), .34, .44),
    _material("Warm identification paint", (205, 212, 206), .32, .43),
    _material("Canopy sill", (26, 51, 66), .41, .24),
    _material("Polarized blue-green glass", (51, 132, 150), .46, .20, (.005,.033,.046)),
]


def mark_paint(layer, region, color):
    exposed = (face_normals(layer)[:, 1] > .14) & (layer[:, 0, 6] != BORE)
    for normal, threshold in region:
        exposed &= np.max(layer[:,:,:3] @ normal, axis=1) >= threshold
    if not np.any(exposed):
        return layer
    return mark(layer, exposed, region, color)


def livery(group, piece, side=1):
    tri, ids = group
    x, y, z = tri[:,:,:3].mean(1).T
    norm = face_normals(tri)
    lateral = side * Z
    colors = np.full(len(tri), ARMOR, dtype=int)
    colors[y < .22] = NAVY
    colors[norm[:,1] < -.35] = FRAME
    if piece == "duct":
        radius = np.hypot(x+.060, z-side*.398)
        colors[(radius < .177) & (y < .30)] = FRAME
        colors[(side*z > .57) & (norm[:,1] < .35)] = NAVY
    elif piece == "rotor":
        radius = np.hypot(x+.060, z-side*.398)
        colors[:] = FRAME
        colors[(radius > .05) & (norm[:,1] > .25)] = EDGE
        colors[radius < .057] = NAVY
        colors[(radius < .035) & (norm[:,1] > .28)] = EDGE
    elif piece == "launcher":
        colors[:] = NAVY
        colors[norm[:,1] > .35] = ARMOR
        colors[(x > .585) & (norm[:,0] > .15)] = EDGE
        colors[(x > .59) & (x < .642) & (abs(y-.132) < .068)
               & (abs(side*z-.222) < .067)] = BORE
        colors[(x > .641) & (x < .655) & (abs(y-.132) < .068)
               & (abs(side*z-.222) < .067)] = FRAME
    colors[ids == -1] = FRAME
    layer = np.concatenate((tri,np.broadcast_to(colors[:,None,None],(len(tri),3,1))),axis=2)
    if piece == "hull":
        for s in (1,-1):
            lat = s*Z
            # Two tapered panes follow the existing raised rim on the long canopy.
            panes = [(X,.402),(-X,-.804),(lat,.010),
                     (-lat+.40*X,.061),(-lat-.17*X,-.174),(Y,.259)]
            layer = mark_paint(layer,panes,GLASS)
            for lo,hi in ((.426,.628),(.645,.778)):
                window = [(X+.13*lat,lo),(-X-.13*lat,-hi),(lat,.021),
                          (-lat+.40*X,.076),(-lat-.17*X,-.160),(Y,.274)]
                layer = mark_paint(layer,window,BLUE)
            for station,width,coat in ((-.728,.040,STRIPE),(-.679,.011,IVORY)):
                layer=mark_paint(layer,[(X-.32*lat,station),(-X+.32*lat,-station-width),
                                        (lat,.13),(Y,.07)],coat)
    elif piece == "duct":
        # Continue the diagonal squadron stripe over each stationary cowl.
        for station,width,coat in ((.017,.037,STRIPE),(.064,.010,IVORY)):
            layer=mark_paint(layer,[(X-.27*lateral,station-.165),(-X+.27*lateral,-station+.165-width),
                                    (lateral,.53)],coat)
    elif piece == "launcher":
        layer=mark_paint(layer,[(X+.46*lateral,.42),(-X-.46*lateral,-.46),(Y,.20)],STRIPE)
    return layer[:,:,:6],layer[:,0,6].astype(int)


def free_rotor(duct, center, basis):
    """Cut the actual fan off the inner shroud in its inclined bearing plane.

    Use an inscribed 20-sided aperture. The fixed bearing liner covers the
    exposed blade ends while the reconstructed fan can turn through a full circle.
    """
    tri,tags=duct
    stream=np.concatenate((tri,np.broadcast_to(tags[:,None,None],(len(tri),3,1))),axis=2)
    radius=.140
    planar=((tri[:,:,:3]-center)@basis)[:,:,[0,2]]
    # Keep faces outside the aperture intact, even when their supporting plane
    # would intersect an extended edge of the clipping polygon.
    separation=np.maximum(0.,np.maximum(planar.min(1),-planar.max(1)))
    near=np.linalg.norm(separation,axis=1) <= radius/np.cos(np.pi/20)
    inner=stream[near]
    outside=[stream[~near]]
    for theta in np.arange(20)*2*np.pi/20:
        normal=basis@np.array([np.cos(theta),0,np.sin(theta)])
        trimmed,inner=divide(inner,normal,float(center@normal+radius),close=False)
        outside.append(trimmed)
    rem=np.concatenate(outside)
    def group(stream): return stream[:,:,:6],stream[:,0,6].astype(int)
    return group(inner),group(rem)


def bearing_liner(center, basis):
    # This is an annular thin-walled shell. An open center leaves the scanned
    # blades visible from below even while the two ducts bank independently.
    profile=[(.018,.154,ARMOR),(.023,.148,EDGE),(.021,.139,FRAME),
             (.012,.136,FRAME),(-.054,.136,FRAME),(-.063,.141,EDGE),(-.060,.154,NAVY)]
    sections=[]
    for height,radius,color in profile:
        ang=np.arange(32)*2*np.pi/32
        points=np.stack((np.cos(ang)*radius,np.full(32,height),np.sin(ang)*radius),axis=1)
        sections.append((center+points@basis.T,color))
    faces,ids=[],[]
    for (a,color),(b,_) in zip(sections,sections[1:]):
        for i in range(32):
            j=(i+1)%32
            faces += [(a[i],b[j],a[j]),(a[i],b[i],b[j])]
            ids += [color,color]
    return surfaces(faces,ids)


def build():
    tri,tag=load_surface(DIR/"banshee.glb",expected_islands=1)
    axes=np.array([[0,0,1],[0,1,0],[-1,0,0]])
    tri[:,:,:3]=tri[:,:,:3]@axes.T
    tri[:,:,3:]=tri[:,:,3:]@axes.T
    rig=Rig(MATERIALS,"Banshee")
    rig.node("BansheeRig",None,np.eye(4))
    rig.node("Hull","BansheeRig",np.eye(4))
    def mount(name,parent,frame,geometry):
        rig.node(name,parent,frame)
        rig.mesh(name,*geometry,frame)
    front,aft=split_joint(tri,tag,[-.317,0,0],X)
    # At the duct/pod seam the leading shroud tapers inboard.
    nose,mid=split_joint(*front,[.166,0,0],X)
    body=[livery(aft,"hull")]
    for side,suffix in ((1,"P"),(-1,"N")):
        sign=side*Z
        duct,mid=split_joint(*mid,[0,0,side*.149],sign-.18*X)
        # The two scan hubs differ laterally by 0.0008. Respect this rather
        # than averaging their origins, particularly at low rotor speeds.
        center=np.array([-.060,.270,.400 if side==1 else -.4008])
        basis=Rotation.from_euler("x",side*16.5,degrees=True).as_matrix()
        rotor,cowl=free_rotor(duct,center,basis)
        pivot=np.array([-.060,.337,side*.156])
        body.append(loft(pivot,sign,[(-.059,.045,.054,FRAME),(.02,.051,.058,NAVY),
                                     (.043,.044,.049,EDGE),(.080,.039,.044,FRAME)],14))
        mount("Duct"+suffix,"Hull",matrix(pivot),
              join(livery(cowl,"duct",side),bearing_liner(center,basis)))
        mount("Rotor"+suffix,"Duct"+suffix,matrix(center,basis),livery(rotor,"rotor",side))

        pod,nose=split_joint(*nose,[0,.197,side*.137],sign-.48*Y)
        anchor=np.array([.292,.192,side*.195])
        mount("Launcher"+suffix,"Hull",matrix(anchor),livery(pod,"launcher",side))
        # Place ignition at the rim of the visible upper rocket well. Its
        # dark center is recessed about 0.04 units behind the pack's face.
        muzzle=np.array([.653,.156,side*.222])
        rig.node("Muzzle"+suffix,"Launcher"+suffix,matrix(muzzle))
    body.extend((livery(mid,"hull"),livery(nose,"hull")))
    rig.mesh("Hull",*join(*body),np.eye(4))
    write_textured_rig(rig, DIR / "banshee_rig.glb", "banshee")


if __name__ == "__main__":
    build()
