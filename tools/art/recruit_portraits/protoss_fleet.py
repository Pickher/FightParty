"""Render the three Protoss support ships. Keep the original miniatures available for studies.

blender -b -t 2 -P tools/art/recruit_portraits/protoss_fleet.py -- [IDs] [--output DIR]
"""
import argparse
import math
from pathlib import Path
import sys

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from protoss_finishes import FLEET_UNITS
from studio import OUT, ell, mat, render, tube, beam
from protoss_machines import swept, gold, bronze, dark, ivory, navy, diamond

blue = mat("Ultramarine enamel", "163890", .53, .29)
sky = mat("Sapphire conduits", "1061e7", .43, .24, .35)
glow = mat("Ion filaments", "15aefa", .08, .19, 1.25)
white = mat("Arc centres", "bcf9ff", .08, .24, 2.2)
gilt = mat("Burnished edge", "f3c76c", .68, .27)


def lens(name, centre, radius, normal=(0, -1, 0)):
    """Stepped retaining bezel, convex field glass and bright floating pupil."""
    p = Vector(centre)
    axis = Vector(normal).normalized()
    for start, end, r0, r1, finish in [
        (-.42, -.12, .83, 1, bronze), (-.12, .08, 1, .99, gilt),
        (.08, .11, .95, .88, gold), (.11, .17, .88, .86, navy),
        (.17, .19, .75, .73, sky), (.19, .20, .68, .63, dark),
    ]:
        beam(name, p + axis*start*radius, p + axis*end*radius, r0*radius, r1*radius, finish, 48)
    for offset, size, depth, finish in [(.145,.61,.30,sky),(.312,.434,.19,glow),(.465,.22,.092,white)]:
        obj = ell(name, p + axis*offset*radius, (size*radius, size*radius, depth*radius), finish)
        obj.rotation_euler = axis.to_track_quat('Z', 'Y').to_euler()


def rib(name, s, points, finish=gold, underside=bronze):
    swept(name, [(x*s, y, z, w, h) for x,y,z,w,h in points], finish, underside)


def trace(s, points, width, finish=glow):
    tube("Phase line", [(x*s,y,z) for x,y,z in points], width, finish)


def observer():
    # A single, forward-looking lens suspended in a split gimbal.
    ell("Gimbal housing",(0,0,0),(.46,.58,.43),navy)
    lens("Survey optic",(0,-.455,.015),.456,(0,-1,.23))
    axis = Vector((0,-1,.23)).normalized()
    vertical = Vector((1,0,0)).cross(-axis).normalized()
    for angle in [0, 2.1, -2.1]:
        tick = Vector((0,-.455,.015)) + .051*axis + .448*(vertical*math.cos(angle)+Vector((math.sin(angle),0,0)))
        ell("Index",tick,(.048,.039,.043),gilt)
        ell("Light",tick+.032*axis,(.026,.018,.026),glow)
    swept("Lenticular carapace",[(0,-.44,.32,.23,.05),(0,-.24,.37,.44,.20),
           (0,.26,.27,.49,.31),(0,.58,.15,.23,.18),(0,.84,.16,.02,.03)],ivory,gold)
    swept("Crown seam",[(0,-.40,.46,.012,.01),(0,-.19,.54,.13,.050),
           (0,.33,.54,.105,.067),(0,.73,.26,.02,.018)],gold,bronze)
    diamond("Crown jewel",(0,-.055,.605),(.062,.13,.047),sky)
    for s in (-1,1):
        rib("Gyro arms",s,[(.11,-.34,-.39,.04,.03),(.39,-.22,-.37,.17,.12),(.55,.03,-.10,.19,.15),
             (.56,.22,.18,.18,.14),(.43,.54,.39,.115,.094),(.20,.92,.55,.005,.01)])
        rib("Scanner blade",s,[(.40,-.04,.035,.07,.05),(.61,.02,.22,.22,.12),(.84,.21,.36,.18,.11),
             (.975,.52,.49,.10,.084),(.99,.83,.54,.009,.01)],gilt,bronze)
        rib("Scanner infill",s,[(.49,-.001,.194,.02,.014),(.68,.076,.382,.178,.076),
             (.904,.32,.518,.122,.071),(.988,.718,.57,.007,.018)],blue,navy)
        rib("Ventral feeler",s,[(.27,-.39,-.78,.008,.007),(.35,-.25,-.64,.054,.046),
             (.5,.11,-.42,.103,.1),(.59,.31,-.10,.09,.11),(.48,.43,.14,.075,.056)],ivory,gold)
        trace(s,[(.315,-.34,.334),(.44,-.23,.27),(.49,-.018,.25)],.022)
        lens("Side joint",(s*.624,.091,-.012),.163,(s,-.38,.165))
    rib("Keel",1,[(0,-.21,-.3,.22,.13),(0,.14,-.46,.16,.1),(0,.36,-.69,.04,.085),
                    (0,.44,-.96,.01,.01)],blue,navy)


def oracle():
    # Long twin prongs leave a negative space around the hanging prism.
    swept("Engine nacelle",[(0,-.21,.05,.10,.04),(0,-.09,.10,.33,.21),
          (0,.47,.16,.43,.33),(0,.97,.27,.212,.17),(0,1.23,.46,.035,.036)],navy,dark)
    swept("Bridge",[(0,-.46,.16,.012,.01),(0,-.12,.265,.21,.115),
          (0,.31,.41,.30,.22),(0,.72,.438,.18,.12),(0,1.17,.49,.012,.01)],ivory,gold)
    swept("Azure sail",[(0,-.30,.26,.012,.01),(0,.14,.586,.119,.053),
          (0,.47,.59,.17,.11),(0,1.09,.73,.018,.01)],blue,navy)
    for s in (-1,1):
        rib("Crown divider",s,[(.058,-.22,.23,.03,.022),(.24,.11,.45,.073,.079),
             (.257,.49,.547,.085,.09),(.18,.91,.68,.057,.033),(.10,1.23,.83,.006,.013)],gold)
        rib("Pincer keel",s,[(.236,-1.44,-.31,.014,.01),(.56,-1.08,-.13,.16,.10),
             (.79,-.42,-.065,.219,.19),(.71,.17,.04,.23,.27),(.32,.52,.15,.21,.14),
             (.20,.90,.21,.071,.07)],blue,navy)
        rib("Golden leading edge",s,[(.171,-1.55,-.24,.006,.005),(.441,-1.29,-.117,.10,.070),
             (.756,-.89,.014,.185,.12),(.91,-.31,.062,.159,.185),(.77,.104,.226,.194,.174),
             (.49,.62,.316,.146,.117),(.43,1.151,.42,.009,.008)],gold)
        rib("Blade inset",s,[(.245,-1.46,-.207,.014,.008),(.601,-1.107,.006,.057,.039),
             (.863,-.613,.164,.083,.051),(.90,-.33,.24,.053,.039),(.843,-.158,.29,.011,.009)],ivory,gilt)
        rib("Shoulder pauldron",s,[(.854,-.346,.219,.015,.01),(.738,-.131,.318,.166,.096),
             (.529,.32,.419,.19,.107),(.486,.643,.429,.085,.071),(.568,.968,.553,.014,.007)],ivory,gold)
        rib("Aft rudder",s,[(.87,-.12,.026,.08,.048),(.977,.25,.067,.152,.11),
             (1.019,.584,.176,.127,.12),(.86,.916,.32,.06,.07),(.786,1.147,.529,.011,.009)],gilt,bronze)
        trace(s,[(.473,-1.045,-.094),(.584,-.756,-.003),(.602,-.379,.032),(.495,-.088,.116)],.028)
        trace(s,[(.42,.179,.465),(.604,-.037,.416),(.721,-.218,.372)],.018,blue)
        diamond("Wing emitter",(s*.661,-.040,.417),(.049,.105,.045),sky)
        rib("Prism claw",s,[(.046,-.83,-.218,.012,.009),(.25,-.62,-.135,.054,.055),
             (.32,-.326,-.00,.105,.092),(.189,-.05,.163,.117,.097)],gilt)
    ell("Revelation seed",(0,-.517,-.069),(.234,.27,.247),sky)
    diamond("Suspended prism",(0,-.58,-.032),(.185,.396,.269),glow)
    diamond("Highlight",(0,-.655,.148),(.066,.13,.101),white)


def polar(angle, radius, height):
    return (radius*math.sin(angle),-radius*math.cos(angle),height)


def orbit(name, start, end, radius, height, width, finish):
    tube(name,[polar(math.radians(start+(end-start)*i/20.),radius,height) for i in range(21)],width,finish)


def mothership():
    # A tri-radial command platform; each broad arm has an open hull split.
    for z, r, d, finish in [(-.18,.89,.18,dark),(-.041,.91,.13,blue),(.043,.84,.14,gold),
                            (.165,.73,.13,navy),(.21,.6,.12,ivory),(.30,.48,.12,bronze)]:
        beam("Central docking levels",(0,0,z-d/2),(0,0,z+d/2),r,r*.94,finish,64)
    for i in range(3):
        angle = 2*math.pi*i/3
        def blade(name, sections, finish, underside=bronze):
            swept(name,[(*polar(angle+math.radians(delta),r,z),w,h) for delta,r,z,w,h in sections],finish,underside)
        blade("Main landing arm",[(0,.22,.145,.29,.125),(0,.59,.04,.61,.208),
              (0,1.02,.004,.399,.212),(0,1.45,-.047,.24,.114),(0,1.689,-.04,.025,.045)],gold)
        blade("Lower hull",[(0,.498,-.158,.286,.174),(0,.84,-.171,.483,.216),
              (0,1.304,-.14,.218,.178),(0,1.532,-.11,.094,.06)],navy,dark)
        blade("Prismatic inset",[(0,.558,.217,.09,.059),(0,.885,.204,.206,.085),
              (0,1.276,.111,.163,.074),(0,1.612,-.013,.013,.015)],blue,navy)
        blade("Retaining spine",[(0,.583,.306,.08,.022),(0,.83,.282,.094,.081),
              (0,1.16,.221,.063,.056),(0,1.47,.067,.008,.007)],ivory,gold)
        for s in (-1,1):
            blade("Ivory buttress",[(s*33,.505,.19,.195,.118),(s*24,.74,.227,.257,.16),
                  (s*14,.99,.24,.125,.121),(s*6,1.38,.115,.054,.04),(s*3,1.577,.05,.009,.006)],ivory,gold)
            blade("Buttress rail",[(s*19,.574,.295,.033,.037),(s*23,.77,.38,.091,.064),
                  (s*16,.97,.352,.052,.052),(s*6,1.31,.209,.009,.021)],gold)
            blade("Outer crescent",[(s*60,1.165,-.021,.008,.008),(s*42,1.238,-.002,.145,.114),
                  (s*25,1.27,.076,.205,.161),(s*14,1.331,.12,.127,.124),
                  (s*3,1.675,.062,.06,.09),(0,1.794,.054,.01,.01)],gilt)
            blade("Violet engine wells",[(s*54,1.192,.056,.011,.015),(s*38,1.23,.124,.078,.062),
                  (s*24,1.30,.239,.104,.052),(s*16,1.331,.244,.03,.016)],blue,navy)
            diamond("Port light",polar(angle+math.radians(s*26),1.288,.298),(.056,.078,.056),glow)
        start = i*120+16
        orbit("Suspension loop",start,start+88,1.097,-.071,.036,sky)
        orbit("Bridge corona",start,start+88,.628,.29,.025,sky)
        blade("Aft fin",[(58,.51,.07,.115,.095),(60,.769,.15,.187,.142),
              (60,.946,.283,.112,.109),(60,1.093,.602,.016,.03)],gold)
        blade("Command fin",[(0,.442,.332,.063,.078),(0,.319,.488,.104,.151),
              (0,.231,.759,.051,.108),(0,.18,.965,.011,.027)],gilt)
    lens("Citadel dome",(0,0,.398),.384,(0,0,1))
    diamond("Khala crystal",(0,0,.692),(.226,.226,.317),blue)
    diamond("Pole",(0,0,.925),(.116,.116,.176),glow)


VIEWS = {"observer": (observer,(-4.89,-7.4,4.51)),
         "oracle": (oracle,(-4.82,-7.2,7.5)),
         "mothership": (mothership,(-3.15,-7.2,10.8))}


def render_studies(units, output):
    output = Path(output)
    output.mkdir(parents=True,exist_ok=True)
    if bpy.context.scene.world is None:
        bpy.context.scene.world = bpy.data.worlds.new("Support ship studio")
    settings = bpy.context.scene.view_settings
    settings.view_transform = "AgX"
    settings.look = "AgX - Medium High Contrast"
    settings.exposure = -.54
    for unit in units:
        build, direction = VIEWS[unit]
        render(unit, build, direction, output)


def rebuild(units, output=OUT):
    from render_protoss import rebuild as render_models
    render_models(units, output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("units", nargs="*")
    parser.add_argument("--output", default=OUT, type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    rebuild(args.units or FLEET_UNITS, args.output)
