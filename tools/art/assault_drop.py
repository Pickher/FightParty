"""In-place feet-first drop for the expedition trooper. Contact is frame 48.
The caller moves the actor through space until the leading boot touches down.
"""
from math import cos, sin
import numpy as np
from scipy.interpolate import PchipInterpolator
from assault_pace import SOLE

# Leading leg opens first, weight transfers to the rear leg. The chest follows
# the hips a few frames later. Clamp both boots to their own contact points.
# seconds, pelvis x/y/z, chest pitch, gaze pitch, weapon height, muzzle elevation
KEYS = np.array([
    [-.80, -.005,.831,.000, -.340,-.350,.100, .078],
    [-.55, -.038,.783,.020, -.277,-.281,.152, .174],
    [-.32, -.064,.826,.010, -.164,-.206,.132, .135],
    [-.14, -.096,.939,-.010,-.089,-.144,.106, .020],
    [-.044,-.135,.978,-.032,-.131,-.098,.107,-.043],
    [0.,   -.106,.935,-.043,-.197,-.092,.120,-.040],
    [.050, -.029,.711,-.047,-.393,-.119,.155, .043],
    [.132, -.046,.565,-.022,-.676,-.255,.182, .122],
    [.174, -.067,.584,.002, -.739,-.293,.167, .064],
    [.267, -.098,.692,.024, -.539,-.112,.143,-.092],
    [.432, -.037,.920,.011, -.171, .031,.168, .010],
    [.556, -.019,.964,.000, -.084, .019,.153, .031],
    [.716, -.009,.943,-.006,-.133,-.021,.121,-.090],
    [.80,  -.009,.946,-.006,-.130,-.021,.120,-.088],
])
CURVE = PchipInterpolator(KEYS[:,0],KEYS[:,1:])


def drop(rig, phase):
    s, rot, rest = rig.smooth, rig.rot, rig.S
    t = 1.6 * phase - .80
    x,y,z,pitch,look,grip,barrel = CURVE(t)
    catch = s(-.09,.155,t)*(1.-s(.19,.49,t))
    open_up = s(.175,.54,t)
    hip = rot(.032*catch,-.09-.07*catch,-.16*catch)
    chest = rot(.056*catch,-.21-.10*open_up,pitch)
    head = rot(-.058*catch,-.047*catch,look)
    hips = np.array([x,y,z])
    trunk = hips + hip @ (rest['Chest'] - rest['Hips'])
    neck = trunk + chest @ (rest['Head'] - rest['Chest'])
    # Keep the rifle high over the flexed knee, then swing the muzzle on target.
    weapon = trunk + np.array([.285+.055*catch,grip,.072+.047*catch])
    gun = rot(y=1.09-.65*open_up-.12*catch) @ rot(-.086-.18*catch,0.,barrel)
    result = {'Root':(np.zeros(3),rig.I), 'Hips':(hips,hip), 'Chest':(trunk,chest),
              'Head':(neck,head), 'Carbine':(weapon,gun)}
    for tag, side in [('L',-1),('R',1)]:
        lead = tag=='L'
        spread = s(-.53, -.07 if lead else .026, t)
        bend = 1.-s(-.282,.0 if lead else .033,t)
        pitch = (-.165 if lead else -.52)*bend
        h = np.max(-SOLE[:,0]*sin(pitch)-SOLE[:,1]*cos(pitch))
        fx = (.167 if lead else -.216) + (-.124 if lead else .147)*(1.-spread)
        # A slight rotation outwards prevents the rear knee crossing the front leg.
        foot = np.array([fx,h+(.025 if lead else .21)*bend,(.143+.082*spread)*side])
        rig.reach(result,['Thigh'+tag,'Shin'+tag,'Boot'+tag],foot,
                  np.array([1.,.0,(.196+.241*catch)*side]),rot(y=-.116*side)@rot(z=pitch))
        wrist, hand = ((np.array([-.088, 0., .04]), rig.I) if side>0 else
                       (np.array([.24, -.047, -.078]), rig.frame(rig.Z,rig.X)))
        rig.reach(result,['Upper'+tag,'Fore'+tag,'Hand'+tag],weapon+gun@wrist,
                  np.array([-.36,-1.,side*(.30+.66*catch)]),gun@hand@rig.FINGERS[tag].T)
    return result
