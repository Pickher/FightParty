"""Articulate the uploaded four-legged Stalker using its original recruit finishes.

Run from the repository root with python tools/art/build_stalker_rig.py.
Model and game coordinates are +X forward, +Y up; P is the +Z side.
"""
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation

from recruit_portraits.protoss_finishes import PALETTE, linear_rgba
from recruit_portraits.protoss_hulls import paint
from rigid_glb import Rig, load_surface, matrix
from viking_panels import join, loft

MODELS = Path(__file__).resolve().parents[2] / "assets/models/stalker"
FINISHES = ("gunmetal", "steel", "silver", "navy", "cobalt", "violet", "blue", "cyan", "white_glow")
GUNMETAL, STEEL, SILVER, NAVY, COBALT, VIOLET, BLUE, CYAN, WHITE = range(len(FINISHES))

# Coordinates of the two bearings in each source leg. The source is an
# asymmetric posed sculpt: use the actual bosses on each side.
LEGS = {
    "FP": (15, 16, (.095,.360,.017), (.237,.391,.156)),
    "FN": (13, 14, (.082,.358,-.122), (.220,.408,-.280)),
    "RP": (4, 1, (-.120,.355,.045), (-.276,.448,.160)),
    "RN": (5, 2, (-.099,.369,-.167), (-.266,.488,-.269)),
}


def materials():
    result = []
    for name in FINISHES:
        color, metal, rough, glow = PALETTE[name]
        linear = linear_rgba(color)
        result.append({"name": name, "pbrMetallicRoughness": {
            "baseColorFactor": linear, "metallicFactor": metal, "roughnessFactor": rough,
        }, "emissiveFactor": (np.asarray(linear[:3]) * glow).tolist()})
    return result


def align(source, target):
    before = source / np.linalg.norm(source)
    after = target / np.linalg.norm(target)
    axis = np.cross(before, after)
    length = np.linalg.norm(axis)
    if length < 1e-8:
        return np.eye(3)
    return Rotation.from_rotvec(axis / length * np.arctan2(length, before @ after)).as_matrix()


def place(tris, origin, rotation, target):
    result = tris.copy()
    result[:, :, :3] = (result[:, :, :3] - origin) @ rotation.T + target
    result[:, :, 3:] = result[:, :, 3:] @ rotation.T
    return result


def socket(hub, side, size):
    # Dark bearing surrounded by the slim machined shoulder visible when
    # the outer greave swings away from the hip casting.
    return loft(hub, [0,0,side], [
        (-size*.70, size*.83, size*.83, GUNMETAL),
        (-size*.47, size, size, NAVY),
        (size*.34, size, size, STEEL),
        (size*.52, size*.82, size*.82, COBALT),
        (size*.56, size*.56, size*.56, NAVY),
    ], 12)


def rest_leg(upper, lower, hip, knee):
    # Plant the four uploaded toe tips on one plane with a two-link solve.
    # Both castings keep their size and remain attached at the knee.
    points = lower[:, :, :3].reshape(-1, 3)
    toe = points[points[:, 1].argmin()]
    target = toe.copy()
    target[1] = 0
    upper_length = np.linalg.norm(knee-hip)
    lower_length = np.linalg.norm(toe-knee)
    for _ in range(3):
        ray = target-hip
        distance = np.linalg.norm(ray)
        axis = ray/distance
        pole = knee-hip-((knee-hip) @ axis)*axis
        along = (upper_length**2-lower_length**2+distance**2)/(2*distance)
        raised = np.sqrt(max(0,upper_length**2-along**2))
        joint = hip + along*axis + raised*pole/np.linalg.norm(pole)
        thigh = place(upper, hip, align(knee-hip, joint-hip), hip)
        shin = place(lower, knee, align(toe-knee, target-joint), joint)
        foot = shin[:, :, :3].reshape(-1, 3)
        touch = foot[foot[:,1].argmin()]
        if abs(touch[1]) < .00005:
            break
        target[1] -= touch[1]
    return thigh, shin, joint, touch


def build():
    tri, ids = load_surface(MODELS / "stalker.glb", 18)
    colors = np.asarray([FINISHES.index(f) for f in paint("stalker", tri, ids)])
    rig = Rig(materials(), "Stalker")
    rig.node("StalkerRig", None, matrix([0,0,0]))
    def part(name, parent, hub, *groups):
        frame = matrix(hub)
        rig.node(name, parent, frame)
        if groups:
            rig.mesh(name, *join(*groups), frame)

    def group(*islands):
        keep = np.isin(ids, islands)
        return tri[keep], colors[keep]

    part("Body", "StalkerRig", [-.034,.494,-.052], group(0,7))
    part("Cockpit", "Body", [-.107,.702,-.052], group(3,6,8))
    # Seat the source's forward optical point inside its bevel as a sight.
    # The shoulder-mounted side lenses remain clear of the tip in side view.
    optics, sight_coat = group(12,17)
    sight_base = np.array([.09,.551,-.048])
    sight = optics.copy()
    sight[:,:,:3] = (sight[:,:,:3] - sight_base) * .70 + sight_base
    part("Core", "Body", [.184,.543,-.048], group(9), (sight,sight_coat))
    # These hanging twin ventral vanes are visible below the torso. Tuck them
    # above the ground plane so their ends clear the walking feet.
    vanes, coat = group(10,11)
    joint = np.array([.068,.356,-.052])
    part("VentralFins", "Body", joint,
         (place(vanes,joint,Rotation.from_euler("z",16,degrees=True).as_matrix(),joint),coat))

    for key,(upper_id,lower_id,h,k) in LEGS.items():
        hip, knee = np.asarray(h),np.asarray(k)
        side = 1 if key.endswith("P") else -1
        upper, coat = group(upper_id)
        lower, greave = group(lower_id)
        thigh, shin, joint, toe = rest_leg(upper,lower,hip,knee)
        part("Hip"+key,"Body",hip,(thigh,coat),socket(hip,side,.052))
        part("Knee"+key,"Hip"+key,joint,(shin,greave),socket(joint,side,.043))
        part("Toe"+key,"Knee"+key,toe)

    # The scan has one forward lens on the central prow. Flank it with two
    # small optical disruptor housings made from the prow's own stepped shell.
    # They travel separately on their mounts during a volley.
    prow = np.array([.095,.537,-.048])
    for side,suffix in ((1,"P"),(-1,"N")):
        mount = np.array([.129,.537,-.048+side*.096])
        shell = optics.copy()
        shell[:,:,:3] = (shell[:,:,:3]-prow)*.84 + mount
        lip = np.array([.345,.531,mount[2]])
        bore = loft(lip,[1,0,0],[
            (-.023,.023,.025,NAVY),(-.006,.021,.020,SILVER),
            (.003,.019,.017,STEEL),(.0035,.015,.013,CYAN),
            (.002,.010,.008,WHITE)],12)
        part("Cannon"+suffix,"Body",mount,(shell,sight_coat),bore)
        part("Muzzle"+suffix,"Cannon"+suffix,lip+[.004,0,0])
    rig.write(MODELS/"stalker_rig.glb")


if __name__ == "__main__":
    build()
