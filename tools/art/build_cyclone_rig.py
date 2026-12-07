"""Articulate the uploaded Cyclone scan; run with Python, NumPy and SciPy."""
from pathlib import Path

import numpy as np

from build_marauder_rig import divide, mark
from hellbat_mech_paint import _material
from paint_terran_units import write_textured_rig
from rigid_glb import Rig, face_normals, load_surface, matrix, orient_axis
from viking_panels import join, loft

DIR = Path(__file__).resolve().parents[2] / "assets/models/cyclone"
X, Y, Z = np.eye(3)
ARMOR, SHADOW, FRAME, CARBON, STEEL, STRIPE, RED, GLASS, AMBER = range(9)
MATERIALS = [
    _material("Storm blue enamel", (96, 126, 148), .42, .44),
    _material("Navy armor", (57, 81, 99), .44, .51),
    _material("Transmission casting", (64, 73, 79), .57, .60),
    _material("Tread rubber and dark bores", (37, 42, 46), .17, .75),
    _material("Exposed steel", (149, 156, 157), .65, .41),
    _material("Ivory service stripe", (199, 191, 161), .29, .49),
    _material("Red oxide cassette band", (167, 79, 55), .36, .44),
    _material("Smoked targeting glass", (42, 108, 135), .45, .23, (.017, .062, .093)),
    _material("Amber running lamp", (224, 168, 89), .24, .27, (.24, .09, .012))
]

# Measured profiles of the two different bogie cases, through the center of
# each exposed belt. Each ordered loop runs forward across the upper return.
TRACKS = {
    "Front": [(.16,.41),(.18,.59),(.32,.728),(.44,.69),(.55,.673),(.68,.657),
              (.81,.555),(.91,.445),(.947,.314),(.934,.154),(.903,.080),
              (.776,.031),(.52,.022),(.388,.04),(.285,.105),(.218,.23)],
    "Rear": [(-.923,.23),(-.923,.50),(-.916,.637),(-.828,.693),(-.745,.726),
             (-.646,.751),(-.547,.761),(-.465,.765),(-.416,.70),(-.391,.48),
             (-.43,.279),(-.476,.168),(-.548,.089),(-.665,.049),(-.801,.058),(-.897,.087)]
}


def axial_rings(origin, axis, stations, sides=20):
    """Loft two near-horizontal caps without a singular frame on the Y axis."""
    if abs(axis[1]) < .99:
        return loft(origin, axis, stations, sides)
    # Generate around +X first and rotate that axis into +Y.
    tri, paint = loft(np.zeros(3), X, stations, sides)
    for offset in (0, 3):
        vec = tri[:, :, offset:offset + 3].copy()
        tri[:, :, offset:offset + 3] = vec[:, :, [1, 0, 2]] * [-1, 1, 1]
    tri[:, :, :3] += origin
    return tri, paint


def painted_surface(tri):
    x, y, z = tri[:, :, :3].mean(1).T
    nx, ny, nz = face_normals(tri).T
    side = np.abs(z)
    tags = np.full(len(tri), SHADOW)
    lower = y < .777
    tags[lower & ((y < .43) | (side < .25))] = FRAME
    tags[lower & (side > .27) & ((y < .15) | ((np.abs(nx) > .70) & (y < .55)))] = CARBON
    tags[lower & (y > .30) & (ny > .31)] = ARMOR
    tags[lower & (ny > .44) & (x > .13) & (side < .22)] = SHADOW
    pod = ~lower & (side > .20)
    tags[pod] = ARMOR
    tags[pod & (ny < -.30)] = FRAME
    tags[pod & (np.abs(nz) > .82)] = SHADOW
    tags[pod & (nx < -.65)] = FRAME
    # Front faces have two columns of real, deeply bored launch cells on
    # each cassette; darken the recessed metal while picking out the rim.
    face = pod & (nx > .12) & (x > -.09) & (side < .55) & (y < 1.30)
    aperture = x < .111 - .37 * (y - .9)
    tags[face & aperture] = CARBON
    tags[face & ~aperture & (ny < .47)] = STEEL
    bridge = ~lower & (side <= .20)
    tags[bridge] = FRAME
    tags[bridge & (ny > .50)] = ARMOR
    tags[bridge & (x > .19) & (y > .99)] = GLASS
    tags[(y > 1.44)] = STEEL
    colors = np.broadcast_to(tags[:, None, None], (len(tri), 3, 1))
    mesh = np.concatenate([tri, colors], axis=2)
    # Cut the enamel stripe across existing facets, including the chamfer.
    for start, end, swatch in [(-.46, -.338, RED), (-.316, -.289, STRIPE)]:
        c = mesh[:, :, :3].mean(1)
        mask = ((np.abs(c[:,2]) > .21) & (c[:,1] > .90)) | ((c[:,1] < .76) & (np.abs(c[:,2]) > .46))
        mesh = mark(mesh, mask, [(X, start), (-X,-end)], swatch)
    return mesh


def add_mesh(rig, name, frame, shell, extras=()):
    # The common plane-splitter tags the freshly capped return faces -1.
    tags = shell[:,0,6].astype(int)
    groups = [(shell[:, :, :6], np.where(tags < 0, FRAME, tags))]
    rig.mesh(name, *join(*groups, *extras), frame)


def add_bogie(rig, tag, side):
    name = "CycloneTrack" + tag + ("P" if side == 1 else "N")
    z = side * .405
    profile = np.array([[x, y, z] for x, y in TRACKS[tag]])
    frame = matrix(profile.mean(0))
    rig.node(name, "Hull", frame)
    # The shared instanced-tread renderer expects the width marker relative to the bank.
    rig.node(name + "TrackWidth", name, matrix(frame[:3,3] + .205 * Z))
    for i, point in enumerate(profile):
        rig.node(name + "Path%02d" % i, name, matrix(point))

    # The large end roller is partly covered by the original side armor.
    front = tag == "Front"
    center = np.array([.70 if front else -.65, .28 if front else .245, side*(.653 if front else .510)])
    axle = Z * side
    hub = axial_rings(center, axle, [
        (-.026,.122,.122,FRAME), (.011,.123,.123,FRAME), (.021,.109,.109,STEEL),
        (.022,.087,.087,SHADOW), (.034,.058,.058,FRAME), (.039,.047,.047,STEEL)],20)
    # An irregular service cap and the four bolt heads show actual rotation.
    cap = center + axle * .038
    pins = [axial_rings(cap + [.080*np.cos(a), .080*np.sin(a), 0], axle,
                        [(-.020,.010,.010,FRAME),(-.010,.010,.010,STEEL)],6)
            for a in np.arange(4) * np.pi/2]
    marker = axial_rings(cap + [.039,.01,0], axle,
                         [(-.006,.015,.012,STRIPE),(.005,.014,.012,STRIPE)],7)
    wheel = "Hub" + tag + ("P" if side == 1 else "N")
    rig.node(wheel, "Hull", matrix(center))
    rig.mesh(wheel, *join(hub, marker, *pins), matrix(center))


def build():
    tri, _ = load_surface(DIR / "cyclone.glb", 3)
    # The uploaded model's nose is +Z. Rotate around UP to match battlefield actors.
    for k in (0, 3):
        source = tri[:, :, k:k+3].copy()
        tri[:, :, k:k+3] = source[:, :, [2,1,0]] * [1,1,-1]
    top, hull = divide(painted_surface(tri), Y, .777)
    # The turret bridge and the two inward-canted launch cassettes articulate independently.
    # Follow their angled seams so the front aperture plates stay intact.
    pods = {}
    for side in (1, -1):
        pods[side], top = divide(top, [0,.30,side], .518)
    rig = Rig(MATERIALS, "Cyclone")
    rig.node("CycloneRig", None, np.eye(4))
    rig.node("Hull", "CycloneRig", np.eye(4))
    yaw = np.array([-.085,.777,0])
    ring = axial_rings(yaw, Y, [(-.077,.31,.31,FRAME),(-.014,.32,.32,CARBON),
                                  (.014,.304,.304,STEEL),(.044,.24,.24,FRAME)],32)
    add_mesh(rig, "Hull", np.eye(4), hull, [ring])
    rig.node("Turret", "Hull", matrix(yaw))
    add_mesh(rig, "Turret", matrix(yaw), top)
    for side, suffix in [(1,"P"),(-1,"N")]:
        for tag in TRACKS:
            add_bogie(rig, tag, side)
        pod = "Pod" + suffix
        frame = matrix([-.245,1.02,side*.366])
        rig.node(pod, "Turret", frame)
        trunnion = axial_rings(frame[:3,3]+[0,0,-side*.11], side*Z,
                               [(-.063,.113,.113,FRAME),(.030,.12,.12,STEEL),(.057,.11,.11,FRAME)],16)
        add_mesh(rig, pod, frame, pods[side], [trunnion])
        # Mouth positions were measured on the rims of two separate rows.
        rapid = [.114,.884,side*.405]
        typhoon = [.067,1.15,side*.368]
        rig.node("Rapid"+suffix, pod, matrix(rapid, orient_axis([1,.27,0])))
        rig.node("Typhoon"+suffix, pod, matrix(typhoon, orient_axis([1,.35,0])))
    write_textured_rig(rig, DIR / "cyclone_rig.glb", "cyclone")


if __name__ == "__main__":
    build()
