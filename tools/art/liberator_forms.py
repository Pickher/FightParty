"""Map corresponding panel surfaces from the flight and deployed Liberator scans."""
import json
import struct

import numpy as np

from hellbat_mech_joints import split_joint
from viking_panels import join
from rigid_glb import labels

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


def castings(triangles):
    """Open both sides of each joint at a casting seam, and cap exposed cut faces."""
    ids = np.arange(len(triangles))
    fore, tail = split_joint(triangles, ids, [-.350, 0, 0], X)
    parts = {}
    aft_breech = []
    for side, suffix in ((1, "P"), (-1, "N")):
        side_tail, tail = split_joint(*tail, [0, 0, side*.196], side*Z)
        nacelle, yoke = split_joint(*side_tail, [0, 0, side*.511], side*Z)
        parts["Nozzle"+suffix] = nacelle
        # The lower rear breech projects across the yoke in plan view.
        arm, low = split_joint(*yoke, [0, -.07, 0], Y)
        sleeve, root = split_joint(*arm, [0, 0, side*.312], side*Z)
        parts["Wing"+suffix] = root
        parts["WingRail"+suffix] = sleeve
        aft_breech.append(low)

    spine, aft_hull = split_joint(*tail, [-.50, 0, 0], -X)
    upper_spine, counterweight = split_joint(*spine, [0,-.054,0], Y)
    parts["AftSpine"] = upper_spine
    aft_breech.append(counterweight)
    deck, aft_gun = split_joint(*aft_hull, [0, -.055, 0], Y)
    aft_breech.append(aft_gun)

    nose, middle = split_joint(*fore, [.285, 0, 0], X)
    center, lower = split_joint(*middle, [0, -.048, 0], Y)
    nose, front_gun = split_joint(*nose, [0, -.057, 0], Y)
    for side, suffix in ((1, "P"), (-1, "N")):
        upper, center = split_joint(*center, [0, 0, side*.278], side*Z)
        parts["Engine"+suffix] = upper

    # The two longitudinal cheek plates overlap the fixed central spine and the
    # gun bay in flight. These are separate hard shells on the uploaded aircraft.
    nose, center = split_joint(*join(nose, center), [.105,0,0], X)
    nose_halves = split_joint(*nose, [0,0,0], Z)
    for i, (side, suffix) in enumerate(((1, "P"), (-1, "N"))):
        cheek, center = split_joint(*center, [0, 0, side*.075], side*Z)
        roof, cheek = split_joint(*join(cheek, nose_halves[i]), [0,.30,0], [.23,1,0])
        parts["Cheek"+suffix] = cheek
        parts["Crown"+suffix] = roof
    # The narrow aft keel belongs to the deployable gun under the dorsal spine.
    center, underbody = split_joint(*join(center, deck), [0,.135,0], Y)
    parts["Hull"] = center
    parts["AftSpine"] = join(parts["AftSpine"], underbody)
    gun = join(lower, front_gun, *aft_breech)
    for side, suffix in ((1, "P"), (-1, "N")):
        skirt, gun = split_joint(*gun, [0, 0, side*.284], side*Z)
        parts["CradleCheek"+suffix] = skirt
    barrel, breech = split_joint(*gun, [.19, 0, 0], X)
    parts["CannonSlide"], parts["CannonPitch"] = barrel, breech
    # The scan is a fused casting. A plane through the pod can also clip a
    # small patch on the adjacent yoke. Return those islands to the assembly
    # they touch before the two assemblies start to move apart.
    for side, suffix in ((1, "P"), (-1, "N")):
        for family in ("Engine", "Cheek", "CradleCheek"):
            key = family+suffix
            faces, tags = parts[key]
            xyz, idx = np.unique(faces[:,:,:3].reshape(-1,3).round(6), axis=0, return_inverse=True)
            vertices = idx.reshape(-1, 3)
            group = labels(xyz, np.column_stack((vertices.ravel(), vertices[:,[1,2,0]].ravel())))[vertices[:,0]]
            islands, counts = np.unique(group, return_counts=True)
            main = islands[np.argmax(counts)]
            parts[key] = faces[group == main], tags[group == main]
            for i in islands[islands != main]:
                mask = group == i
                outward = abs(faces[mask,:,2].mean())
                neighbor = {"Engine": "Nozzle" if outward>.51 else "WingRail",
                            "Cheek": "Engine", "CradleCheek": "WingRail"}[family] + suffix
                parts[neighbor] = join(parts[neighbor], (faces[mask], tags[mask]))
    return parts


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


def simplify_ring(points, ring):
    """Discard nearly collinear stations introduced by intersecting individual triangles."""
    neighbors = {}
    for a,b in ring:
        neighbors.setdefault(a, []).append(b)
        neighbors.setdefault(b, []).append(a)
    if any(len(items) != 2 for items in neighbors.values()):
        return ring
    def simplify(loop):
        if len(loop)<3:
            return loop
        seq = points[loop]
        segment = seq[-1]-seq[0]
        u = np.clip(((seq-seq[0]) @ segment) / max(segment @ segment, 1e-14), 0, 1)
        offset = np.linalg.norm(seq-seq[0]-u[:,None]*segment, axis=1)
        far = int(offset.argmax())
        if offset[far] < .0023:
            return [loop[0],loop[-1]]
        return simplify(loop[:far+1])[:-1]+simplify(loop[far:])
    result = []
    remaining = set(neighbors)
    while remaining:
        first = min(remaining)
        loop = [first]
        prev, here = first, neighbors[first][0]
        while here != first:
            loop.append(here)
            a,b = neighbors[here]
            prev, here = here, b if a == prev else a
        remaining.difference_update(loop)
        far = int(np.linalg.norm(points[loop]-points[first],axis=1).argmax())
        stations = simplify(loop[:far+1])[:-1] + simplify(loop[far:]+[first])
        result.extend(zip(stations,stations[1:]))
    return np.array(result)


def return_lips(triangles, tags):
    """Fold the open edges back inside the armour; keep the space between overlapping castings hollow."""
    caps = triangles[tags < 0]
    if not len(caps):
        return np.empty((0, 3, 6))
    # Group each planar seat separately, including the lower shelf under a cowl.
    planes = np.column_stack((caps[:,0,3:6], (caps[:,0,:3] * caps[:,0,3:6]).sum(axis=1))).round(5)
    _, seams = np.unique(planes, axis=0, return_inverse=True)
    lips = []
    for index in np.unique(seams):
        cut = caps[seams == index]
        axis = cut[0,0,3:6]
        points, inv = np.unique(cut[:,:,:3].reshape(-1,3).round(6), axis=0, return_inverse=True)
        edges = inv.reshape(-1,3)
        edges = np.stack((edges,edges[:,[1,2,0]]),axis=2).reshape(-1,2)
        undirected, count = np.unique(np.sort(edges,axis=1), axis=0, return_counts=True)
        ring = undirected[count == 1]
        if not len(ring):
            continue
        center = points[np.unique(ring)].mean(0)
        for i,j in simplify_ring(points, ring):
            outer = points[[i,j]]
            radial = outer - center
            # Inside-facing bevel followed by a short vertical return.
            bevel = outer - .014*radial/np.maximum(np.linalg.norm(radial,axis=1,keepdims=True),.014) - axis*.009
            back = bevel - .028*axis
            for start,end in ((outer,bevel),(bevel,back)):
                quad = np.stack((start[0],start[1],end[1],end[0]))
                normal = np.cross(quad[1]-quad[0],quad[2]-quad[0])
                normal /= max(np.linalg.norm(normal),1e-12)
                if np.dot(normal,radial.mean(0)) < 0:
                    quad,normal = quad[::-1],-normal
                coords = quad[[[0,1,2],[0,2,3]]]
                lips.append(np.concatenate((coords,np.broadcast_to(normal, coords.shape)), axis=2))
    return np.concatenate(lips) if lips else np.empty((0,3,6))


class FlightClearance:
    """Scribe the stowed shell lips to the cruise scan when machining each rigid part.

    The two uploaded casts have different wall thicknesses. Only protruding stock
    is trimmed at build time. A smooth field keeps adjacent edges and UVs joined;
    neither the resulting vertices nor their lengths change during play.
    """
    def __init__(self, flight):
        from PIL import Image, ImageDraw
        from scipy.ndimage import distance_transform_edt, gaussian_filter
        self.views = []
        self.scale = 132
        center = np.array([160.,160.])
        self.center = center
        for along, up in ((X,Y), (X,Z), (Z,Y), (X,(Y+Z)*.7071), (X,(Y-Z)*.7071),
                          ((X+Z)*.7071,Y), ((X-Z)*.7071,Y)):
            view = np.stack((along,up))
            projected = (flight[:,:,:3] @ view.T)*self.scale + center
            image = Image.new("L", (320,320))
            brush = ImageDraw.Draw(image)
            for triangle in projected:
                brush.polygon(triangle.ravel().tolist(), fill=255)
            outside = np.asarray(image) == 0
            nearest = distance_transform_edt(outside, return_distances=False, return_indices=True)
            grid_y, grid_x = np.indices(outside.shape)
            # Broad tapers preserve the facets on the original cast.
            vector = np.stack([gaussian_filter((nearest[1]-grid_x)/self.scale,2.8),
                               gaussian_filter((nearest[0]-grid_y)/self.scale,2.8)])
            self.views.append((view,vector))

    def sculpt(self, triangles, cruise, deployed, strength):
        from scipy.ndimage import map_coordinates
        # Sample the folded casting against the flight envelope.
        # A bounded trim of the exposed lip leaves the main casting and its bore intact.
        src = triangles[:,:,:3]
        in_rest = (src-deployed[:3,3]) @ deployed[:3,:3] @ cruise[:3,:3].T + cruise[:3,3]
        flat = in_rest.reshape(-1,3)
        revised = flat.copy()
        for _ in range(2):
            for view, field in self.views:
                lookup = (revised @ view.T * self.scale + self.center).T[::-1]
                uv = np.stack([map_coordinates(plane, lookup, order=1, mode="nearest")
                               for plane in field], axis=1)
                revised += .74 * (uv @ view)
        delta = revised - flat
        # Most of the cast stays completely uncut. The largest clearance is
        # just 3.3% of hull length and exists only along an exposed perimeter.
        length = np.linalg.norm(delta, axis=1, keepdims=True)
        delta *= strength * np.minimum(1, .063 / np.maximum(length, 1e-9))
        result = triangles.copy()
        result[:,:,:3] += (delta @ cruise[:3,:3] @ deployed[:3,:3].T).reshape(src.shape)
        # Transport vertex normals with the local change of triangle frame.
        new = result[:,:,:3]
        def face_basis(q):
            edge = q[:,1] - q[:,0]
            cross = np.cross(edge, q[:,2]-q[:,0])
            edge /= np.maximum(np.linalg.norm(edge, axis=1, keepdims=True),1e-10)
            cross /= np.maximum(np.linalg.norm(cross, axis=1, keepdims=True),1e-10)
            return np.stack((edge,np.cross(cross,edge),cross),axis=2)
        orig, fresh = face_basis(src), face_basis(new)
        valid = np.linalg.norm(orig[:,:,2],axis=1) * np.linalg.norm(fresh[:,:,2],axis=1) > .8
        result[valid,:,3:6] = triangles[valid,:,3:6] @ orig[valid] @ fresh[valid].transpose(0,2,1)
        return result
