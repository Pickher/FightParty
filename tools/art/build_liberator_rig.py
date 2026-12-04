"""Fit the uploaded Liberator scans to a reversible rigid rig. Run with Python 3, NumPy and SciPy.

+X is the nose, +Y is up, and P is +Z. Defender markers are absolute endpoint
frames in the rig's coordinates; all sockets follow their physical casting.
"""
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation

from liberator_forms import (DEPLOY_HEIGHT, averaged_normals, match_plates, read_scan,
                             segment_deployed, segment_flight, texture_coordinates)
from liberator_livery import install_livery
from hellbat_mech_paint import _material
from rigid_glb import Rig, matrix, orient_axis
from viking_panels import join, loft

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


def write_piece(rig, name, triangles, tags, original, uv, rest, deployed, flight):
    # Coordinates in the two local frames (the joint matrices carry the large
    # rigid motion). At the defender endpoint geometry is the actual donor surface.
    points = (triangles[:, :, :3] - deployed[:3, 3]) @ deployed[:3, :3]
    normals = triangles[:, :, 3:6] @ deployed[:3, :3]
    if flight is not None:
        flight_xyz = (flight[:, :, :3] - rest[:3, 3]) @ rest[:3, :3]
        stowed = match_plates(points, flight_xyz)
    else:
        # The paired muzzle stays rigid. Only the carriage's overlapping
        # armored bellows collapse into the central bay in cruise.
        compression = (.92, .61, .78) if name == "CannonPitch" else (1., .92, 1.)
        stowed = points * compression
    stow_normals = averaged_normals(stowed, normals)
    primitives = []
    for is_cap in (False, True):
        keep = (tags < 0) == is_cap
        if not keep.any():
            continue
        if is_cap:
            uvs = np.broadcast_to([(FRAME + .5) / len(MATERIALS), .5], (keep.sum(), 3, 2))
        else:
            uvs = texture_coordinates(triangles[keep], tags[keep], original, uv)
        stream = np.concatenate((points[keep], normals[keep], uvs,
                                 (stowed-points)[keep], (stow_normals-normals)[keep]), axis=2)
        vertices, indices = np.unique(stream.reshape(-1, 14).astype("<f4"), axis=0, return_inverse=True)
        attrs = {"POSITION": rig.accessor(vertices[:, :3], "VEC3", 5126, 34962, True),
                 "NORMAL": rig.accessor(vertices[:, 3:6], "VEC3", 5126, 34962),
                 "TEXCOORD_0": rig.accessor(vertices[:, 6:8], "VEC2", 5126, 34962)}
        targets = {"POSITION": rig.accessor(vertices[:, 8:11], "VEC3", 5126, 34962, True),
                   "NORMAL": rig.accessor(vertices[:, 11:14], "VEC3", 5126, 34962)}
        primitives.append({"attributes": attrs, "material": 0 if is_cap else 1,
                           "indices": rig.accessor(indices.ravel().astype("<u2"), "SCALAR", 5123, 34963),
                           "targets": [targets]})
    node = rig.node(name+"Mesh", name, rest)
    rig.nodes[node]["mesh"] = len(rig.meshes)
    rig.meshes.append({"name": name, "primitives": primitives, "weights": [1.0],
                       "extras": {"targetNames": ["FlightFit"]}})


def build():
    flight, _, _, _ = read_scan(DIR / "liberator_flight.glb", 0)
    donor, uv, doc, blob = read_scan(DIR / "liberator_deployed.glb", DEPLOY_HEIGHT)
    flight_parts = segment_flight(flight)
    deployed_parts = segment_deployed(donor)
    rig = Rig(MATERIALS, "Liberator")
    rig.node(ROOT, None, np.eye(4))
    all_flight = flight[:, :, :3].reshape(-1, 3)
    rig.node("FlightMin", ROOT, matrix(all_flight.min(0)))
    rig.node("FlightMax", ROOT, matrix(all_flight.max(0)))
    targets = {}

    def joint(name, parent, rest, deployed):
        rig.node(name, parent, rest)
        src = flight_parts.get(name)
        write_piece(rig, name, *deployed_parts[name], donor, uv, rest, deployed,
                    src[0] if src is not None else None)
        if name != "Hull":
            targets[name] = deployed

    joint("Hull", ROOT, np.eye(4), np.eye(4))
    for side, suffix in ((1, "P"), (-1, "N")):
        wing, engine = "Wing"+suffix, "Engine"+suffix
        cruise = matrix([-.34, .36, side*.154])
        sweep = (Rotation.from_euler("y", side*69, degrees=True)
                 * Rotation.from_euler("z", 18, degrees=True)).as_matrix()
        hover = matrix([-.51, .244, side*.192], sweep)
        joint(wing, "Hull", cruise, hover)
        rig.node("Exhaust"+suffix, wing,
                 matrix([-.943, .49, side*.406], orient_axis(-X)))
        # The casting is fitted from the open upload: the amber vent really
        # sits at the outer end of the aft outrigger, facing the ground.
        open_port = matrix([-.565, .46-DEPLOY_HEIGHT, side*.790],
                           Rotation.from_euler("z", -90, degrees=True).as_matrix())
        rig.node("HoverJet"+suffix, wing, cruise @ np.linalg.inv(hover) @ open_port)

        cruise = matrix([-.076, .326, side*.225])
        hover = matrix([-.075, .78-DEPLOY_HEIGHT, side*.282],
                       Rotation.from_euler("x", side*12, degrees=True).as_matrix())
        joint(engine, "Hull", cruise, hover)
        bank, muzzle = missile_bank(side)
        rail = "Launcher"+suffix
        rig.node(rail, engine, cruise)
        rig.mesh(rail, *bank, cruise)
        rig.node("Missile"+suffix, engine, matrix(muzzle))

    rig.node("CannonYaw", "Hull", matrix([-.20, .23, 0]))
    cant = Rotation.from_euler("z", -16, degrees=True).as_matrix()
    joint("CannonPitch", "CannonYaw", matrix([-.18, .31, 0]),
          matrix([-.18, .49-DEPLOY_HEIGHT, 0], cant))
    slide_rest = matrix([-.013, .239, 0])
    slide_open = matrix([.19, .24-DEPLOY_HEIGHT, 0], cant)
    joint("CannonSlide", "CannonPitch", slide_rest, slide_open)
    for name, z in (("CannonMuzzle", 0), ("CannonMuzzleP", .09), ("CannonMuzzleN", -.09)):
        # The split blue muzzle stops just short of the nose overhead. Sample
        # its port in the *deployed* scan, and keep it attached to the carriage.
        mouth = matrix([.888, .105-DEPLOY_HEIGHT, z], cant)
        rig.node(name, "CannonSlide", slide_rest @ np.linalg.inv(slide_open) @ mouth)
    for name, frame in targets.items():
        rig.node("Defender"+name, ROOT, frame)
    rig.write(DIR / "liberator_rig.glb",
              finish_document=lambda output, put: install_livery(output, doc, blob, put))


if __name__ == "__main__":
    build()
