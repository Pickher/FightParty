"""Build the Colossus and its one-shot thermal lance Attack clip.

Run with Python 3, NumPy and SciPy: python tools/art/build_colossus_display.py
Positions are in the original glTF frame (+X forward, +Y up, -Z to the left).
"""
import json
import struct
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from scipy.spatial.transform import Rotation

from recruit_portraits.protoss_finishes import PALETTE, linear_rgba
from recruit_portraits.protoss_walkers import paint
from rigid_glb import Rig, load_surface, matrix, orient_axis


DIRECTORY = Path(__file__).resolve().parents[2] / "assets/models/colossus"
# The two front-facing, ball-mounted prongs are distinct castings on the
# original face. The four silver needles farther up the flanks point aft.
LANCES = (("L", 40, -1), ("R", 41, 1))
LOWER = (1, 3, 6, 7, 13, 14, 15, 18, 19, 20, 21, 26, 27, 28, 29, 32, 33, 34, 35)
TIMES = np.array([0, .06, .12, .18, .25, .32, .39, .53, .70, .87, .92, 1.0, 1.07, 1.13, 1.21, 1.28])


def palette(names):
    finishes = {**PALETTE, "thermal": ("FFC27A", .15, .32, .94),
                "filament": ("FFF2BF", .05, .29, .99)}
    result = []
    for name in names:
        rgb, metal, rough, glow = finishes[name]
        linear = np.array(linear_rgba(rgb)[:3])
        result.append({"pbrMetallicRoughness": {"baseColorFactor": [*linear, 1.],
                            "metallicFactor": metal, "roughnessFactor": rough},
                       "emissiveFactor": list(linear * glow)})
    return result


def turned_profile(frame, stations, finishes, sides=12):
    """Revolve the glass, its stepped metal bezel and electrode around the physical bore."""
    angle = 2 * np.pi * np.arange(sides) / sides
    radial = np.stack((np.zeros(sides), np.cos(angle), np.sin(angle)), axis=-1)
    geometry, paint_names = [], []
    for (start, r0), (end, r1), name in zip(stations, stations[1:], finishes):
        first = np.array([start, 0, 0]) + r0 * radial
        second = np.array([end, 0, 0]) + r1 * radial
        ring = np.stack((first, np.roll(first, -1, axis=0), np.roll(second, -1, axis=0),
                         first, np.roll(second, -1, axis=0), second), axis=1).reshape(-1, 3, 3)
        normal = np.cross(ring[:, 1] - ring[:, 0], ring[:, 2] - ring[:, 0])
        length = np.linalg.norm(normal, axis=-1)
        ring, normal, length = ring[length > 1e-10], normal[length > 1e-10], length[length > 1e-10]
        xyz = ring @ frame[:3, :3].T + frame[:3, 3]
        normal = normal / length[:, None] @ frame[:3, :3].T
        geometry.extend(np.concatenate((xyz, np.broadcast_to(normal[:, None], xyz.shape)), axis=-1))
        paint_names.extend([name] * len(xyz))
    return np.array(geometry), np.array(paint_names)


def attach_lance(rig, tri, labels, side, island, sign, material_indices, painted):
    original = tri[labels == island]
    vertices = np.unique(original[:, :, :3].reshape(-1, 3), axis=0)
    hub = vertices[vertices[:, 1] > .584]
    hinge = (hub.min(0) + hub.max(0)) / 2
    tip = vertices[np.argmax(np.linalg.norm(vertices - hinge, axis=1))]
    focus = "Focus" + side
    rig.node(focus, "Carapace", matrix(hinge))

    # Fit a gimballed forward-facing optic onto the distal point of each
    # original focusing arm, with its rear ferrule penetrating the prong.
    axis = orient_axis([1., -.27, .10 * sign])
    socket = matrix(tip, axis)
    housing, alloy = turned_profile(socket,
        [(-.027, 0), (-.027, .009), (-.017, .014), (-.006, .015), (-.001, .021),
         (.007, .021), (.011, .016), (.011, .012), (.004, .010), (.004, 0)],
        ["gunmetal", "bronze", "gold", "gunmetal", "champagne", "bronze", "gold", "navy", "thermal"])
    rig.mesh(focus, np.concatenate((original, housing)),
             np.array([material_indices[n] for n in np.concatenate((painted[labels == island], alloy))]),
             matrix(hinge))
    aperture = matrix(tip + axis[:, 0] * .011, axis)
    rig.node("Muzzle" + side, focus, aperture)
    heat = "Heat" + side
    rig.node(heat, focus, aperture)
    lens, lens_paint = turned_profile(aperture,
        [(-.010, .003), (-.004, .011), (.001, .016), (.006, .015), (.012, .008), (.014, 0)],
        ["amber", "amber", "thermal", "thermal", "filament"])
    rig.mesh(heat, lens, np.array([material_indices[n] for n in lens_paint]), aperture)


def attack(rig):
    times = rig.accessor(TIMES.astype("<f4"), "SCALAR", 5126, None, True)
    # glTF's SCALAR min/max fields are arrays even for one-dimensional input.
    rig.accessors[times].update(min=[float(TIMES[0])], max=[float(TIMES[-1])])
    channels, samplers = [], []

    def track(name, path, values):
        output = rig.accessor(np.array(values, dtype="<f4"), "VEC4" if path == "rotation" else "VEC3",
                              5126, None)
        channels.append({"sampler": len(samplers), "target": {"node": rig.index[name], "path": path}})
        samplers.append({"input": times, "output": output, "interpolation": "LINEAR"})

    # The body settles into the channel while its fixed foot rig stays planted.
    pitch = [0, -.9, -2.8, -2.25, -2.30, -3.0, -2.55, -2.45, -2.45, -2.35,
             -2.2, -2.12, -1.9, -.95, .18, 0]
    track("Carapace", "rotation", Rotation.from_euler("z", np.asarray(pitch)[:, None], degrees=True).as_quat())
    # Separate keys for each physical emitter. Brighten before its own wave,
    # stay on for the full lateral pass and cool only when that wave expires.
    phase_keys = [-.12, -.07, -.025, 0, .055, .16, .38, .60, .75, .79, .89, .96]
    for side, _, sign in LANCES:
        phase = TIMES - (.12 if side == "R" else .32)
        def at(keys):
            return np.interp(phase, phase_keys, keys)
        # The right wave starts at +Z and traverses to -Z; left is mirrored.
        # A positive glTF Y rotation turns native +X toward -Z.
        yaw = -sign * at([0, 4.2, 8.8, 11., 10., 7.4, -.6, -7.6, -10., -7.8, 1.3, 0])
        elevation = at([0, -2., -4.5, -7., -5.3, -5.1, -4.3, -3.8, -3.3, -1.6, .65, 0])
        turn = Rotation.from_euler("y", yaw[:, None], degrees=True) * Rotation.from_euler("z", elevation[:, None], degrees=True)
        track("Focus" + side, "rotation", turn.as_quat())
        glow = at([.18, .38, .81, 1.34, 1.07, 1.12, 1.07, 1.14, 1.08, .65, .21, .18])
        track("Heat" + side, "scale", np.column_stack((glow, glow, glow)))
        rig.nodes[rig.index["Heat" + side]]["scale"] = [.18] * 3
    return {"name": "Attack", "samplers": samplers, "channels": channels}


def build():
    tri, labels = load_surface(DIRECTORY / "colossus.glb", 44)
    painted = paint("colossus", tri, labels)
    names = sorted(set(painted) | {"thermal", "filament", "amber"})
    materials = {name: i for i, name in enumerate(names)}
    colour = np.array([materials[name] for name in painted])
    rig = Rig(palette(names), "Colossus")
    rig.node("ColossusDisplay", None, matrix([0, 0, 0]))
    rig.node("Footing", "ColossusDisplay", matrix([0, 0, 0]))
    lower = np.isin(labels, LOWER)
    rig.mesh("Footing", tri[lower], colour[lower], rig.frames["Footing"])
    rig.node("Carapace", "ColossusDisplay", matrix([.055, .55, -.005]))
    upper = ~(lower | np.isin(labels, [part[1] for part in LANCES]))
    rig.mesh("Carapace", tri[upper], colour[upper], rig.frames["Carapace"])
    for side, island, sign in LANCES:
        attach_lance(rig, tri, labels, side, island, sign, materials, painted)
    clip = attack(rig)

    # Rig supplies the same packed, single-draw palette as the other units.
    # Append the clip to its document; its keyframes are already in the BIN.
    with TemporaryDirectory() as temporary:
        base = Path(temporary) / "rig.glb"
        rig.write(base)
        data = base.read_bytes()
    json_size = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + json_size])
    doc["animations"] = [clip]
    header = json.dumps(doc, separators=(",", ":")).encode()
    header += b" " * (-len(header) % 4)
    binary_chunk = data[20 + json_size:]
    (DIRECTORY / "colossus_display.glb").write_bytes(
        struct.pack("<4sII", b"glTF", 2, 20 + len(header) + len(binary_chunk))
        + struct.pack("<I4s", len(header), b"JSON") + header + binary_chunk)


if __name__ == "__main__":
    build()
