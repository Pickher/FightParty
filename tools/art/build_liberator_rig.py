"""Fit the uploaded Liberator scans to a reversible rigid rig. Run with Python 3, NumPy and SciPy.

+X is the nose, +Y is up, and P is +Z. Defender markers are absolute endpoint
frames in the rig's coordinates; all sockets follow their physical casting.
"""
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation

from liberator_forms import DEPLOY_HEIGHT, FlightClearance, castings, read_scan, return_lips, texture_coordinates
from liberator_livery import cut_lip_uv, install_livery
from hellbat_mech_paint import _material
from rigid_glb import Rig, matrix, orient_axis
from viking_panels import join, loft
from liberator_mechanism import build_hinges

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


def write_shell(rig, name, group, donor, uv, rest, deployed, envelope):
    """Keep the uploaded skin on each rigid casting, including newly cut return faces."""
    triangles, tags = group
    primitives = []
    exterior = tags >= 0
    for is_lip, surface in ((False, triangles[exterior]), (True, return_lips(triangles, tags))):
        if not len(surface):
            continue
        original_surface = surface
        # The gun travels on its own clear rail. Keep the uploaded bore and
        # breech dimensions while the outer armour clears the stowed envelope.
        strength = .08 if name in ("CannonPitch", "CannonSlide") else .84
        surface = envelope.sculpt(surface, rest, deployed, strength)
        points = (surface[:, :, :3] - deployed[:3, 3]) @ deployed[:3, :3]
        normals = surface[:, :, 3:6] @ deployed[:3, :3]
        if is_lip:
            uvs = cut_lip_uv(points, normals)
        else:
            uvs = texture_coordinates(original_surface, tags[exterior], donor, uv)
        stream = np.concatenate((points, normals, uvs), axis=2)
        vertices, indices = np.unique(stream.reshape(-1, 8).astype("<f4"), axis=0, return_inverse=True)
        attrs = {"POSITION": rig.accessor(vertices[:, :3], "VEC3", 5126, 34962, True),
                 "NORMAL": rig.accessor(vertices[:, 3:6], "VEC3", 5126, 34962),
                 "TEXCOORD_0": rig.accessor(vertices[:, 6:8], "VEC2", 5126, 34962)}
        primitives.append({"attributes": attrs, "material": 2 if is_lip else 1,
                           "indices": rig.accessor(indices.ravel().astype("<u2"), "SCALAR", 5123, 34963)})
    node = rig.node(name+"Shell", name, rest)
    rig.nodes[node]["mesh"] = len(rig.meshes)
    rig.meshes.append({"name": name+"Shell", "primitives": primitives})


def build():
    flight, _, _, _ = read_scan(DIR / "liberator_flight.glb", 0)
    donor, uv, doc, blob = read_scan(DIR / "liberator_deployed.glb", DEPLOY_HEIGHT)
    cast = castings(donor)
    envelope = FlightClearance(flight)
    rig = Rig(MATERIALS, "Liberator")
    rig.node(ROOT, None, np.eye(4))
    all_flight = flight[:, :, :3].reshape(-1, 3)
    rig.node("FlightMin", ROOT, matrix(all_flight.min(0)))
    rig.node("FlightMax", ROOT, matrix(all_flight.max(0)))
    rig.node("Hull", ROOT, np.eye(4))
    write_shell(rig, "Hull", cast["Hull"], donor, uv, np.eye(4), np.eye(4), envelope)
    rig.node("CannonYaw", "Hull", matrix([-.20, .23, 0]))
    poses = build_hinges(rig, flight)
    for name, (rest, deployed) in poses.items():
        if name in cast:
            write_shell(rig, name, cast[name], donor, uv, rest, deployed, envelope)
        rig.node("Defender"+name, ROOT, deployed)
    for side, suffix in ((1, "P"), (-1, "N")):
        engine = "Engine"+suffix
        cruise, _ = poses[engine]
        bank, muzzle = missile_bank(side)
        rail = "Launcher"+suffix
        rig.node(rail, engine, cruise)
        rig.mesh(rail, *bank, cruise)
        rig.node("Missile"+suffix, engine, matrix(muzzle))

        # The same physical aperture exhausts aft in cruise and down in a hover.
        cruise, hover = poses["Nozzle"+suffix]
        mouth = matrix([-.565, -.09, side*.790], Rotation.from_euler("z", -90, degrees=True).as_matrix())
        for prefix in ("Exhaust", "HoverJet"):
            rig.node(prefix+suffix, "Nozzle"+suffix, cruise @ np.linalg.inv(hover) @ mouth)

    rest, deployed = poses["CannonSlide"]
    for name, z in (("CannonMuzzle", 0), ("CannonMuzzleP", .09), ("CannonMuzzleN", -.09)):
        mouth = matrix([.888, .105-DEPLOY_HEIGHT, z], deployed[:3, :3])
        rig.node(name, "CannonSlide", rest @ np.linalg.inv(deployed) @ mouth)

    rig.write(DIR / "liberator_rig.glb",
              finish_document=lambda output, put: install_livery(output, doc, blob, put))


if __name__ == "__main__":
    build()
