"""Build the Vanguard, Stalker and Colossus finishes from the uploaded geometry.

Run python tools/art/paint_protoss_units.py [vanguard|stalker|colossus ...].
Paint is sampled in the assembled rest pose so ornament stays anchored to its
casting after articulation. All distances below are in the original model units.
"""
import argparse
from pathlib import Path

import numpy as np

import build_colossus_display
import build_stalker_rig
import build_vanguard_display
import build_vanguard_rig
from unit_texture_uv import bake_surface

MODELS = Path(__file__).resolve().parents[2] / "assets/models"
GILT = (244, 212, 146)
GOLD_EDGE = (187, 136, 72)
CHANNEL = (77, 59, 61)
SAPPHIRE = (41, 74, 123)
PEARL = (192, 196, 223)
SLATE = (53, 59, 96)
LILAC = (145, 145, 193)
ION = (58, 155, 198)


def rgb_mix(image, color, weight):
    weight = np.asarray(weight)[..., None]
    image[:] = image + weight * (np.asarray(color) - image)


def ramp(low, high, value):
    return np.clip((value - low) / (high - low), 0.0, 1.0)


def line(distance, width, feather=.002):
    return 1.0 - ramp(width - feather, width + feather, abs(distance))


def leaf(t, width):
    """Pointed outer edge of a leaf-shaped Cartouche, zero at both ends."""
    return width * np.maximum(0.0, 4 * t * (1 - t)) ** .77


def gilt_channel(albedo, orm, distance, mask, width, feather=.002):
    """Recess plus a raised, polished lip on the inward side of the cut."""
    groove = mask * line(distance, width, feather)
    lip = mask * line(distance + width * 1.56, width * .41, feather)
    rgb_mix(albedo, CHANNEL, .83 * groove)
    rgb_mix(albedo, GILT, .92 * lip)
    orm[:, 1] += groove * 17 - lip * 20


def luminous_inset(albedo, orm, emission, mask, base, light):
    rgb_mix(albedo, base, mask)
    rgb_mix(emission, light, mask)
    orm[:, 1] += mask * (63 - orm[:, 1])
    orm[:, 2] += mask * (80 - orm[:, 2])


def patinate(albedo, orm, xyz, warm):
    """Gently vary the brushed metal, keeping the base enamel and optics intact."""
    x, y, z = xyz.T
    broad = .5 + .5 * np.sin(31*x + 14*y - 20*z + .8*np.sin(27*z))
    fine = np.sin(394*x + 116*y - 192*z) * np.sin(71*z - 167*y)
    rgb_mix(albedo, (163, 117, 76), warm * (.045 + .115*broad))
    orm[:, 1] += warm * (4*broad + 4*fine)


def vanguard(_mesh, xyz, normal, albedo, orm, emission):
    # Convert the +X game-forward bind pose back to the uploaded sculpt axes.
    fwd, y, z = xyz.T
    x = -z
    a = abs(x - .026)
    right = x > 0
    up = normal[:, 1]
    warm = (albedo[:, 0] > albedo[:, 2]+38) & (albedo[:, 0] > 125)
    enamel = (albedo[:, 2] > albedo[:, 0]+42) & (y > 1.26)
    patinate(albedo, orm, xyz, warm)
    # Ceremonial pauldrons: two curved swoops around the raised blue boss.
    # Each collar is aimed through its own asymmetric shoulder centre.
    outer = np.where(right, x - .447, -.400 - x)
    fy = y - np.where(right, 1.512, 1.484)
    ellipse = np.sqrt(((fwd+.091)/.264)**2 + ((outer+.008)/.202)**2)
    shoulder = (a > .245) & (y > 1.30) & (y < 1.74) & (warm | enamel)
    dome = shoulder * ramp(-.27, .39, up)
    shell_edge = ellipse + .27*np.clip(-fy/.16, -.85, .85) - .82
    insert = dome * (1-ramp(-.09, .01, shell_edge)) * (.68+.30*ramp(-.15,.03,outer))
    rgb_mix(albedo, (49,74,103), insert)
    gilt_channel(albedo, orm, shell_edge*.19, dome, .009)
    # A tapered bright curl fits inside the cobalt enamel field.
    sweep = shell_edge + .32 + .49*(fwd+.09)/.26
    stroke = dome * line(sweep, .074, .02) * ramp(-.23,-.17,fwd) * ramp(.24,.14,fwd)
    rgb_mix(albedo, GOLD_EDGE, stroke)
    rgb_mix(albedo, GILT, stroke * line(sweep + .027, .028, .012))
    # Engraving follows the V of the cuirass; an eye-shaped stone sits at
    # its crossing, well clear of the joint below the breastplates.
    cuirass = (a < .35) & (y > 1.09) & (y < 1.55) & (fwd > -.13) & warm
    chevron = y - (1.165 + .62*a + 1.1*a*a)
    gilt_channel(albedo, orm, chevron, cuirass * ramp(-.06,.10,fwd), .008)
    bottom = cuirass * line(chevron-.043, .006) * ramp(.30,.21,a)
    rgb_mix(albedo, GOLD_EDGE, .8*bottom)
    gem = a/.066 + abs(y-1.355)/.092
    setting = (fwd > .163) & (y > 1.23) & (y < 1.48)
    rgb_mix(albedo, (100,76,62), setting * line(gem-1.0,.12,.025))
    luminous_inset(albedo,orm,emission,setting*(1-ramp(.63,.82,gem)),(91,192,229),(35,105,145))
    # A forked ridge runs from the crown down between the brows.
    crest = (a < .15) & (y > 1.63) & warm
    fork = a - (.020 + .15*np.clip(y-1.66, 0, .25) + .13*abs(fwd-.07))
    gilt_channel(albedo, orm, fork, crest, .005)
    # Two bracelets open toward the blade emitter. Existing crystalline
    # blades keep their original emission, with an extra bright axial vein.
    wrist_y = y + np.where(right,.07,-.025)
    wrist = (a > .42) & (wrist_y > .815) & (wrist_y < 1.16) & warm
    bracer = wrist_y - (.885 + .24*(fwd-.12) + .29*(a-.55))
    gilt_channel(albedo, orm, bracer, wrist, .009)
    gilt_channel(albedo, orm, bracer-.121, wrist, .006)
    legx = np.where(right,.375,-.397)
    greave = (y > .14) & (y < .83) & (abs(x-legx) < .21) & warm
    shin = y - (.38 + .77*abs(x-legx) + .22*(fwd-.11))
    gilt_channel(albedo, orm, shin, greave, .008)
    energy = (emission[:, 2] > 145) & (a > .48) & (y < 1.04)
    vein = energy * line(abs(z)-(.68+.40*(.76-y)), .013)
    rgb_mix(albedo, (205,252,255), vein)
    rgb_mix(emission, (160,233,251), vein)
    return albedo, orm, emission


def colossus(mesh, xyz, normal, albedo, orm, emission):
    x,y,z = xyz.T
    side = abs(z+.005)
    up = normal[:,1]
    warm = (albedo[:,0] > albedo[:,2]+35) & (emission.max(axis=1)<8)
    patinate(albedo,orm,xyz,warm)
    if mesh.startswith("Carapace"):
        # Mirrored channels rise from the prow, frame the dorsal optic and
        # meet in a tail point. Follow the taper in plan and in elevation.
        t = (x+.273)/.445
        span = leaf(t,.145)
        crown = ((t>0) & (t<1)) * ramp(.709,.75,y) * ramp(.18,.15,side) * ramp(-.36,-.12,up)
        bronze = (albedo[:,0] > albedo[:,2]+17)
        plate = crown * bronze
        cut = side - (.007 + span*.67 + .17*(.91-y))
        gilt_channel(albedo,orm,cut,plate,.009,.0014)
        inset = plate * line(cut+.027, .015,.0018) * ramp(.04,.16,t) * ramp(.98,.75,t)
        rgb_mix(albedo,(45,75,102),.93*inset)
        rgb_mix(orm,(255,83,133),.90*inset)
        # Finer gold wire narrows into the wider cold-enamel sweep.
        wire = inset * line(cut+.025,.0025,.001)
        rgb_mix(albedo,(193,159,106),.90*wire)
        feather = side - (.041 + .79*span) + .30*(.88-y)
        gilt_channel(albedo,orm,feather,plate*ramp(.67,.40,t),.004,.001)
        # Sapphire seal on the steep front of the dome; dark bronze socket,
        # graduated turquoise enamel, and a pale central point of light.
        # Project onto the *inclined* face of the sculpted optic.  Measuring
        # in XZ alone would paint a second lens on the overlapping back plate.
        across = (x-.027)*.75 - (y-.860)*.66
        depth = (x-.027)*.66 + (y-.860)*.75
        d = np.hypot(across/.078, (z+.005)/.048)
        setting = (depth>-.055) & (depth<.067) & (y>.796) & (y<.925)
        rgb_mix(albedo, (87,67,61), setting * line(d-.84,.067,.02))
        rgb_mix(albedo, GILT, setting*line(d-.968,.043,.025))
        central = setting * (1-ramp(.72,.819,d))
        luminous_inset(albedo,orm,emission,central,(42,118,165),(15,52,78))
        shine = central * (1-ramp(.04,.84,np.hypot((across+.014)/.068,(z+.012)/.045)))
        rgb_mix(albedo,(136,230,241),shine)
        rgb_mix(emission,(66,157,189),shine)
    elif mesh.startswith("Footing"):
        # Long blade greaves take a narrow blue oval and an ivory lip at
        # the upper joint. The lower leg tapers into an alternating ferrule.
        front = x > .035
        leg_axis = np.where(front,.226,-.164) + np.where(front,-.040,.034)*(.46-y)
        leg_band = (abs(x-leg_axis)<.075) & (side>.125) & warm
        d = np.sqrt(((x-leg_axis+.17*(y-.49))/.043)**2 + ((y-.475)/.077)**2)
        gilt_channel(albedo,orm,(d-1)*.045,leg_band,.004,.0008)
        enamel = leg_band*(1-ramp(.53,.78,d)) * ramp(.135,.17,side)
        luminous_inset(albedo,orm,emission,enamel,(44,111,148),(8,37,57))
        rgb_mix(albedo,(108,210,229),enamel*(1-ramp(.03,.46,d)))
        ring = y - .161 - (x-leg_axis)*.65
        gilt_channel(albedo,orm,ring,leg_band,.007)
        gilt_channel(albedo,orm,ring-.029,leg_band,.003,.001)
    elif mesh.startswith("Focus"):
        gilt_channel(albedo,orm,x-.239+.24*(y-.58),warm,.0035,.001)
    return albedo,orm,emission


def stalker(mesh, xyz, normal, albedo, orm, emission):
    x,y,z = xyz.T
    side = abs(z+.052)
    dark = emission.max(axis=1)<10
    # Twilight chassis: distinct satin ceramic and cold-blue metal, with
    # the original glass and emitter glass still exposed at the artillery.
    violet = np.abs(albedo[:,0].copy()-132)<3
    blue = np.abs(albedo[:,0].copy()-69)<3
    rgb_mix(albedo,(128,127,175),.88*violet)
    rgb_mix(albedo,(70,84,135),.88*blue)
    if mesh.startswith(("Cockpit","Body")):
        # Swept blade panels carry broad indigo enamel bounded with silver;
        # multiple contours converge on the front rather than striping it.
        t = (x+.355)/.625
        sweep = .038 + leaf(t,.125) + .21*(y-.75)
        channel = side - sweep
        field = dark * (t>0) * (t<1) * ramp(.39,.65,y) * ramp(-.30,.1,normal[:,1])
        border = field*line(channel,.012)
        rgb_mix(albedo,SLATE,.93*border)
        lip = field*line(channel+.013,.003,.001)
        rgb_mix(albedo,PEARL,.93*lip)
        ribbon = field * line(channel-.036,.022) * ramp(.03,.18,t) * ramp(.96,.72,t)
        rgb_mix(albedo,(66,85,144),.93*ribbon)
        small = ribbon*line(channel-.048,.003,.0011)
        rgb_mix(albedo,(117,166,193),.90*small)
        orm[:,1] += border*18 - lip*21 - ribbon*12
        # A paired luminous phasing cell on the thick shoulder, in the
        # existing sculpted elliptical socket. Ring and core have separate
        # roughness so they also read from the side.
        if mesh.startswith("Cockpit"):
            rx = (x+.184+.36*(y-.762))/.076
            ry = (y-.762)/.107
            d = np.hypot(rx,ry)
            facing = (normal[:,2]>.30) & (z>-.015)
            rgb_mix(albedo,PEARL,facing*line(d-1,.058,.02))
            rgb_mix(albedo,SLATE,facing*line(d-.79,.12,.025))
            lens = facing*(1-ramp(.55,.71,d))
            luminous_inset(albedo,orm,emission,lens,ION,(28,103,156))
            hot = lens * (1-ramp(.1,.68,np.hypot(rx+.08,ry-.12)))
            rgb_mix(albedo,(137,227,255),hot)
            rgb_mix(emission,(81,173,222),hot)
    elif mesh.startswith("Knee"):
        # Body-colour chevrons curl around each original raised knee casting.
        # Rear and forward legs have different rest heights and knee angles.
        front = mesh.startswith("KneeF")
        positive = mesh.startswith(("KneeFP","KneeRP"))
        kx = (.237 if positive else .220) if front else (-.276 if positive else -.266)
        ky = (.391 if positive else .408) if front else (.448 if positive else .488)
        rx = (x-kx + (.46 if front else -.35)*(y-ky))/.050
        ring = np.hypot(rx, (y-ky)/.078)
        outward = normal[:,2] * (1 if positive else -1)
        facing = dark*ramp(.05,.55,outward)
        rgb_mix(albedo, SLATE, facing*line(ring-1,.16,.045))
        rgb_mix(albedo, PEARL, facing*line(ring-1.20,.055,.025))
        cell = facing*(1-ramp(.40,.65,ring))
        luminous_inset(albedo,orm,emission,cell,(68,118,175),(14,49,84))
        silver = (y-ky+.150) + np.where(front, -.7,.7)*(x-kx)
        rgb_mix(albedo,SLATE,.88*dark*line(silver,.009))
        rgb_mix(albedo,LILAC,.84*dark*line(silver+.016,.004))
    elif mesh.startswith("Cannon"):
        jacket = dark*ramp(.16,.19,x)*ramp(.337,.316,x)
        rgb_mix(albedo,(65,81,123),.48*jacket)
        for collar in (.215,.279):
            rgb_mix(albedo,SLATE,jacket*line(x-collar,.007))
            rgb_mix(albedo,PEARL,jacket*line(x-collar-.009,.0025,.001))
    return albedo,orm,emission


def build(unit):
    if unit == "vanguard":
        build_vanguard_display.build()
        path = MODELS / unit / "vanguard_display.glb"
        bake_surface(path,path,vanguard,size=1024)
        # The rig cuts moving limbs from the painted display surface and
        # interpolates these exact UVs, sharing all three images verbatim.
        build_vanguard_rig.build()
    elif unit == "stalker":
        build_stalker_rig.build()
        path = MODELS / unit / "stalker_rig.glb"
        bake_surface(path,path,stalker,size=1024)
    else:
        build_colossus_display.build()
        path = MODELS / unit / "colossus_display.glb"
        bake_surface(path,path,colossus,size=1024)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("units", nargs="*", metavar="unit")
    targets = parser.parse_args().units or ["vanguard", "stalker", "colossus"]
    for target in targets:
        if target not in {"vanguard", "stalker", "colossus"}:
            parser.error(f"Unknown Protoss unit {target}")
        build(target)
