"""Authored rest-pose liveries for the Cyclone and Banshee articulated models.

Coordinates follow the model builders: X runs towards the nose, Y is up and
positive Z is starboard. The same landmarks are painted on both sides. Projected
details are baked into mesh UVs once and follow each moving part independently.
"""
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np

from unit_texture_uv import bake_surface


# Original finish IDs from the two builders. Use RGB swatches to distinguish
# armor, mechanical and optical surfaces even where a plane cut split them.
CYCLONE_SOURCE = [(96,126,148), (57,81,99), (64,73,79), (37,42,46),
                  (149,156,157), (199,191,161), (167,79,55), (42,108,135), (224,168,89)]
CYCLONE_PAINT = [(74,104,139), (57,68,75), (79,78,69), (46,44,40),
                 (156,159,152), (222,211,163), (58,91,145), (47,61,63), (239,174,59)]
BANSHEE_SOURCE = [(89,111,137), (53,68,88), (60,67,72), (153,165,168), (24,32,38),
                  (201,138,63), (205,212,206), (26,51,66), (51,132,150)]
BANSHEE_PAINT = [(181,187,184), (91,110,128), (66,73,77), (186,195,194), (34,37,40),
                 (58,101,171), (227,226,207), (46,47,43), (57,92,96)]

INK = (53,60,62)
PRIMER = (108,118,117)
IVORY = (223,220,200)
COBALT = (54,91,149)
GOLD = (238,183,66)


def finish_ids(rgb, table):
    # Center-sampled palette texels are unfiltered and identical across a panel.
    red = np.asarray(table)[:, 0]
    return np.abs(rgb[:, :1] - red).argmin(axis=1)


def segment(x, y, start, end):
    dx, dy = np.subtract(end, start)
    u = np.clip(((x - start[0]) * dx + (y - start[1]) * dy) / (dx * dx + dy * dy), 0., 1.)
    return np.hypot(x - start[0] - dx * u, y - start[1] - dy * u)


def plate(rgb, x, y, corners, mask, width=.008):
    """Recessed service seam with a lighter metal lip on its lower side."""
    groove = np.full(len(x), np.inf)
    lip = groove.copy()
    for start, end in zip(corners, corners[1:]):
        groove = np.minimum(groove, segment(x, y, start, end))
        lip = np.minimum(lip, segment(x, y - width * .95, start, end))
    for dist, color, k in ((lip, IVORY, .40), (groove, INK, .80)):
        w = (np.clip(1.4 - dist / width, 0., 1.) * mask * k)[:, None]
        rgb[:] += (color - rgb) * w


def stencil(rgb, x, y, corners, mask, color):
    """Fill an original vector decal in model coordinates using the winding rule."""
    inside = np.zeros(len(x), dtype=bool)
    for (x0,y0), (x1,y1) in zip(corners, corners[1:] + corners[:1]):
        if y1 != y0:
            inside ^= ((y0 > y) != (y1 > y)) & (x < (x1 - x0) * (y - y0) / (y1 - y0) + x0)
    rgb[mask & inside] = color


def bolts(rgb, x, y, centers, mask, radius=.008):
    for cx, cy in centers:
        r = np.hypot(x - cx, y - cy)
        rgb[mask & (r < radius * 1.35)] = (57,61,60)
        rgb[mask & (r < radius * .78)] = (178,176,155)


def louvers(rgb, x, y, x0, x1, y0, y1, mask, count):
    # Set back all slats in a single chamfered metal surround.
    chamfer = np.maximum(0., .012 - np.minimum(x - x0, x1 - x))
    well = mask & (x > x0) & (x < x1) & (y > y0 + chamfer) & (y < y1 - chamfer)
    rgb[well] = INK
    phase = ((x - x0) / (x1 - x0) * count) % 1.
    slat = well & (x > x0 + .010) & (x < x1 - .010) & (y > y0 + .007) & (y < y1 - .007)
    rgb[slat & (phase > .43)] = (96,102,99)
    rgb[slat & (phase > .81)] = (161,161,147)


def surface_grain(rgb, orm, xyz, normal, metal):
    # Continuous three-dimensional mill marks survive the UV chart boundaries.
    x, y, z = xyz.T
    grain = np.sin(75.*x + 27.*z + 3.*np.sin(16.*y)) * np.sin(36.*z - 48.*y)
    mill = np.sin(227.*x + 29.*z + 9.*np.sin(15.*y))
    rgb[:] += (2.4 * grain + mill * (1.4 + 2.1 * metal))[:, None]
    orm[:, 1] += grain * 5.
    # Raised surfaces keep their finish; grime collects at wheel and engine height.
    belt = np.clip(1. - y / .36, 0., 1.) * np.clip(.75 - normal[:,1], 0., 1.)
    rgb[:] += ((79.,71.,61.) - rgb) * (belt * .16)[:,None]


def cyclone(mesh, xyz, normal, rgb, orm, emission):
    x, y, z = xyz.T
    s = np.abs(z)
    nx, ny, nz = normal.T
    ids = finish_ids(rgb, CYCLONE_SOURCE)
    rgb[:] = np.take(CYCLONE_PAINT, ids, axis=0)
    shell = np.isin(ids, (0,1,5,6))
    upper = shell & (ny > .17)
    if mesh.startswith("Pod"):
        # Lock-on cassettes: blue lateral shells, pale recessed lid, black/yellow
        # no-step band around the rear, diagonal pale flash ahead of the emblem.
        rgb[shell] = (56,85,119)
        cap = shell & (np.abs(nz) > .66)
        rgb[cap] = (73,90,96)
        inset = upper & (x > -.58) & (x < .085) & (s > .22) & (s < .535)
        rgb[inset] = (114,126,122)
        stripe = x + .13 * (s-.40)
        rgb[shell & (stripe > -.47) & (stripe < -.315)] = COBALT
        rgb[shell & (stripe > -.368) & (stripe < -.322)] = GOLD
        rib = shell & (stripe > -.48) & (stripe < -.32) & (s > .47)
        rgb[rib & (((s + .58*x + .18*y) % .079) < .035)] = (61,60,51)
        rgb[shell & (stripe > -.301) & (stripe < -.282)] = IVORY
        # Canted double-chevron on the firing lid.
        mark = upper & (s > .29) & (s < .475)
        for station, swatch in ((-.160, GOLD), (-.226, (219,213,172))):
            k = x + .90*np.abs(s - .378)
            rgb[mark & (k > station) & (k < station + .033)] = swatch
        plate(rgb,x,s,[(-.55,.265),(-.10,.265),(.045,.32),(.045,.451),(-.011,.51),(-.549,.51)],upper,.008)
        bolts(rgb,x,s,[(-.49,.281),(-.49,.487),(.004,.323),(-.038,.473)],upper)
        louvers(rgb,x,s,-.645,-.50,.31,.455,upper,5)
        # Small amber status bar sits above, clear of either open missile row.
        rgb[cap & (x > -.19) & (x < -.13) & (y > 1.27) & (y < 1.29)] = GOLD
    elif mesh == "Hull":
        rgb[shell & (s < .30)] = (85,91,86)
        rgb[shell & (s > .38)] = (74,87,88)
        rgb[upper & (x > .20) & (s > .455)] = (86,119,158)
        k = x - .56*(s-.44)
        stripe = upper & (x > .27) & (s > .32)
        rgb[stripe & (k > .55) & (k < .636)] = (66,101,155)
        rgb[stripe & (k > .638) & (k < .662)] = IVORY
        rgb[stripe & (k > .785)] = (93,104,101)
        plate(rgb,x,s,[(.32,.405),(.40,.333),(.72,.333),(.82,.398),(.80,.475),(.72,.51),(.42,.51)],upper)
        bolts(rgb,x,s,[(.426,.354),(.716,.352),(.748,.48),(.439,.489)],upper)
        louvers(rgb,x,s,-.862,-.662,.315,.465,upper,7)
        # A protected central footplate has a few wide, parallel raised ribs.
        slip = upper & (s < .22) & (x > -.05) & (x < .49)
        rgb[slip & ((x % .083) < .021)] = (129,133,118)
    elif mesh == "Turret":
        rgb[upper & (s < .17)] = (116,122,113)
        louvers(rgb,x,s,-.25,-.034,.015,.139,upper,5)
        glass = ids == 7
        k = np.clip((y-1.02)*2.6 + (x - .24)*.60, 0., 1.)
        rgb[glass] = np.array((54,60,53)) + k[glass,None] * [137,96,13]
        glint = glass & (np.abs(y - 1.070 - s * .22) < .013)
        rgb[glint] = (239,202,111)
        emission[glass] = np.column_stack((27+35*k,19+27*k,7+11*k))[glass]
    else:
        # The access cap marker turns with the physical roller.
        rgb[ids == 5] = GOLD
    surface_grain(rgb, orm, xyz, normal, np.isin(ids, (2,4)))
    return rgb, orm, emission


def banshee(mesh, xyz, normal, rgb, orm, emission):
    x, y, z = xyz.T
    s = np.abs(z)
    nx, ny, nz = normal.T
    ids = finish_ids(rgb, BANSHEE_SOURCE)
    rgb[:] = np.take(BANSHEE_PAINT, ids, axis=0)
    armor = np.isin(ids, (0,1,5,6))
    upper = armor & (ny > .18)
    if mesh == "Hull":
        rgb[upper & (s < .09) & (x > -.43) & (x < .31)] = (135,150,158)
        # Blue swept tail bands and a split silver arrow along the spine.
        fin = armor & (x < -.47) & (s > .12)
        stripe = x - .48*s
        rgb[fin & (stripe < -.673)] = COBALT
        rgb[fin & (stripe < -.778) & (stripe > -.81)] = IVORY
        rgb[upper & (x < -.48) & (s < .08)] = (73,97,126)
        stencil(rgb,x,s,[(-.819,.023),(-.538,.023),(-.443,.055),(-.711,.053)],upper,IVORY)
        plate(rgb,x,s,[(-.445,.056),(-.299,.052),(-.222,.020),(-.143,.020)],upper,.005)
        plate(rgb,x,s,[(.015,.048),(.070,.107),(.238,.134),(.300,.096),(.31,.055)],upper,.007)
        louvers(rgb,x,s,.064,.224,.119,.17,upper,7)
        bolts(rgb,x,s,[(.062,.085),(.243,.102),(-.498,.137),(-.513,.217)],upper,.006)
        # Cabin glass has a silver sill, a smoked teal-to-amber polarization
        # gradient and a narrow diagonal cyan reflection, split by the actual frame.
        pane = ids == 8
        t = np.clip((s-.009)/.105 + .15*(x-.46),0.,1.)
        reflection = np.exp(-((x + .62*s - .531)/.035)**2)
        rgb[pane] = (np.array((35.,67.,74.)) + t[:,None]*[83,62,20]
                     + reflection[:,None]*[26,42,42])[pane]
        emission[pane] = np.stack((9+13*t,27+16*t,34+9*t),axis=1)[pane]
        escape = upper & (x > .37) & (x < .397) & (s > .097) & (s < .13)
        rgb[escape] = (210,141,47)
    elif mesh.startswith("Duct"):
        dx, dz = x+.060, s-.400
        radius, angle = np.hypot(dx,dz), np.arctan2(dz,dx)
        rim = armor & (radius > .155)
        rgb[rim & (radius < .184)] = (207,212,207)
        rgb[rim & (radius > .203)] = (137,151,161)
        # The dark facing and asymmetrical squadron arc follow the actual inlet.
        rgb[rim & (np.sin(angle+.13)>.56)] = COBALT
        rgb[rim & (angle>.73) & (angle<.89)] = (212,217,208)
        rgb[rim & (angle>.965) & (angle<1.065)] = GOLD
        # A segmented trim ring and four lock pins remain on the fixed cowling.
        seam = np.abs(radius - .194)
        rgb[rim & (seam < .0038)] = PRIMER
        notch = (np.mod(angle + .05, np.pi/4) < .044) & (radius > .181) & (radius < .207)
        rgb[rim & notch] = INK
    elif mesh.startswith("Rotor"):
        radius = np.hypot(x+.060, s-.400)
        rgb[ids == 3] = (117,138,146)
        rgb[(radius > .096) & (ny > .18)] = (188,198,194)
        rgb[(radius > .117) & (ny > .18)] = (93,113,120)
        rgb[(radius > .127) & (ny > .18)] = (220,181,87)
    elif mesh.startswith("Launcher"):
        # Blue launch-pack fairings with an ivory forward rim. The faces and
        # launch wells keep their original metal/rubber finish IDs.
        rgb[armor] = (74,99,129)
        rgb[armor & (s > .33)] = COBALT
        chevron = x + .43*s
        rgb[armor & (chevron > .472) & (chevron < .514)] = IVORY
        rgb[armor & (chevron > .515) & (chevron < .532)] = (116,132,144)
        rgb[armor & (x > .567)] = (149,160,163)
        plate(rgb,x,s,[(.230,.214),(.312,.192),(.499,.199),(.542,.225),(.520,.286),(.331,.30)],upper,.007)
        # Paired service bars and locator pins at the rocket feed end.
        stencil(rgb,x,s,[(.313,.234),(.376,.228),(.357,.25),(.294,.255)],upper,IVORY)
        bolts(rgb,x,s,[(.241,.225),(.325,.279),(.503,.262)],upper,.006)
    surface_grain(rgb, orm, xyz, normal, np.isin(ids, (2,3)))
    return rgb, orm, emission


def write_textured_rig(rig, path, kind):
    paint = {"cyclone": cyclone, "banshee": banshee}[kind]
    with TemporaryDirectory(dir=path.parent) as directory:
        palette = Path(directory) / "palette.glb"
        painted = Path(directory) / path.name
        rig.write(palette)
        bake_surface(palette, painted, paint, size=1024)
        painted.replace(path)
