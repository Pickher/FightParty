"""Rigid linkage dimensions for yawing the Liberator's outriggers and lowering its ventral gun."""
import numpy as np
from scipy.spatial.transform import Rotation

from rigid_glb import matrix, orient_axis
from viking_panels import loft, join

X, Y, Z = np.eye(3)
FRAME, STEEL, CARBON = 2, 3, 4


def rotation(axis, degrees):
    return Rotation.from_rotvec(axis*np.deg2rad(degrees)).as_matrix()


def pin(center, axis, radius, half_span):
    # A through-bolt with a pair of recessed steel shoulders.
    return loft(np.asarray(center), axis, [
        (-half_span, radius*.7, radius*.7, CARBON),
        (-half_span*.96, radius, radius, STEEL),
        (-half_span*.76, radius*.86, radius*.86, FRAME),
        (half_span*.76, radius*.86, radius*.86, FRAME),
        (half_span*.96, radius, radius, STEEL),
        (half_span, radius*.69, radius*.69, CARBON)], 10)


def spar(start, end, width, depth, swatch):
    axis = np.asarray(end) - start
    span = np.linalg.norm(axis)
    return loft(np.asarray(start), axis, [
        (0, depth*.84, width*.84, FRAME),
        (.06*span, depth, width, swatch),
        (.90*span, depth, width, swatch),
        (span, depth*.85, width*.85, FRAME)], 6)


def build_hinges(rig, flight_triangles):
    poses = {}

    def joint(name, parent, cruise, hover):
        rig.node(name, parent, cruise)
        poses[name] = cruise, hover

    def hardware(part, *bits):
        rig.mesh(part, *join(*bits), poses[part][1])

    # Read the actual wing tips and folded rack span before locating their two
    # cruise trunnions. This keeps a rebuilt model centered on its flight scan.
    points = flight_triangles[:, :, :3].reshape(-1, 3)
    aft_x = points[:, 0].min()
    half_span = np.abs(points[:, 2]).max()
    spine = np.array([-.50, .17, 0])
    joint("AftSpine", "Hull", matrix(spine+[.34,.165,0]), matrix(spine))

    for side, suffix in ((1, "P"), (-1, "N")):
        wing, rail, nozzle = (kind + suffix for kind in ("Wing", "WingRail", "Nozzle"))
        pivot = np.array([-.334, .267, side*.130])
        seat = np.array([aft_x+.384, .495, side*(half_span-.226)])
        axle = np.array([-.608, .180, side*.620])
        closed_arm = matrix(pivot, orient_axis(seat-pivot) @ rotation(X, side*31))
        open_arm = matrix(pivot, orient_axis(axle-pivot))
        joint(wing, "Hull", closed_arm, open_arm)
        fixed_length = np.linalg.norm(seat-pivot)
        guide = open_arm[:3, 0]
        slide_closed = matrix(seat, closed_arm[:3, :3])
        slide_open = matrix(axle, open_arm[:3, :3])
        joint(rail, wing, slide_closed, slide_open)

        # The tube turns about its own lateral pin after the root sweeps out.
        # Positive local exhaust X points aft in cruise and downward in hover.
        rolled_tube = rotation(Y, -side*5.5) @ rotation(X, side*93) @ rotation(Z, -90)
        joint(nozzle, rail, matrix(seat, rolled_tube), matrix(axle))
        vertical = Y + .00001*X
        hardware(wing, pin(pivot, vertical, .062, .072),
                 spar(pivot, pivot+guide*fixed_length, .064, .052, FRAME))
        hardware(rail, spar(axle-guide*.246, axle, .045, .034, STEEL),
                 pin(axle, side*Z, .061, .089))

        # Side circular nacelles run outboard on guides. The housings remain
        # circular while the dorsal armour slides clear over the central bay.
        engine = "Engine"+suffix
        open_hub = np.array([-.035, .245, side*.430])
        closed_hub = np.array([-.150, .326, side*.286])
        joint(engine, "Hull", matrix(closed_hub, rotation(Z, -11) @ rotation(X, -side*16)), matrix(open_hub))
        hardware(engine, spar(open_hub-side*Z*.225, open_hub, .066, .043, STEEL))
        cheek = "Cheek"+suffix
        closed_cheek = matrix([.074,.464,side*.099], rotation(Z, -2) @ rotation(X, -side*3))
        open_cheek = matrix([.095,.316,side*.230])
        joint(cheek, "Hull", closed_cheek, open_cheek)
        crown = "Crown"+suffix
        closed_roof = matrix([.068,.179,side*.101], rotation(Z, 12) @ rotation(Y, side*4))
        open_roof = matrix([.095,.316,side*.230])
        joint(crown, cheek, closed_roof, open_roof)

    # A pair of swing hangers pivots out of the weapons bay. A second pin on
    # the hanging end lets the cradle keep its bearing as the gun lowers.
    fulcrum = np.array([-.470, .175, 0.])
    wrist = np.array([-.132, -.216, 0.])
    link_rotation = rotation(Z, 68)
    wrist_stowed = fulcrum + link_rotation @ (wrist-fulcrum)
    joint("GunLink", "CannonYaw", matrix(fulcrum, link_rotation), matrix(fulcrum))
    arms = []
    for side in (1, -1):
        edge = side*Z*.119
        arms += [spar(fulcrum+edge, wrist+edge, .034, .049, FRAME),
                 pin(fulcrum+edge, Z, .065, .041),
                 pin(wrist+edge, Z, .050, .040)]
    hardware("GunLink", *arms)
    cruise_gun = matrix(wrist_stowed, rotation(Z, -6))
    hover_gun = matrix(wrist, rotation(Z, -16))
    joint("CannonPitch", "GunLink", cruise_gun, hover_gun)
    for side, suffix in ((1,"P"),(-1,"N")):
        # Breathing room under the cheek armour: the two side skirts nest beside
        # the stowed barrel, then slide into the open truss as the cradle drops.
        tab = np.array([-.12, -.23, side*.362])
        local = (np.linalg.inv(hover_gun) @ np.r_[tab,1])[:3]
        nested = cruise_gun @ matrix(local-side*.124*Z+[-.129,-.033,0])
        nested[:3,:3] = rotation(Z,-12) @ rotation(Y,side*11) @ nested[:3,:3]
        joint("CradleCheek"+suffix, "CannonPitch", nested,
              matrix(tab, hover_gun[:3, :3]))

    barrel = np.array([.191, -.31, 0.])
    gun_axis = hover_gun[:3, 0]
    stowed = (np.linalg.inv(hover_gun) @ np.r_[barrel-.49*gun_axis, 1])[:3]
    slide_cruise = cruise_gun @ matrix(stowed)
    slide_hover = matrix(barrel, hover_gun[:3, :3])
    joint("CannonSlide", "CannonPitch", slide_cruise, slide_hover)
    for part, x0, x1, width, color in (("CannonPitch", -.29,.18,.038,FRAME),
                                        ("CannonSlide", -.27,.23,.023,STEEL)):
        bits = []
        for side in (1, -1):
            first = barrel + gun_axis*x0 + side*.128*Z
            second = barrel + gun_axis*x1 + side*.128*Z
            bits.append(spar(first, second, width, width*.73, color))
        hardware(part, *bits)
    return poses
