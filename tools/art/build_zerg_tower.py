"""Build the four-stage Crawler Nest, or its articulated variant with --rig."""

import argparse
from math import cos, pi, sin
from pathlib import Path

import numpy as np
from zerg_tower_mesh import UP, Part, unit, write_model

OUTPUT = Path(__file__).resolve().parents[2] / "assets/models/zerg_tower_cluster/zerg_tower_cluster.glb"


def polar(angle):
    return np.array([cos(angle), sin(angle), 0.0])


def local(angle, origin=(0, 0, 0), scale=1.0):
    forward, side = polar(angle), polar(angle + pi / 2)

    def project(x, y, z, *radii):
        p = np.asarray(origin) + scale * (x * forward + y * side + z * UP)
        return (*p, *(r * scale for r in radii))

    return project


def tube(part, project, samples, paint, sides=8, **settings):
    part.tube([project(*s) for s in samples], paint, sides, **settings)


def mantle(articulated):
    core = Part("TowerBase")
    parts = [core]
    p = core
    p.tube(
        [
            (0, 0, 0.016, 0),
            (0, 0, 0.013, 0.61, 0.72),
            (0, 0, 0.13, 0.86, 0.79),
            (-0.05, 0, 0.32, 0.75, 0.69),
            (-0.05, 0, 0.54, 0.60, 0.56),
            (0, 0, 0.70, 0.40, 0.44),
            (0.01, 0, 0.76, 0),
        ],
        "web",
        22,
        flute=0.052,
    )
    if articulated:
        p = Part("TowerRoots", parent=core.name)
        parts.append(p)
    # Flattened walking roots terminate in a hooked, weight-bearing outer claw.
    for i in range(8):
        ang = (i + 0.48) * pi / 4 + 0.041 * sin(i * 7)
        f = local(ang)
        length = 1.13 + 0.07 * sin(i * 5.2)
        a = 0.09 * cos(i * 3.0)
        tube(
            p,
            f,
            [
                (0.32, 0, 0.26, 0),
                (0.55, -a, 0.27, 0.25, 0.20),
                (0.79, -a, 0.23, 0.173, 0.18),
                (0.90, 0.0, 0.157, 0.143, 0.15),
                (1.0, a, 0.083, 0.115, 0.078),
                (length - 0.06, 1.2 * a, 0.051, 0.065, 0.046),
                (length, 1.6 * a, 0.03, 0),
            ],
            "sinew",
            8,
        )
        tube(
            p,
            f,
            [
                (0.46, -a, 0.31, 0),
                (0.56, -a, 0.35, 0.157, 0.101),
                (0.71, -a, 0.36, 0.205, 0.15),
                (0.854, -a * 0.5, 0.30, 0.178, 0.113),
                (0.96, 0.04, 0.17, 0.092, 0.067),
                (1.072, 0.08, 0.09, 0),
            ],
            "plate",
            10,
            ridge=0.45,
        )
        tube(
            p,
            f,
            [
                (0.58, -a, 0.42, 0),
                (0.73, -a, 0.518, 0.045),
                (0.893, -a * 0.5, 0.43, 0.041),
                (0.995, 0.042, 0.245, 0),
            ],
            "edge",
            6,
        )
        tube(
            p,
            f,
            [
                (0.765, -a, 0.342, 0),
                (0.865, -a * 0.43, 0.407, 0.041, 0.044),
                (0.93, 0.015, 0.335, 0.028),
                (1.01, 0.066, 0.188, 0),
            ],
            "groove",
            6,
        )
        tube(
            p,
            f,
            [(0.67, -a, 0.43, 0), (0.82, -a, 0.44, 0.077), (0.965, -a, 0.435, 0.045), (1.07, -a, 0.39, 0)],
            "talon",
            7,
        )
        # Fine roots fork in the negative space between the feet.
        angle = (i + 1) * pi / 4
        f = local(angle)
        tube(
            p,
            f,
            [
                (0.46, 0, 0.14, 0),
                (0.73, 0.03, 0.11, 0.106, 0.093),
                (0.897, 0.11, 0.067, 0.077, 0.064),
                (1.01, 0.08, 0.053, 0.047, 0.04),
                (1.105, -0.015, 0.03, 0.03, 0.027),
                (1.185, -0.033, 0.022, 0.017),
                (1.236, 0.001, 0.013, 0),
            ],
            "root",
            7,
        )
        tube(
            p,
            f,
            [
                (0.80, 0.074, 0.06, 0),
                (0.902, 0.088, 0.061, 0.032),
                (1.05, 0.179, 0.033, 0.02),
                (1.12, 0.153, 0.02, 0),
            ],
            "web",
            5,
        )
        # Broad overlapping shields bind the body and the splayed root web.
        tube(
            p,
            f,
            [
                (0.18, 0, 0.54, 0),
                (0.33, 0.01, 0.56, 0.176, 0.117),
                (0.52, 0.03, 0.49, 0.247, 0.141),
                (0.676, 0.035, 0.392, 0.213, 0.133),
                (0.79, 0.04, 0.28, 0.166, 0.083),
                (0.935, 0.08, 0.136, 0),
            ],
            "shell",
            10,
            ridge=0.32,
        )
        for s in (-1, 1):
            tube(
                p,
                f,
                [
                    (0.40, 0.14 * s, 0.45, 0),
                    (0.50, 0.18 * s, 0.5, 0.037),
                    (0.66, 0.166 * s, 0.46, 0.042),
                    (0.75, 0.158 * s, 0.374, 0.027),
                    (0.87, 0.114 * s, 0.238, 0),
                ],
                "groove",
                6,
            )
        tube(
            p,
            f,
            [
                (0.50, 0, 0.49, 0),
                (0.594, 0.012, 0.55, 0.092, 0.065),
                (0.70, 0.025, 0.551, 0.061, 0.054),
                (0.858, 0.037, 0.59, 0.034, 0.029),
                (0.914, 0.041, 0.637, 0),
            ],
            "talon",
            7,
            ridge=0.22,
        )
    p = core
    # A shielded anterior keel with small paired vents, also visible before growth.
    for s in (-1, 1):
        f = local(0.29 * s)
        tube(
            p,
            f,
            [
                (0.065, 0, 0.54, 0),
                (0.22, 0, 0.70, 0.197, 0.125),
                (0.4, 0.0, 0.67, 0.184, 0.129),
                (0.632, 0, 0.49, 0.14, 0.08),
                (0.804, 0, 0.34, 0),
            ],
            "plate",
            10,
            ridge=0.45,
        )
        for k in range(3):
            x = 0.44 + 0.092 * k
            p.egg(
                (x, s * (0.15 + 0.013 * k), (0.817, 0.744, 0.634)[k]),
                (0.037, 0.049, 0.056 - 0.006 * k),
                "light",
                sides=7,
                rings=4,
            )
        tube(
            p,
            f,
            [
                (0.63, 0, 0.38, 0),
                (0.73, 0.01, 0.433, 0.074),
                (0.86, 0.012, 0.36, 0.072),
                (0.939, 0.001, 0.219, 0.04),
                (0.914, -0.026, 0.115, 0),
            ],
            "horn",
            8,
        )
    return parts


def needle_socket(parts, head, name, f, forward, side, scale):
    """Leave a fixed recessed socket under the independently contracting lip."""
    center = np.asarray(f(0.53, 0, 1.187))
    normal = unit(forward - 0.30 * UP)
    axis = unit(np.cross(normal, side))
    frame = (center, side * scale, axis * scale, normal * scale)
    head.funnel(
        *frame,
        [
            (-0.26, 0),
            (-0.21, 0.164),
            (-0.134, 0.19),
            (-0.056, 0.183),
            (-0.027, 0.176),
            (-0.024, 0.137),
            (-0.041, 0.113),
            (-0.076, 0.072),
            (-0.086, 0),
        ],
        "shadow",
        14,
        0.04,
    )
    lip = Part(name + "Lip", center, head.name)
    parts.append(lip)
    lip.funnel(
        *frame,
        [
            (-0.070, 0.16),
            (-0.038, 0.19),
            (-0.019, 0.195),
            (0.011, 0.193),
            (0.032, 0.17),
            (0.028, 0.145),
            (0.003, 0.137),
            (-0.044, 0.132),
            (-0.070, 0.16),
        ],
        "web",
        16,
        0.04,
    )


def spine(name, angle, pivot, scale, articulated):
    """Scalloped dorsal armour, corrugated flexor and a long, down-curving hook."""
    p = Part(name, pivot, "TowerBase")
    parts = [p]
    f = local(angle, pivot, scale)
    forward, side = polar(angle), polar(angle + pi / 2)
    upper = p
    if articulated:
        joint = f(-0.15, 0, 0.47)
        upper = Part(name + "Neck", joint, name)
        cyst = Part(name + "Cyst", joint, name)
        # Breaking the stalk exposes a lobed brood sac between the ribs.
        # Staggered heights let individual blisters push through the seam.
        cyst.egg(joint, scale * np.array([0.072, 0.074, 0.091]), "bile", sides=10, rings=5)
        for i in range(6):
            a = i * pi / 3 + 0.15
            r = 0.047 + 0.009 * sin(i * 5.64)
            origin = f(-0.15 + 0.070 * cos(a), 0.070 * sin(a), 0.47 + 0.023 * cos(a * 3))
            cyst.egg(origin, scale * np.array([r, r, 1.18*r]), "bile", sides=9, rings=5, flute=0.04)
            pore = f(-0.15 + (0.065+r)*cos(a), (0.065+r)*sin(a), 0.48 + 0.023 * cos(a * 3))
            cyst.egg(pore, scale * np.array([0.014, 0.014, 0.020]), "sap", sides=6, rings=3)
        parts.extend([upper, cyst])
    # High arch of the neck, with two tendons running from the shoulders to the crown.
    neck = [
        (0, 0, -0.21, 0),
        (0, 0, -0.077, 0.353, 0.314),
        (-0.022, 0, 0.11, 0.328, 0.31),
        (-0.115, 0, 0.315, 0.265, 0.24),
        (-0.157, 0, 0.524, 0.196, 0.201),
        (-0.191, 0, 0.696, 0.165, 0.19),
        (-0.171, 0, 0.90, 0.185, 0.207),
        (-0.12, 0, 1.032, 0.215, 0.207),
        (0.024, 0, 1.151, 0.221, 0.204),
        (0.205, 0, 1.178, 0.168, 0.156),
        (0.319, 0, 1.14, 0),
    ]
    tube(p, f, neck, "sinew", 12, up=forward, split=(upper, 3, 0.74) if articulated else None)
    for s in (-1, 1):
        tube(
            p,
            f,
            [
                (0.11, s * 0.16, -0.04, 0),
                (0.126, s * 0.222, 0.118, 0.087),
                (0.023, s * 0.19, 0.34, 0.073),
                (-0.074, s * 0.158, 0.53, 0.05),
                (-0.081, s * 0.126, 0.707, 0.051),
                (-0.039, s * 0.14, 0.914, 0.052),
                (0.119, s * 0.155, 1.033, 0.073),
                (0.26, s * 0.108, 1.144, 0),
            ],
            "edge",
            7,
            split=(upper, 2, 0.68) if articulated else None,
        )
    # Plates curl outwards like overlapping thorns on the back of a scorpion.
    for k, (x, z, w) in enumerate(
        [
            (-0.072, 0.045, 0.355),
            (-0.18, 0.247, 0.317),
            (-0.207, 0.437, 0.249),
            (-0.22, 0.598, 0.231),
            (-0.235, 0.76, 0.23),
            (-0.178, 0.922, 0.262),
        ]
    ):
        if k == 3:
            p = upper
        tube(
            p,
            f,
            [
                (x + 0.067, 0, z - 0.16, 0),
                (x, 0, z - 0.08, w * 0.82, 0.16),
                (x - 0.03, 0, z + 0.02, w, 0.216),
                (x - 0.084, 0, z + 0.114, w * 0.92, 0.188),
                (x - 0.214, 0, z + 0.22, w * 0.513, 0.122),
                (x - 0.325, 0, z + 0.30, 0),
            ],
            "plate" if k % 2 else "shell",
            10,
            up=-forward,
            ridge=0.22,
        )
        tube(
            p,
            f,
            [
                (x - 0.126, 0, z + 0.017, 0),
                (x - 0.24, 0, z + 0.126, 0.054),
                (x - 0.319, 0, z + 0.22, 0.033),
                (x - 0.37, 0, z + 0.348, 0),
            ],
            "talon",
            7,
            up=-forward,
        )
        # Fine horizontal chitin ribs stand proud of the red throat.
        if k < 5:
            e = [0.291, 0.17, 0.065, 0.012, 0.029][k]
            tube(
                p,
                f,
                [
                    (e - 0.136, -w * 0.67, z + 0.032, 0),
                    (e - 0.033, -w * 0.43, z + 0.025, 0.041),
                    (e + 0.037, 0, z + 0.01, 0.041),
                    (e - 0.033, w * 0.43, z + 0.025, 0.041),
                    (e - 0.136, w * 0.67, z + 0.032, 0),
                ],
                "web",
                6,
            )
    if articulated:
        # The overlapping throat and shell can pivot without opening a cut seam.
        p = Part(name + "Head", f(-0.12, 0, 1.032), upper.name)
        parts.append(p)
    # Broad fluted crest; the downward-facing tip remains clear of the chest.
    tube(
        p,
        f,
        [
            (-0.44, 0, 1.036, 0),
            (-0.325, 0, 1.10, 0.209, 0.186),
            (-0.20, 0, 1.19, 0.286, 0.237),
            (0.033, 0, 1.255, 0.343, 0.25),
            (0.22, 0, 1.28, 0.302, 0.223),
            (0.36, 0, 1.239, 0.219, 0.167),
            # The articulated shell ends behind the socket's recessed floor.
            (0.390, 0, 1.218, 0.111, 0.084) if articulated else (0.524, 0, 1.156, 0.111, 0.084),
            (0.413, 0, 1.198, 0) if articulated else (0.60, 0, 1.074, 0),
        ],
        "shell",
        14,
        ridge=0.36,
    )
    tube(
        p,
        f,
        [
            (-0.526, 0, 1.424, 0),
            (-0.293, 0, 1.431, 0.129, 0.076),
            (-0.04, 0, 1.485, 0.207, 0.107),
            (0.207, 0, 1.471, 0.177, 0.075),
            (0.38, 0, 1.381, 0.089, 0.041),
            (0.46, 0, 1.274, 0) if articulated else (0.548, 0, 1.223, 0),
        ],
        "crown",
        14,
        ridge=0.53,
    )
    for s in (-1, 1):
        tube(
            p,
            f,
            [
                (-0.46, s * 0.131, 1.31, 0),
                (-0.212, s * 0.22, 1.32, 0.109, 0.099),
                (0.036, s * 0.246, 1.357, 0.11, 0.094),
                (0.243, s * 0.211, 1.37, 0.087, 0.071),
                (0.405, s * 0.128, 1.29, 0),
            ],
            "plate",
            9,
            ridge=0.39,
        )
        # One backwards sweep and a luminous sensory slit on each side.
        tube(
            p,
            f,
            [
                (0.155, s * 0.15, 1.36, 0),
                (0.005, s * 0.237, 1.407, 0.066),
                (-0.236, s * 0.282, 1.413, 0.065),
                (-0.408, s * 0.249, 1.475, 0.047),
                (-0.57, s * 0.196, 1.58, 0),
            ],
            "talon",
            7,
            up=side * s,
        )
        tube(
            p,
            f,
            [
                (-0.241, s * 0.192, 1.183, 0),
                (-0.051, s * 0.313, 1.196, 0.052, 0.062),
                (0.136, s * 0.316, 1.234, 0.047, 0.04),
                (0.359, s * 0.182, 1.249, 0),
            ],
            "light",
            7,
        )
        for k in range(2):
            p.egg(
                f(-0.135 - 0.081 * k, s * 0.291, 1.224 + 0.03 * k),
                np.array((0.041 - 0.009 * k, 0.032, 0.034 - 0.006 * k)) * scale,
                "light",
                sides=7,
                rings=4,
            )
        tube(
            p,
            f,
            [
                (-0.20, s * 0.187, 1.131, 0),
                (0.05, s * 0.267, 1.098, 0.102, 0.116),
                (0.232, s * 0.208, 1.14, 0.103, 0.092),
                (0.39, s * 0.125, 1.115, 0.069, 0.075),
                (0.479, s * 0.09, 1.029, 0),
            ],
            "plate",
            9,
        )
        tube(
            p,
            f,
            [
                (0.08, s * 0.22, 1.121, 0),
                (0.27, s * 0.182, 1.055, 0.066),
                (0.40, s * 0.145, 0.977, 0.043),
                (0.508, s * 0.11, 0.827, 0),
            ],
            "horn",
            7,
        )
    # Keep the dark socket and cheek barbs attached when the ivory lance departs.
    needle = p
    if articulated:
        needle_socket(parts, p, name, f, forward, side, scale)
        needle = Part(name + "Needle", f(0.376, 0, 1.19), p.name)
        parts.append(needle)
    else:
        tube(
            p,
            f,
            [
                (0.223, 0, 1.185, 0),
                (0.316, 0, 1.215, 0.158, 0.142),
                (0.40, 0, 1.215, 0.191, 0.174),
                (0.502, 0, 1.179, 0.188, 0.175),
                (0.611, 0, 1.139, 0.122, 0.113),
                (0.657, 0, 1.064, 0),
            ],
            "shadow",
            10,
            flute=0.11,
        )
    tube(
        needle,
        f,
        [
            (0.376, 0, 1.19, 0),
            (0.431, 0, 1.208, 0.164, 0.185),
            (0.546, 0, 1.192, 0.164, 0.176),
            (0.61, 0, 1.168, 0.139, 0.158),
            (0.658, 0, 1.153, 0.149, 0.166),
            (0.707, 0, 1.132, 0.121, 0.146),
            (0.823, 0, 1.06, 0.095, 0.13),
            (0.966, 0, 0.91, 0.072, 0.105),
            (1.072, 0, 0.738, 0.051, 0.072),
            (1.146, 0, 0.462, 0),
        ],
        "spine",
        14,
        ridge=0.16,
        flute=0.046,
    )
    # Basal sheaths flare into a pair of barbs on either side of the main hook.
    for sign in (-1, 1):
        tube(
            p,
            f,
            [
                (0.345, 0.075 * sign, 1.159, 0),
                (0.481, 0.149 * sign, 1.194, 0.06, 0.092),
                (0.622, 0.139 * sign, 1.123, 0.042, 0.064),
                (0.721, 0.161 * sign, 1.009, 0),
            ],
            "talon",
            7,
        )
        tube(
            p,
            f,
            [
                (0.488, 0.081 * sign, 1.091, 0),
                (0.627, 0.089 * sign, 1.058, 0.054),
                (0.739, 0.11 * sign, 0.95, 0.037),
                (0.813, 0.135 * sign, 0.802, 0),
            ],
            "horn",
            7,
        )
    needle.anchors[name + "Tip"] = f(1.146, 0, 0.462)
    return parts


def spore(name, s, pivot, articulated):
    """A luminous, hollow spore funnel embraced by recurved chitin sepals."""
    p = Part(name, pivot, "TowerBase")
    parts = [p]
    # Bulbs grow away from the centreline so the two throats never overlap.
    up = unit(np.array([-0.072, 0.206 * s, 1.0]))
    axis = unit(np.cross([0, 1, 0], up))
    lateral = np.cross(up, axis)
    o = np.array(pivot)

    def point(x, y, z):
        return o + x * axis + y * lateral + z * 1.15 * up

    def section(part, samples, paint, n=14, flute=0):
        part.funnel(o, axis, lateral, 1.15 * up, samples, paint, n, flute)

    section(
        p,
        [
            (-0.21, 0),
            (-0.12, 0.22),
            (0.066, 0.226),
            (0.206, 0.202),
            (0.32, 0.236),
            # A short rounded joint nests inside the moving sac, even at full tilt.
            (0.357, 0.207) if articulated else (0.51, 0.303),
            (0.388, 0.140) if articulated else (0.614, 0.203),
            (0.416 if articulated else 0.635, 0),
        ],
        "sinew",
        12,
        flute=0.067,
    )
    if articulated:
        p = Part(name + "Bulb", o + 0.36 * up, name)
        parts.append(p)
    section(
        p,
        [
            (0.22, 0),
            (0.286, 0.207),
            (0.39, 0.299),
            (0.51, 0.36),
            (0.632, 0.363),
            (0.735, 0.349),
            (0.834, 0.323),
            (0.88, 0.249),
            (0.84, 0.182),
            (0.67, 0.162),
            (0.64, 0),
        ],
        "bile",
        18,
        flute=0.042,
    )
    section(
        p,
        [
            (0.62, 0),
            (0.656, 0.141),
            (0.776, 0.205),
            (0.847, 0.239),
            (0.892, 0.226),
            (0.916, 0.198),
            (0.885, 0.187),
            (0.822, 0.161),
            (0.692, 0.098),
            (0.66, 0),
        ],
        "pit",
        18,
        flute=0.067,
    )
    # Seed scales about its centre. The tooth ring opens independently of the bulb.
    seed = crown = p
    if articulated:
        seed = Part(name + "Seed", point(0, 0, 0.772), p.name)
        crown = Part(name + "Crown", point(0, 0, 0.84), p.name)
        parts.extend([seed, crown])
    section(
        seed,
        [(0.607, 0), (0.719, 0.086), (0.772, 0.117), (0.816, 0.098), (0.856, 0.062), (0.875, 0)],
        "sap",
        12,
    )
    for i in range(6):
        a = (i + 0.07 * s) * pi / 3
        out = axis * cos(a) + lateral * sin(a)
        cross = np.cross(up, out)
        height = 0.066 * cos(2 * a) + 0.067 * (1 - cos(a))

        def leaf(path, paint, n=8, *, out=out, cross=cross, **kw):
            p.loft(
                [point(0, 0, z) + out * r + cross * y for r, y, z, w, d in path],
                [(w, d) for r, y, z, w, d in path],
                paint,
                n,
                up=out,
                **kw,
            )

        leaf(
            [
                (0.145, 0.026, -0.098, 0, 0),
                (0.18, 0.035, 0.058, 0.084, 0.083),
                (0.217, 0.030, 0.227, 0.119, 0.085),
                (0.277, 0.022, 0.346, 0.15, 0.089),
                (0.322, 0.01, 0.45, 0.116, 0.087),
                (0.362, 0, 0.557 + height * 0.5, 0.076, 0.052),
                (0.393, -0.026, 0.70 + height, 0, 0),
            ],
            "plate",
            9,
            ridge=0.38,
        )
        leaf(
            [
                (0.30, 0.008, 0.36, 0, 0),
                (0.364, 0.012, 0.453, 0.07, 0.062),
                (0.398, 0.009, 0.565, 0.056, 0.043),
                (0.431, -0.006, 0.732 + height * 0.5, 0.052, 0.035),
                (0.371, -0.026, 0.836 + height, 0, 0),
            ],
            "talon",
            7,
        )
        leaf(
            [
                (0.314, -0.005, 0.522, 0, 0),
                (0.355, -0.015, 0.655, 0.042, 0.032),
                (0.335, 0.012, 0.771, 0.037, 0.028),
                (0.263, 0.06, 0.853, 0.023, 0.021),
                (0.192, 0.074, 0.874, 0, 0),
            ],
            "pit",
            6,
        )
        leaf(
            [
                (0.253, 0.089, 0.285, 0, 0),
                (0.32, 0.102, 0.396, 0.058, 0.041),
                (0.364, 0.091, 0.47, 0.035, 0.029),
                (0.39, 0.077, 0.552, 0, 0),
            ],
            "edge",
            6,
        )
    # Six barbs curl inward and frame the recessed spore.
    for i in range(6):
        a = 2 * pi * i / 6 + 0.066 * s
        out = axis * cos(a) + lateral * sin(a)
        hook = [
            point(0, 0, z) + out * d
            for z, d in ((0.786, 0.28), (0.86, 0.261), (0.91, 0.233), (0.958, 0.213), (0.985, 0.153))
        ]
        crown.loft(hook, [0, 0.052, 0.043, 0.025, 0], "horn", 7, up=out)
    p.anchors[name + "Vent"] = point(0, 0, 0.95)
    return parts


def build(articulated=False):
    parts = mantle(articulated)
    base = parts[0]
    # Sealed buds fill the sockets before each tier grows out of the mantle.
    sockets = {
        "SpineC": (0.006, 0, 0.524),
        "SpineL": (0.20, 0.419, 0.413),
        "SpineR": (0.20, -0.419, 0.413),
        "SporeL": (-0.537, 0.374, 0.423),
        "SporeR": (-0.537, -0.374, 0.423),
    }
    for name, pivot in sockets.items():
        if name == "SpineC":
            continue
        a = np.arctan2(pivot[1], pivot[0])
        pos = np.asarray(pivot)
        base.egg(pos, (0.245, 0.251, 0.198), "shadow", sides=11, rings=6, flute=0.05)
        for i in range(4):
            f = local(a + i * pi * 0.5, pos)
            tube(
                base,
                f,
                [
                    (0.131, 0, -0.12, 0),
                    (0.204, 0, -0.018, 0.14, 0.099),
                    (0.187, 0, 0.083, 0.135, 0.087),
                    (0.128, 0, 0.167, 0.083, 0.054),
                    (0.022, 0, 0.214, 0),
                ],
                "shell",
                7,
                up=polar(a + i * pi * 0.5),
                ridge=0.25,
            )
    parts.extend(spine("SpineC", 0, sockets["SpineC"], 1.0, articulated))
    for suffix, sign in [("L", 1), ("R", -1)]:
        name = "Spine" + suffix
        parts.extend(spine(name, sign * 0.675, sockets[name], 0.656, articulated))
        name = "Spore" + suffix
        parts.extend(spore(name, sign, sockets[name], articulated))
    write_model(OUTPUT.with_name("zerg_tower_rig.glb") if articulated else OUTPUT, parts)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rig", action="store_true", help="separate the animated parts into rigid nodes")
    build(parser.parse_args().rig)
