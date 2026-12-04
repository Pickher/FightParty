"""Map corresponding panel surfaces from the flight and deployed Liberator scans."""
import json
import struct

import numpy as np

from hellbat_mech_joints import split_joint
from viking_panels import join

X, Y, Z = np.eye(3)
AXES = np.array([[0, 0, 1], [0, 1, 0], [-1, 0, 0]])
DEPLOY_HEIGHT = .55


def read_scan(path, height):
    data = path.read_bytes()
    size = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + size])
    buf = data[28 + size:]
    primitive = doc["meshes"][0]["primitives"][0]

    def read(index):
        acc = doc["accessors"][index]
        view = doc["bufferViews"][acc["bufferView"]]
        width = {"VEC3": 3, "VEC2": 2, "SCALAR": 1}[acc["type"]]
        dtype = {5126: "<f4", 5125: "<u4", 5123: "<u2"}[acc["componentType"]]
        offset = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        return np.frombuffer(buf, dtype, acc["count"] * width, offset).reshape(-1, width)

    attrs = primitive["attributes"]
    idx = read(primitive["indices"]).reshape(-1, 3)
    xyz = read(attrs["POSITION"]).astype(float) @ AXES.T - height * Y
    normal = read(attrs["NORMAL"]).astype(float) @ AXES.T
    surface = np.concatenate([xyz, normal], axis=1)[idx]
    uv = read(attrs["TEXCOORD_0"])[idx]
    return surface, uv, doc, buf


def segment_flight(tri):
    ids = np.arange(len(tri))
    fore, tail = split_joint(tri, ids, [-.306, 0, 0], X)
    nose, middle = split_joint(*fore, [.184, 0, 0], X)
    groups, central = {}, [nose]
    for name, shell, neck in (("Wing", tail, .130), ("Engine", middle, .222)):
        for side, suffix in ((1, "P"), (-1, "N")):
            normal = side * Z - (.41 * X if name == "Wing" else 0)
            groups[name + suffix], shell = split_joint(*shell, [-.32, 0, side*neck], normal)
        central.append(shell)
    groups["Hull"] = join(*central)
    return groups


def segment_deployed(tri):
    # Sever the rear yoke before isolating the midship pods, since the
    # outer radiators clear the engine faces in plan view only when deployed.
    fore, aft = split_joint(tri, np.arange(len(tri)), [-.350, 0, 0], X)
    groups = {}
    for side, suffix in ((1, "P"), (-1, "N")):
        groups["Wing" + suffix], aft = split_joint(*aft, [0, 0, side*.196], side*Z)
    # The gun hangs below the wing roots. Its two forward teeth remain a
    # single moving carriage. The rear spine above the gun stays with the hull.
    nose, pod_zone = split_joint(*fore, [.30, 0, 0], X)
    pod_deck, belly = split_joint(*pod_zone, [0, .50-DEPLOY_HEIGHT, 0], Y)
    for side, suffix in ((1, "P"), (-1, "N")):
        groups["Engine"+suffix], pod_deck = split_joint(*pod_deck, [0, 0, side*.282], side*Z)
    front_deck, forward_gun = split_joint(*nose, [0, .49-DEPLOY_HEIGHT, 0], Y)
    keel, tail = split_joint(*aft, [-.52, 0, 0], X)
    keel_top, aft_gun = split_joint(*keel, [0, .47-DEPLOY_HEIGHT, 0], Y)
    groups["Hull"] = join(pod_deck, front_deck, keel_top, tail)
    slide, carriage = split_joint(*join(belly, forward_gun, aft_gun), [.19, 0, 0], X)
    groups["CannonSlide"] = slide
    groups["CannonPitch"] = carriage
    return groups


def texture_coordinates(tri, tags, original, original_uv):
    # After splitting/capping each new exterior triangle retains its donor
    # triangle number. Transfer interpolated UVs, including UV seam islands.
    face = original[tags, :, :3]
    a = face[:, 1] - face[:, 0]
    b = face[:, 2] - face[:, 0]
    n = np.cross(a, b)
    area = np.maximum(np.einsum("ij,ij->i", n, n), 1e-25)
    d = tri[:, :, :3] - face[:, :1]
    u = np.einsum("fki,fi->fk", np.cross(d, b[:, None]), n) / area[:, None]
    v = np.einsum("fki,fi->fk", np.cross(a[:, None], d), n) / area[:, None]
    return (np.stack((1-u-v, u, v), axis=2) @ original_uv[tags])


def cross_sections(faces, stations, spokes):
    """Measure each casting up to its outer wall, including tapered, offset ends."""
    ends = faces[:, [1, 2, 0]]
    sides = ends - faces
    x = faces[:, :, 0]
    centers, profiles = [], []
    for station in x.min() + np.ptp(x) * stations:
        crosses = (x > station) != (ends[:, :, 0] > station)
        cut = faces[crosses] + sides[crosses] * ((station-x[crosses]) / sides[:, :, 0][crosses])[:, None]
        pairs = cut[:, 1:].reshape(-1, 2, 2)
        center = (pairs.min(axis=(0, 1)) + pairs.max(axis=(0, 1))) * .5
        start = pairs[:, 0] - center
        edge = pairs[:, 1] - pairs[:, 0]

        def det(a, b):
            return a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]

        denominator = det(spokes[:, None], edge)
        denominator[np.abs(denominator) < 1e-12] = np.inf
        radius = det(start, edge) / denominator
        fraction = det(start, spokes[:, None]) / denominator
        hit = (radius > 0) & (fraction >= -.0001) & (fraction <= 1.0001)
        radii = np.where(hit, radius, 0).max(axis=1)
        found = np.flatnonzero(radii > 0)
        if len(found) < len(spokes):
            radii = np.interp(np.arange(len(spokes)), found, radii[found], period=len(spokes))
        centers.append(center)
        profiles.append(radii)
    return np.stack(centers), np.stack(profiles)


def match_plates(deployed_local, flight_local):
    """Reseat the shell of one casting in its measured flight-mode envelope."""
    points = deployed_local.reshape(-1, 3)
    source_x = points[:, 0]
    target_x = flight_local[:, :, 0]
    position = (source_x - source_x.min()) / np.ptp(source_x)
    stations = np.linspace(.0015, .9985, 65)
    angles = np.arange(80) * (2*np.pi/80)
    spokes = np.column_stack((np.cos(angles), np.sin(angles)))
    open_center, open_radius = cross_sections(deployed_local, stations, spokes)
    closed_center, closed_radius = cross_sections(flight_local, stations, spokes)

    x = np.interp(position, stations, np.arange(len(stations)))
    k = np.minimum(np.floor(x).astype(int), len(stations)-2)
    axial = (x-k)[:, None]
    def between(rows):
        return rows[k] * (1-axial) + rows[k+1] * axial

    radial = points[:, 1:] - between(open_center)
    azimuth = np.arctan2(radial[:, 1], radial[:, 0]) % (2*np.pi)
    azimuth *= len(spokes)/(2*np.pi)
    left = np.floor(azimuth).astype(int) % len(spokes)
    right = (left+1) % len(spokes)
    angular = azimuth - np.floor(azimuth)
    def wall(profiles):
        # Bilinear in the axial and angular directions.
        lo = profiles[k, left] * (1-angular) + profiles[k, right] * angular
        hi = profiles[k+1, left] * (1-angular) + profiles[k+1, right] * angular
        return lo * (1-axial[:, 0]) + hi * axial[:, 0]

    distance = np.linalg.norm(radial, axis=1)
    unit = radial / np.maximum(distance[:, None], 1e-8)
    depth = np.clip(distance / np.maximum(wall(open_radius), 1e-5), 0, 1.04)
    fitted = between(closed_center) + unit * (depth * wall(closed_radius))[:, None]
    return np.column_stack((target_x.min() + position*np.ptp(target_x), fitted)).reshape(deployed_local.shape)


def averaged_normals(xyz, fallback):
    face = np.cross(xyz[:, 1]-xyz[:, 0], xyz[:, 2]-xyz[:, 0])
    _, inv = np.unique(xyz.reshape(-1, 3).round(6), axis=0, return_inverse=True)
    sums = np.zeros((int(inv.max()) + 1, 3))
    np.add.at(sums, inv, np.repeat(face, 3, axis=0))
    normals = sums[inv].reshape(xyz.shape)
    length = np.linalg.norm(normals, axis=2, keepdims=True)
    return np.where(length > 1e-9, normals / np.maximum(length, 1e-9), fallback)
