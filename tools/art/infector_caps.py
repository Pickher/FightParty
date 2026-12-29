"""Bake two detached, closed lid meshes and the infector's death-only trajectories."""
from math import tau

import numpy as np
from scipy.spatial.transform import Rotation

BURST = .56
# Rest-space ring planes of the C mesh. A horizontal cut would shear the tilted rims.
RIMS = (
    ('CapLeft', [-.194274, 1.381399, -.001634], [-.213770, .950320, .226260]),
    ('CapRight', [.188604, 1.366001, -.025033], [.178206, .971853, .154089]),
)


def _lid(points, faces, normals, uv, overload, center, axis):
    # Cut at the original edge loop, retaining all UV seams and triangle order.
    keep = (((points-center) @ axis >= -.004) &
            (points[:, 0]*np.sign(center[0]) > .026) & (points[:, 2] < .17))
    cap = faces[keep[faces].all(axis=1)]
    ids, local = np.unique(cap, return_inverse=True)
    xyz = points[ids]
    pivot = center + .061*axis
    orientation = Rotation.align_vectors(overload[ids]-overload[ids].mean(0),
                                         xyz-xyz.mean(0))[0]
    start = overload[ids].mean(0) - orientation.apply(xyz.mean(0)-pivot)

    # Only the underside fan gets a hard normal and a fresh planar UV island.
    # Its texture sample comes from the dull metal strip on the source lid.
    rim = np.unique(xyz[(xyz-center) @ axis < .004], axis=0)
    if (len(cap), len(rim)) != ((342, 14) if center[0] < 0. else (433, 15)):
        raise ValueError("Recalibrate the infector lid planes for this mesh")
    flat = Rotation.align_vectors([0., 1., 0.], axis)[0]
    plane = flat.apply(rim-center)[:, [0, 2]]
    order = np.argsort(np.arctan2(plane[:, 1], plane[:, 0]))
    ring = len(ids) + np.arange(len(rim))
    fan = np.column_stack((np.full(len(rim), ring[-1]+1), ring, np.roll(ring, -1)))
    vertices = np.vstack((xyz, rim[order], center)) - pivot
    normal = np.vstack((normals[ids], np.tile(-axis, (len(rim)+1, 1))))
    under = [.95360, .32211] + .017*np.vstack((plane[order], [0., 0.]))
    texcoord = np.vstack((uv[ids], under))
    indices = np.vstack((local.reshape(-1, 3), fan)).astype('<u2')
    return vertices, normal, texcoord, indices, start, orientation, flat


def _trajectory(vertices, start, orientation, flat, side, end):
    # Independent throws. The first impact takes the edge, then the flat rim
    # settles. Compute support from the rotated mesh at each contact.
    target = np.array([-1.16, 0., .57] if side < 0 else [1.09, 0., -.72])
    delta = target-start
    delta[1] = 0.
    roll = np.cross([0., 1., 0.], delta/np.linalg.norm(delta))
    spin = (flat*orientation.inv()).as_rotvec()
    flight = .752 if side < 0 else .717
    knots = [0., flight, flight+.222, flight+.327, flight+.433]
    distance = [0., .876, .969, .996, 1.]
    turns = [0., .929, .985, 1.008, 1.]
    gravity = 11.8
    times = np.unique(np.round(np.r_[np.arange(0., knots[-1], 1./96.), knots], 6))
    u = np.interp(times, knots, turns)
    rotations = (Rotation.from_rotvec(roll*tau*u[:, None]) *
                 Rotation.from_euler('y', side*.97*u[:, None]) *
                 Rotation.from_rotvec(spin*u[:, None]) * orientation)
    support = .0015 - (rotations.as_matrix()[:, 1] @ vertices.T).min(1)
    heights = np.interp(knots, times, support)
    heights[0] = start[1]
    pos = start + np.interp(times, knots, distance)[:, None]*delta
    segment = np.searchsorted(knots[1:-1], times)
    a, b = np.asarray(knots)[segment], np.asarray(knots)[segment+1]
    parabola = np.interp(times, knots, heights) + .5*gravity*(times-a)*(b-times)
    pos[:, 1] = np.maximum(parabola, support)
    quat = rotations.as_quat()
    quat *= np.cumprod(np.r_[1., np.sign(np.sum(quat[1:]*quat[:-1], axis=1))])[:, None]
    return np.r_[0., times+BURST, end], np.vstack((pos[0], pos, pos[-1])), np.vstack((quat[0], quat, quat[-1]))


def add_caps(doc, points, faces, read, add, append, overload):
    """Append rigid copies at the unbroken Overload pose before the original crumples."""
    source = doc['meshes'][0]['primitives'][0]
    normal = read(source['attributes']['NORMAL'], '<f4')
    uv = read(source['attributes']['TEXCOORD_0'], '<f4')
    hidden = [.0001]*3  # Keep the node transform invertible on import.
    for name, origin, axis in RIMS:
        center = np.array(origin)
        verts, norms, tex, indices, start, rot, flat = _lid(
            points, faces, normal, uv, overload, center, np.array(axis))
        acc = len(doc['accessors'])
        doc['accessors'].append(dict(bufferView=append(indices.tobytes()), componentType=5123,
                                     count=indices.size, type='SCALAR'))
        attrs = dict(POSITION=add(verts, 'VEC3', True), NORMAL=add(norms, 'VEC3'),
                     TEXCOORD_0=add(tex, 'VEC2'))
        prim = dict(attributes=attrs, indices=acc, material=source['material'])
        index = len(doc['nodes'])
        doc['scenes'][0]['nodes'].append(index)
        doc['nodes'].append(dict(name=name, mesh=len(doc['meshes']), scale=hidden,
                                 translation=start.tolist(), rotation=rot.as_quat().tolist()))
        doc['meshes'].append(dict(name=name, primitives=[prim]))

        for anim in doc['animations']:
            def track(path, key, values, mode='LINEAR'):
                anim['channels'].append(dict(sampler=len(anim['samplers']),
                                             target=dict(node=index, path=path)))
                kind = 'VEC4' if path == 'rotation' else 'VEC3'
                anim['samplers'].append(dict(input=key, output=add(values, kind), interpolation=mode))

            end = doc['accessors'][anim['samplers'][0]['input']]['max'][0]
            if anim['name'] == 'death':
                times, pos, quat = _trajectory(verts, start, rot, flat, np.sign(center[0]), end)
                track('scale', add([0., BURST, end], 'SCALAR', True),
                      [hidden, [1.]*3, [1.]*3], 'STEP')
            else:
                times, pos, quat = [0., end], [start]*2, [rot.as_quat()]*2
                track('scale', add(times, 'SCALAR', True), [hidden]*2)
            key = add(times, 'SCALAR', True)
            track('translation', key, pos)
            track('rotation', key, quat)
