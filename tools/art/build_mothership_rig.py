"""Bind the floating discs and store the flagship's fracture pivots in UV2."""
import numpy as np

from rigid_glb import labels
from swarm_skin import build

CENTER = np.array([-.01, -.135])


def main():
    islands = None

    def bind(rig, xyz):
        nonlocal islands
        # Weld by position for connectivity only. Preserve the PBR seams.
        points, ids = np.unique(xyz, axis=0, return_inverse=True)
        triangles = ids.ravel()[rig.triangles]
        edges = np.column_stack([triangles.ravel(), triangles[:, [1, 2, 0]].ravel()])
        parts = labels(points, edges)
        order = np.argsort(-np.bincount(parts))
        if len(order) != 5:
            raise ValueError("Expected the flagship and four free satellites")
        owner = np.argsort(order)[parts[ids.ravel()]]
        islands = owner[rig.triangles[:, 0]]
        rig.bone("Hull", None, (0, 0, 0), owner == 0)
        for i, part in enumerate(order[1:], 1):
            center = points[parts == part].mean(axis=0)
            rig.bone(f"Disc{i}", "Hull", center, owner == i)

    def plates(centroids):
        # Six radial decks, three outer crowns, the core and the four discs.
        # Split only along existing triangle edges, with a slight irregularity.
        x, z = (centroids[:, [0, 2]] - CENTER).T
        radius = np.hypot(x, z)
        angle = np.arctan2(x, z) * (3 / np.pi) + 6
        decks = np.floor(angle).astype(int) % 6
        tips = 6 + np.floor((angle + 1) / 2).astype(int) % 3
        hull = np.where(radius > .72, tips, decks)
        hull = np.where(radius < .225 + .019 * np.sin(5 * angle), 9, hull)
        return np.where(islands == 0, hull, 9 + islands)

    build("mothership", bind, plates)


if __name__ == "__main__":
    main()
