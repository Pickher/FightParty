"""Bind the raised, asymmetric wings and curled launch tail of mutalisk.glb."""
import numpy as np

from swarm_skin import build


def ramp(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t*t*(3 - 2*t)


def bind(rig, xyz):
    x, y, z = xyz.T
    reach = np.abs(x)
    # Above the shoulder the two thoracic horns must remain rigid.
    edge = .207 + .071*ramp(1.03, 1.14, y)
    wings = ramp(edge, edge+.085, reach) * ramp(.74, .83, y)
    tail = (1 - wings)*ramp(.77, .55, y)
    chest = 1 - wings - tail
    head = chest*ramp(.12, .33, z)
    jaw = head*ramp(.29, .42, z)*ramp(.85, .78, y)
    rig.bone("Thorax", None, (0, .93, 0), chest-head)
    rig.bone("Head", "Thorax", (0, .94, .19), head-jaw)
    rig.bone("Jaw", "Head", (0, .84, .36), jaw)

    # Each wing has a forearm, wrist and two independently flexing rays.
    for side, s, wrist_z, lead_z in [("L", -1, .065, .18), ("R", 1, -.01, -.03)]:
        arm = wings * (x*s > 0)
        wrist = arm*ramp(.947, 1.145, y+.4*(reach-.5)+.23*np.maximum(0, -z-.09))
        rear = wrist*ramp(.06, -.41, z-lead_z)*ramp(1.12, 1.47, y-.43*z)
        digit = (wrist-rear)*ramp(1.22, 1.54, y)
        rig.bone(side+"Arm", "Thorax", (.23*s, .94, 0), arm-wrist)
        rig.bone(side+"Wrist", side+"Arm", (.52*s, 1.02, wrist_z), wrist-rear-digit)
        rig.bone(side+"Lead", side+"Wrist", (.706*s, 1.37, lead_z), digit)
        rig.bone(side+"Web", side+"Wrist", (.49*s, 1.1, -.13), rear)

    # Follow the bend down the spine, then forward under the head. Only
    # the barbs open around the launch aperture, never the whole stinger.
    # Isolate the long upper tooth from the second spinal joint.
    maw = tail*ramp(.197, .323, z)
    tail -= maw
    parent = "Thorax"
    for i, (anchor, blend) in enumerate([
        ((0, .75, -.24), ramp(.60, .385, y)),
        ((-.03, .49, -.27), ramp(.398, .181, y)),
        ((-.06, .27, -.245), ramp(-.195, -.018, z)),
        ((-.08, .137, -.089), ramp(.048, .244, z))
    ]):
        name = f"Tail{i}"
        rig.bone(name, parent, anchor, tail*(1-blend))
        tail = tail*blend
        parent = name
    tail += maw
    top = tail*ramp(.31, .407, y)*ramp(.225, .397, z)
    bottom = tail*ramp(.32, .47, z)*ramp(.36, .294, y)*ramp(.051, .121, np.abs(x+.11)+.25*(z-.4))
    rig.bone("Maw", parent, (-.104, .182, .232), tail-top-bottom)
    rig.bone("Crown", "Maw", (-.104, .342, .31), top)
    for side, s in [("L", -1), ("R", 1)]:
        rig.bone(side+"Fang", "Maw", (-.11+.109*s, .19, .344), bottom*(s*(x+.11)>=0))


def shards(xyz):
    """Free both wing membranes at their sockets. Split the dorsal plates
    and tail at the thin joints so each disconnected fragment can tumble."""
    x, y, z = xyz.T
    wide = np.abs(x)
    group = np.zeros(len(x), dtype=int)
    group[y < .627-.12*z] = 1
    group[(y < .55) & (z > .184)] = 2
    horns = (y > 1.156) & (wide > .136)
    group[horns] = 3 + (x[horns] > 0)
    wing = (wide > .243 + .041*ramp(1.03, 1.14, y)) & (y > .791)
    group[wing] = 5 + (x[wing] > 0)
    return group


if __name__ == "__main__":
    build("mutalisk", bind, shards)
