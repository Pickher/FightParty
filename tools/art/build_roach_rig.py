"""Rig the six walking limbs, dorsal sabres, foregut and jaw of roach.glb."""
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

from swarm_skin import build


# The scan has a forward left middle foot and a right rear leg folded
# inward. Keep separate bind poses so both sides can reach a neutral stance.
LEGS = [
    ("LFore", (-.297,-.213,.283), (-.451,-.203,.604), (-.623,-.688,.842)),
    ("RFore", ( .297,-.213,.283), ( .433,-.209,.623), ( .485,-.691,.933)),
    ("LMid", (-.285,-.192,-.051), (-.554,-.202,.044), (-.780,-.722,.234)),
    ("RMid", ( .285,-.192,-.051), ( .553,-.197,-.028), ( .759,-.759,.0)),
    ("LHind", (-.272,-.184,-.318), (-.480,-.187,-.571), (-.544,-.689,-.951)),
    ("RHind", ( .272,-.184,-.318), ( .555,-.190,-.525), ( .240,-.647,-.518)),
]


def ramp(a, b, x):
    t = np.clip((x-a)/(b-a), 0., 1.)
    return t*t*(3.-2.*t)


def bind(rig, xyz):
    # Weld UV islands for the weight solve only. The result retains the
    # original texture seams. Isolate each leg by connectivity below the hips.
    points, inverse = np.unique(np.round(xyz, 4), axis=0, return_inverse=True)
    inverse = inverse.reshape(-1)
    faces = inverse[rig.triangles]
    a, b = faces.ravel(), np.roll(faces, 1, axis=1).ravel()
    x, y, z = points.T
    limbs = ((abs(x) > .336) & (y < .089)) | ((abs(x) > .195) & (y < -.432))
    keep = limbs[a] & limbs[b]
    links = coo_matrix((np.ones(keep.sum()), (a[keep], b[keep])), shape=(len(x),)*2)
    _, labels = connected_components(links, directed=False)
    seeds = [np.argmin(np.linalg.norm(points - toe, axis=1)) for _, _, _, toe in LEGS]
    if len(set(labels[seeds])) != 6 or np.bincount(labels)[labels[seeds]].min() < 100:
        raise ValueError("Recalibrate the six leg sockets for this roach mesh")
    body = np.ones_like(x)
    joints = {}
    for seed, (name, hip, knee, _) in zip(seeds, LEGS):
        w = (labels == labels[seed])*ramp(.285, .43, abs(x)+np.maximum(-y-.31,0.))
        body -= w
        # The spurs over the elbows move with the tibia.
        bend = ramp(-.108,.026,(points-knee) @ np.subtract(knee,hip)/np.linalg.norm(np.subtract(knee,hip))-.42*(y-knee[1]))
        joints[name+"Hip"] = ("Thorax", hip, w*(1-bend))
        joints[name+"Knee"] = (name+"Hip", knee, w*bend)
    for side, sign in (("L",-1), ("R",1)):
        blade = ramp(.224,.31,x*sign)*ramp(.141,.363,y)*ramp(-.12,.048,z+.47*(y-.237))*body
        body -= blade
        joints[side+"Blade"] = ("Thorax", (.385*sign,.119,.143), blade)
    head = ramp(.235,.476,z+.17*(.048-y))*ramp(.414,.248,abs(x))*body
    abdomen = ramp(-.221,-.602,z-.21*y)*body
    body -= head+abdomen
    lower = head*ramp(-.241,-.283,y)*ramp(.324,.543,z)
    joints["Abdomen"] = ("Thorax", (0.,-.092,-.273), abdomen)
    joints["Head"] = ("Thorax", (0.,-.168,.283), head-lower)
    joints["Jaw"] = ("Head", (.016,-.261,.472), lower)

    degree = np.maximum(np.bincount(a, minlength=len(x)), 1)
    for name, (parent, pivot, weight) in {"Thorax": (None, (0.,-.143,-.005), body), **joints}.items():
        for _ in range(2):
            weight = .59*weight+.41*np.bincount(a,weight[b],minlength=len(x))/degree
        rig.bone(name,parent,pivot,weight[inverse])


def plates(centers):
    # Separate the crest, sabres and limbs from the heavier shell plates.
    x,y,z = centers.T
    band = np.digitize(z+.22*y,[-.473,-.086,.274,.578])
    legs = ((abs(x) > .325) & (y < .074)) | ((abs(x) > .215) & (y < -.487))
    blade = (abs(x) > .282) & (y > .223) & (z+.49*y > .12)
    piece = np.where(legs, 5+np.digitize(z,[-.294,.22]), np.where(blade,8,band))
    return 2*piece+(x>0.)


if __name__ == "__main__":
    build("roach", bind, plates)
