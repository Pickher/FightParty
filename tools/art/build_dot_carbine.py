"""Sculpt the swept ivory carbine from the second assault infantry turnaround.

Cross sections are specified in millimeters along the barrel (+X). The right
hand is the local origin. The long orange aperture sits between the two cheeks.
"""
from pathlib import Path

import numpy as np

from field_kit import Kit

OUT = Path(__file__).resolve().parents[2]/"assets/models/expedition_assault/carbine.glb"
ROOT = "Carbine"
PAINT = {
    "midnight": "222239", "carbon": "161727", "gunmetal": "3b3c56",
    "brushed": "63637a", "ceramic": "efdfcb", "pearl": "fff5e4",
    "bone": "c8ae98", "bronze": "8f5240", "ember": "f46210",
    "lamp": "ff7204", "cyan": "ffe058",
}


def sweep(kit, finish, rows, chamfer=.20, bevel=.26, smooth=False):
    """Faceted shell, each station giving x, lower & upper y and half width."""
    stations = []
    for x, low, high, r in rows:
        b = min((high-low)*chamfer, r*.67)
        w = r*(1-bevel)
        stations.extend([
            (x, low, -w), (x, low+b, -r), (x, high-b, -r), (x, high, -w),
            (x, high, w), (x, high-b, r), (x, low+b, r), (x, low, w)
        ])
    points = np.array(stations)*.001
    for j in range(8):
        faces = [(i+j, i+(j+1)%8, i+8+(j+1)%8, i+8+j)
                 for i in range(0, len(points)-8, 8)]
        kit.geo(ROOT, finish, points, faces, smooth)
    kit.geo(ROOT, finish, points, [list(range(7,-1,-1)),list(range(len(points)-8,len(points)))])


def stock(k):
    sweep(k, "midnight", [
        (-230,67,119,30),(-219,47,132,39),(-172,31,137,41),(-124,34,136,41),
        (-64,45,129,39),(-23,45,107,37),(34,28,99,37),(75,3,99,40),
        (117,-8,98,41),(148,-9,100,41),(175,1,108,41),(319,3,116,41),
        (407,3,115,39),(473,29,111,34),(500,49,86,25)
    ])
    sweep(k, "carbon", [(-230,67,119,31),(-223,49,131,38),(-215,44,133,39)])
    sweep(k, "gunmetal", [
        (-179,123,140,30),(-140,125,158,34),(-96,117,169,34),
        (-62,120,172,33),(-20,114,169,32),(62,99,144,28),(96,95,132,27)
    ], .32,.48,True)
    # A cantilevered grip and its guard sit below the locking block.
    sweep(k, "carbon", [(-43,-46,-21,15),(-29,-55,36,21),
        (-7,-57,61,21),(14,-53,56,20),(29,9,45,19)])
    sweep(k, "gunmetal", [(20,-13,-4,12),(61,-14,-4,12),(85,-4,12,13),(92,1,10,12)])
    sweep(k, "brushed", [(38,9,33,4),(44,6,38,5),(52,13,32,4)])


def casing(k):
    # Overlapping ceramic leaves sweep from the stock to a narrow leading edge.
    sweep(k, "bone", [
        (-216,119,121,36),(-197,111,122,42),(-163,103,125,43),(-98,89,142,43),(-44,74,135,43),
        (-1,53,124,43),(42,26,112,43),(75,21,103,43),(107,28,99,43),
        (123,37,98,40)
    ],.15,.29,True)
    sweep(k, "ceramic", [
        (-216,119,132,36),(-194,113,141,41),(-150,108,149,44),
        (-112,102,153,46),(-74,94,152,46),(-28,77,141,46),
        (12,52,122,46),(45,32,108,46),(67,27,100,46),(101,34,83,45),
        (149,38,64,44),(357,35,45,41),(395,36,39,39)
    ],.20,.25,True)
    sweep(k, "ceramic", [
        (-111,146,149,35),(-46,141,154,41),(14,119,148,43),
        (75,98,133,45),(133,93,129,46),(238,94,128,46),(356,94,131,46),
        (391,87,133,45),(411,72,131,45),(434,44,122,44),
        (454,26,98,43),(465,23,87,42),(478,27,75,39),(493,38,64,34),(499,44,58,27)
    ],.32,.38,True)
    sweep(k, "pearl", [
        (-72,148,150,31),(-33,143,153,33),(13,135,148,33),(61,124,137,33),
        (108,120,129,33),(275,124,130,33),(381,127,135,32),(413,121,132,30),
        (432,118,124,30)
    ],.40,.29,True)
    # Inset dark channel, amber mantle and a brighter tapered hot center.
    sweep(k, "bronze", [
        (67,100,101,44),(117,63,100,44),(156,48,99,44),(372,46,99,44),
        (396,41,93,43),(442,35,44,42)
    ],.11,.14)
    sweep(k, "ember", [
        (78,96,97,45),(121,67,95,45),(156,54,95,45),(371,51,95,45),
        (395,49,85,44),(438,39,41,43)
    ],.15,.15)
    sweep(k, "lamp", [
        (89,92,93,46),(131,70,90,46),(162,60,90,46),(372,58,90,46),
        (397,53,78,45),(431,42,43,44)
    ],.19,.16,True)
    sweep(k, "cyan", [
        (116,85,86,47),(157,72,84,47),(181,69,83,47),(361,67,81,47),
        (390,63,72,46),(412,56,57,45)
    ],.25,.25,True)


def nose(k):
    sweep(k, "gunmetal", [
        (425,102,123,28),(444,78,121,30),(476,54,109,31),(496,46,95,30),
        (502,46,85,25)
    ],.23,.46)
    k.tube(ROOT, "carbon", (.489,.068,0),(.508,.068,0),.029,.025,n=12)
    k.tube(ROOT, "brushed", (.505,.068,0),(.510,.068,0),.023,.020,n=12)
    k.tube(ROOT, "carbon", (.509,.068,0),(.5102,.068,0),.015,n=12)
    k.tube(ROOT, "lamp", (.5102,.068,0),(.5104,.068,0),.005,n=12)


def build():
    k = Kit("Carbine", PAINT)
    k.joint(ROOT, None, (0,0,0))
    k.joint("TriggerGrip", ROOT, (0,0,0))
    k.joint("ForeGrip", ROOT, (.245,0,0))
    k.joint("Muzzle", ROOT, (.51,.068,0))
    stock(k)
    casing(k)
    nose(k)
    k.write(OUT)


if __name__ == "__main__":
    build()
