"""Rigidly articulate the uploaded Liberator flight shell. Run with Python 3, NumPy and SciPy.

+X is the nose, +Y is up, and P is +Z. Defender markers are absolute endpoint
frames in the rig's coordinates; all sockets follow their physical casting.
"""
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation

from build_marauder_rig import mark
from hellbat_mech_joints import split_joint
from hellbat_mech_paint import _material
from rigid_glb import Rig, face_normals, load_surface, matrix, orient_axis
from viking_panels import join, loft, surfaces

DIR = Path(__file__).resolve().parents[2] / "assets/models/liberator"
X, Y, Z = np.eye(3)
ROOT = "LiberatorRig"
ARMOR, SLATE, FRAME, EDGE, CARBON, OCHRE, WHITE, GLASS, TEAL, HOT = range(10)
MATERIALS = [
    _material("Cast naval armor", (111, 137, 151), .46, .46),
    _material("Deep slate armor", (65, 88, 111), .42, .47),
    _material("Gunmetal", (51, 60, 69), .60, .47),
    _material("Brushed alloy", (153, 162, 162), .66, .37),
    _material("Carbon aperture", (29, 36, 43), .22, .63),
    _material("Ochre carrier markings", (192, 133, 64), .32, .45),
    _material("Ivory stencils", (201, 208, 197), .25, .44),
    _material("Polarized flight glazing", (27, 67, 84), .40, .23),
    _material("Blue flight glazing", (58, 141, 155), .40, .21, (.006,.040,.053)),
    _material("Ion throat", (99, 183, 212), .35, .30, (.026,.21,.32)),
]


def decal(layer, planes, swatch, upward=True):
    # Cut livery boundaries through the actual source faces. This keeps thin
    # stripes straight even on the low-poly outer shells and closes no seams.
    mask = (face_normals(layer)[:, 1] > .12) if upward else np.ones(len(layer), dtype=bool)
    mask &= layer[:, 0, 6] != CARBON
    return mark(layer, mask, planes, swatch)


def paint(piece, group, side=1):
    tri, tags = group
    x, y, z = tri[:, :, :3].mean(1).T
    outward = side*z
    normal = face_normals(tri)
    colors = np.full(len(tri), ARMOR)
    colors[normal[:, 1] < -.18] = FRAME
    colors[(y < .24) & (normal[:, 1] > -.18)] = SLATE
    if piece == "hull":
        colors[(x < -.21) & (y < .43)] = FRAME
        colors[(np.abs(z) < .052) & (x < .20) & (y < .52)] = SLATE
    elif piece == "wing":
        colors[:] = SLATE
        colors[(y > .435) & (normal[:, 1] > .16)] = ARMOR
        colors[y < .235] = FRAME
    elif piece == "engine":
        colors[:] = SLATE
        colors[(y > .34) & (normal[:, 1] > .12)] = ARMOR
        colors[(outward > .462) & (y > .20)] = FRAME
        colors[(y < .13)] = FRAME
    colors[tags < 0] = FRAME
    layer = np.concatenate((tri, np.broadcast_to(colors[:, None, None],(len(tri),3,1))),axis=2)
    if piece == "hull":
        # The upper forward deck carries two panes with a continuous dark sill.
        for s in (-1,1):
            lateral = Z*s
            for inset, swatch in ((0,GLASS),(.012,TEAL)):
                planes = [( X,.265+inset),(-X,-.562+inset),(lateral,.020+inset*.38),
                          (-lateral + .19*X,-.089+inset),(-lateral-.36*X,-.276+inset),
                          (Y,.302),(.23*X+Y,.526)]
                layer=decal(layer,planes,swatch)
            # Crossbar and scuffed registration marks on the prow.
            layer=decal(layer,[(X+.24*lateral,.422),(-X-.24*lateral,-.439),
                               (lateral,.020),(-lateral,-.123),(Y,.34)],FRAME)
            for station, thickness in ((.68,.028),(.72,.010)):
                layer=decal(layer,[(X+.30*lateral,station),(-X-.30*lateral,-station-thickness),
                                   (lateral,.074),(-lateral,-.165),(Y,.24)],WHITE)
    if piece == "wing":
        lateral = Z*side
        # Outboard boom cap with a narrow ivory separator. The center-panel
        # recess and the upper trailing fairing stay distinct at portrait scale.
        layer=decal(layer,[(lateral,.35),(-X+.48*lateral,.942)],OCHRE)
        layer=decal(layer,[(lateral,.35),(-X+.48*lateral,.923),(X-.48*lateral,-.935)],WHITE)
        layer=decal(layer,[(lateral,.260),(-lateral,-.325),(-X,.469),
                           (X+.22*lateral,-.724),(Y,.47)],SLATE)
    if piece == "engine":
        lateral=Z*side
        for k,width,swatch in ((-.215,.046,OCHRE),(-.153,.013,WHITE)):
            layer=decal(layer,[(X+.18*lateral,k+.063),(-X-.18*lateral,-k-.063-width),
                               (lateral,.282),(-lateral,-.429),(Y,.36)],swatch)
    return layer[:,:,:6], layer[:,0,6].astype(int)


def rotary_fan(center, side):
    """Open swept stator vanes inside the lateral thrust-vector housing."""
    center=np.array(center)
    axis=side*Z
    hardware=[loft(center,axis,[
        (-.042,.092,.092,FRAME),(-.005,.092,.092,EDGE),(.003,.084,.084,EDGE),
        (.005,.073,.073,FRAME),(-.012,.070,.070,CARBON)],18),
        loft(center,axis,[(-.012,.022,.022,FRAME),(.012,.023,.023,EDGE),
                         (.017,.016,.016,HOT)],14)]
    faces, coats = [], []
    for a in np.arange(9)*2*np.pi/9:
        def point(radius, angle, depth):
            return center+[radius*np.cos(angle),radius*np.sin(angle),side*depth]
        blade=[point(.016,a+.06,.006),point(.070,a+.41,-.006),
               point(.071,a+.69,-.009),point(.016,a+.38,.004)]
        if side < 0:
            blade.reverse()
        faces.extend([[blade[0],blade[1],blade[2]],[blade[0],blade[2],blade[3]]])
        coats.extend([SLATE,EDGE])
    return join(*hardware,surfaces(faces,coats))


def missile_bank(side):
    port=np.array([.197,.271,side*.369])
    body=loft(port,X,[(-.124,.083,.070,FRAME),(-.075,.081,.070,SLATE),
                       (-.012,.066,.063,ARMOR),(0,.060,.061,FRAME)],8)
    holes=[]
    for off_y, off_z, radius in ((.017,0,.025),(-.023,-.026,.015),(-.023,.026,.015)):
        holes.append(loft(port+[0,off_y,side*off_z],X,[
            (-.005,radius*1.03,radius*1.03,FRAME),(.008,radius,radius,EDGE),
            (.009,radius*.79,radius*.79,CARBON),(.003,radius*.71,radius*.71,CARBON)],12))
    return join(body,*holes),port+[.009,.017,0]


def build():
    source, ids = load_surface(DIR/"liberator_flight.glb", expected_islands=1)
    # The uploaded one-piece aircraft points down +Z. Rotate both its
    # positions and normals about world up to match the presentation actors.
    axes = np.array([[0,0,1],[0,1,0],[-1,0,0]])
    source[:,:,:3] = source[:,:,:3] @ axes.T
    source[:,:,3:] = source[:,:,3:] @ axes.T
    fore, tail = split_joint(source,ids,[-.306,0,0],X)
    nose, middle = split_joint(*fore,[.184,0,0],X)
    moving, backbone = {}, [nose]
    for name,shell,neck in (("Wing",tail,.130),("Engine",middle,.222)):
        for side,suffix in ((1,"P"),(-1,"N")):
            # The inner edges of the tail booms narrow into a V behind the
            # fuselage. Follow that V with the cuts so thin boom tips cannot
            # remain attached to the stern when the pylons swing out.
            point = [-.32,0,side*neck]
            normal = side*Z - (.41*X if name == "Wing" else 0)
            moving[name+suffix],shell=split_joint(*shell,point,normal)
        backbone.append(shell)

    rig = Rig(MATERIALS,"Liberator")
    rig.node(ROOT,None,np.eye(4))
    rig.node("Hull",ROOT,np.eye(4))
    parts=[paint("hull",join(*backbone))]
    targets={}
    def mount(name,parent,p,geo):
        frame=matrix(p)
        rig.node(name,parent,frame)
        rig.mesh(name,*geo,frame)
    for side,suffix in ((1,"P"),(-1,"N")):
        wing="Wing"+suffix
        pivot=np.array([-.345,.360,side*.154])
        # The short spar stays in both castings throughout the rearward sweep.
        parts.append(loft(pivot,side*Z,[(-.082,.076,.079,FRAME),(.035,.078,.082,SLATE),
                         (.090,.064,.068,EDGE),(.151,.057,.061,FRAME)],12))
        exhaust=np.array([-.940,.499,side*.418])
        jet=loft(exhaust,-X,[(-.083,.073,.062,FRAME),(-.018,.070,.060,SLATE),
                             (.011,.063,.055,EDGE),(.015,.057,.050,EDGE),
                             (.012,.046,.040,FRAME),(-.003,.036,.029,HOT)],16)
        mount(wing,"Hull",pivot,join(paint("wing",moving[wing],side),jet))
        rig.node("Exhaust"+suffix,wing,matrix(exhaust-.016*X,orient_axis(-X)))
        targets[wing]=matrix(pivot+[.014,.012,side*.025],
                             Rotation.from_euler("y",side*41,degrees=True).as_matrix())
        engine="Engine"+suffix
        pivot=np.array([-.076,.326,side*.225])
        parts.append(loft(pivot,side*Z,[(-.052,.084,.074,FRAME),(.021,.089,.080,SLATE),
                         (.061,.073,.068,EDGE),(.116,.066,.06,FRAME)],12))
        bank,missile=missile_bank(side)
        fan_center=np.array([-.091,.319,side*.487])
        turbine=rotary_fan(fan_center,side)
        # The inboard bearing becomes the top face of the pod when vectored.
        # Retain a full concentric race around the fixed hull trunnion.
        race=loft(pivot-side*.004*Z,-side*Z,[
            (-.014,.151,.175,SLATE),(.005,.149,.174,EDGE),
            (.010,.132,.156,FRAME),(.008,.118,.141,ARMOR),
            (.014,.101,.122,EDGE),(.015,.089,.094,FRAME),
            (.002,.079,.085,CARBON)],20)
        mount(engine,"Hull",pivot,join(paint("engine",moving[engine],side),race,turbine,bank))
        rig.node("Missile"+suffix,engine,matrix(missile))
        rig.node("HoverJet"+suffix,engine,matrix(fan_center+side*.020*Z,orient_axis(side*Z)))
        targets[engine]=matrix(pivot+[0,.012,side*.058],
                               Rotation.from_euler("x",side*54,degrees=True).as_matrix())

    rig.mesh("Hull",*join(*parts),np.eye(4))
    # The gimballed ventral cannon stays nested beneath the forward keel.
    # The visible articulated sleeve remains connected while the bore telescopes.
    yaw=np.array([.274,.135,0])
    pitch=np.array([.300,.119,0])
    slide=np.array([.413,.119,0])
    muzzle=np.array([.832,.119,0])
    saddle=loft(yaw,Z,[(-.109,.103,.057,FRAME),(-.079,.106,.061,SLATE),
                         (.079,.106,.061,SLATE),(.109,.097,.054,EDGE)],12)
    mount("CannonYaw","Hull",yaw,saddle)
    jacket=loft(pitch,X,[(-.075,.058,.074,FRAME),(-.009,.075,.083,SLATE),
                         (.135,.069,.076,ARMOR),(.177,.056,.058,FRAME),
                         (.229,.051,.052,EDGE)],10)
    mount("CannonPitch","CannonYaw",pitch,jacket)
    tube=loft(slide,X,[(-.225,.042,.045,FRAME),(.028,.045,.047,EDGE),(.066,.051,.055,SLATE),
                       (.212,.048,.052,ARMOR),(.238,.035,.037,EDGE),
                       (.326,.034,.036,FRAME),(.344,.052,.049,OCHRE),
                       (.400,.051,.048,FRAME),(.419,.046,.045,EDGE),
                       (.420,.032,.032,CARBON),(.410,.027,.027,CARBON)],12)
    mount("CannonSlide","CannonPitch",slide,tube)
    rig.node("CannonMuzzle","CannonSlide",matrix(muzzle))
    tilt=Rotation.from_euler("z",-21,degrees=True).as_matrix()
    targets["CannonPitch"]=matrix(pitch+[0,-.025,0],tilt)
    targets["CannonSlide"]=matrix(targets["CannonPitch"][:3,3]+tilt@(slide-pitch+.295*X),tilt)
    for name,frame in targets.items():
        rig.node("Defender"+name,ROOT,frame)
    rig.write(DIR/"liberator_rig.glb")


if __name__ == "__main__":
    build()
