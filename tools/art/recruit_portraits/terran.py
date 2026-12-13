"""Original Terran recruiting miniatures without corresponding unit models."""
import math
from mathutils import Vector
from studio import mat, ell, beam, loft, tube, box, plate, mesh
from protoss_machines import swept, panel

steel=mat('Human brushed steel','8093a8',.77,.33)
dark=mat('Human gunmetal','2f3c47',.68,.32)
rubber=mat('Human carbon pads','18262b',.2,.61)
blue=mat('Naval slate enamel','506c89',.59,.33)
white=mat('Hull markings','ced6cd',.42,.39)
red=mat('Viking oxblood','aa3f38',.54,.32)
amber=mat('Hazard yellow','e6a942',.45,.37)
glass=mat('Polarized flight glass','255c72',.72,.16)
glow=mat('Cockpit ice','81d7ee',.34,.20,.48)
lime=mat('Ghost vision phosphor','93f79e',.22,.15,1.4)
optic=mat('Mine ready sensor','ff6047',.27,.19,1.2)
cloak=mat('Recon weave','435c65',.09,.76)


def barrel(name,a,b,r,metal=dark):
    a,b=Vector(a),Vector(b);axis=(b-a).normalized()
    beam(name,a,b,r,r*.91,metal,16)
    beam(name+' lip',b-axis*.045,b,r*1.09,r*1.04,steel,16)
    beam(name+' dark aperture',b,b+axis*.006,r*.74,r*.70,rubber,16)


def agent():
    loft('Upper body',[(0,.02,.04,.28,.17),(0,.03,.21,.37,.22),(0,.015,.63,.48,.265),
              (0,.02,.93,.49,.22),(0,.02,1.07,.25,.16)],rubber,14,2,'Z')
    for s in [-1,1]:
        swept('Pectoral laminate',[(s*.10,-.14,1.12,.015,.025),(s*.28,-.22,.96,.18,.10),
                                  (s*.27,-.22,.76,.20,.10),(s*.15,-.21,.54,.095,.045)],blue,dark)
        loft('Pauldrons',[(s*.486,.009,.667,.12,.135),(s*.514,.012,.735,.19,.182),
              (s*.515,.007,.813,.198,.207),(s*.490,-.005,.936,.205,.196),
              (s*.450,-.012,.99,.149,.127)],blue,10,1,'Z')
        loft('Shoulder band',[(s*.501,-.006,.727,.160,.166),(s*.514,-.006,.757,.195,.192),
                              (s*.514,-.006,.789,.198,.202)],dark,10,1,'Z')
        tube('Plate boundary',[(s*.406,-.178,.861),(s*.507,-.197,.837),
                               (s*.622,-.17,.84),(s*.676,-.112,.864)],.015,steel)
        ell('Upper sleeve',(s*.517,-.011,.645),(.186,.182,.24),cloak,rot=(0,s*.18,0))
        box('Shoulder badge',(s*.495,-.113,.861),(.238,.167,.187),blue,.06,rot=(.15,s*.20,s*.25))
        beam('Forearm',(s*.544,-.008,.526),(s*.418,-.291,.473),.156,.124,dark)
        tube('Torso ranures',[(s*.07,-.213,.48),(s*.19,-.22,.46),(s*.31,-.154,.51)],.027,steel)
    # Interlocking vest panels follow the rib cage beneath the forward gun.
    for s in (-1,1):
        plate('Chest ballistic plate',[(s*.032,-.276,.983),(s*.252,-.250,1.023),
              (s*.405,-.198,.90),(s*.328,-.262,.744),(s*.079,-.291,.713)],.067,blue,.032)
        plate('Inset pectoral scale',[(s*.081,-.310,.934),(s*.247,-.289,.95),
              (s*.326,-.275,.891),(s*.266,-.303,.833),(s*.082,-.322,.846)],.026,dark,.012)
        for i in range(3):
            z=.735-i*.091
            plate('Segmented belly plate',[(s*.045,-.249,z),(s*.25,-.244,z+.022),
                  (s*.303,-.217,z-.041),(s*.130,-.27,z-.079),(s*.038,-.270,z-.057)],.043,blue,.014)
        plate('Armoured shoulder cap',[(s*.384,-.161,.984),(s*.531,-.153,.991),
              (s*.627,-.112,.911),(s*.657,-.110,.784),(s*.551,-.184,.779),
              (s*.441,-.198,.861)],.062,steel,.032)
        plate('Shoulder cloth marking',[(s*.497,-.195,.926),(s*.545,-.187,.928),
              (s*.605,-.152,.868),(s*.573,-.176,.85)],.017,blue,.01)
    tube('Throat comms',[(-.12,-.22,1.22),(-.17,-.257,1.11),(-.11,-.285,1.03)],.023,steel)
    loft('Neck gaiter',[(0,0,.94,.21,.17),(0,-.018,1.175,.238,.185),(0,0,1.26,.185,.18)],cloak,16,2,'Z')
    loft('Sniper cowl',[(0,.024,1.10,.133,.143),(0,.034,1.22,.255,.244),(0,.034,1.49,.288,.288),
                         (0,.045,1.65,.270,.255),(0,.07,1.76,.186,.193),(0,.086,1.79,.06,.067)],cloak,20,2,'Z')
    ell('Face mask',(0,-.169,1.432),(.223,.146,.228),dark)
    swept('Brow guard',[(0,-.329,1.507,.039,.020),(0,-.263,1.588,.22,.075),
                         (0,-.105,1.693,.23,.08),(0,.055,1.74,.16,.085)],blue,dark)
    # The rigid split rebreather and brow leave a single narrow targeting visor.
    mask=loft('Lower mask armour',[(0,-.252,1.243,.058,.039),(0,-.254,1.307,.122,.064),
                (0,-.252,1.394,.177,.065),(0,-.249,1.428,.171,.042)],blue,10,1,'Z')
    for s in [-1,1]:
        panel(mask,[(s*.026,1.290),(s*.084,1.307),(s*.126,1.387),(s*.040,1.376)],dark,steel,True)
        plate('Reinforced brow',[(s*.006,-.359,1.507),(s*.030,-.352,1.558),(s*.172,-.319,1.551),
                                 (s*.195,-.298,1.521),(s*.071,-.355,1.502)],.023,blue,.01)
        ell('Orbit socket',(s*.088,-.283,1.487),(.099,.056,.073),rubber,rot=(0,s*.18,0))
        ell('Ghost night sight',(s*.09,-.334,1.492),(.063,.032,.026),lime,rot=(0,s*.18,0))
        swept('Respirator cheek',[(s*.035,-.299,1.318,.03,.018),(s*.124,-.281,1.379,.063,.044),
                                 (s*.183,-.216,1.459,.065,.052)],steel)
        for k in range(3):
            tube('Mask vent',[(s*.037,-.311,1.353-k*.026),(s*.085,-.297,1.362-k*.025)],.009,rubber)
    ell('Rangefinder',(0,-.287,1.583),(.039,.035,.032),glass)
    for s in [-1,1]:
        plate('Stealth helmet frame',[(s*.153,-.257,1.555),(s*.222,-.201,1.536),
              (s*.223,-.199,1.391),(s*.143,-.260,1.320),(s*.122,-.276,1.353),
              (s*.168,-.265,1.427)],.025,blue,.014)
        tube('Hood edge stitching',[(s*.198,-.194,1.622),(s*.247,-.160,1.522),
                                  (s*.240,-.147,1.40),(s*.224,-.122,1.33)],.011,steel)
    box('Earpiece bracket',(.245,-.052,1.45),(.044,.133,.131),dark,.017)
    box('Comms inset',(.269,-.063,1.446),(.010,.097,.075),steel,.009)
    beam('Sight rangefinder',(.195,-.168,1.51),(.195,-.31,1.51),.040,.037,blue,10)
    beam('Sight lamp',(.195,-.311,1.51),(.195,-.319,1.51),.028,.025,glass,10)
    box('Lower harness',(0,-.171,.261),(.61,.115,.108),blue,.018)
    for s in [-1,1]:
        box('Field pouch',(s*.200,-.226,.304),(.148,.095,.18),dark,.025)
        box('Pouch closure',(s*.2,-.267,.329),(.137,.047,.067),blue,.014)
    box('Belt clasp',(0,-.238,.26),(.097,.044,.080),steel,.011)

    for s in [-1,1]:
        swept('Cowl fold',[(s*.10,.117,1.71,.02,.026),(s*.23,.136,1.39,.065,.077),
                          (s*.24,.172,1.16,.094,.07),(s*.39,.201,.92,.17,.085),
                          (s*.50,.18,.63,.11,.05)],cloak,dark)

    a=Vector((-.64,-.348,.50)); b=Vector((1.06,-.53,.92)); axis=(b-a).normalized()
    def p(t):return a.lerp(b,t)
    receiver=box('Marksman action',p(.48),(.163,.174,.57),dark,.04)
    receiver.rotation_euler=axis.to_track_quat('Z','Y').to_euler()
    butt=box('Adjustable stock',p(.17),(.137,.19,.40),blue,.051)
    butt.rotation_euler=receiver.rotation_euler
    barrel('Rifle barrel',p(.59),b,.056)
    barrel('Suppressor',p(.82),b+axis*.075,.082)
    barrel('Combat optic',p(.42)+Vector((0,.039,.126)),p(.64)+Vector((0,.039,.126)),.06,blue)
    for t in [.40,.48,.59,.67]:
        pos=p(t)
        beam('Breech ring',pos-axis*.014,pos+axis*.014,.087,.087,steel,10)
    for t in [.74,.79,.86,.95]:
        ax=p(t); beam('Fore-end guards',ax-axis*.018,ax+axis*.018,.087,.082,blue,8)
    for s in [-1,1]:
        box('Armour fastening',(s*.36,-.185,.825),(.059,.032,.105),steel,.009,rot=(0,s*.35,0))
        for z in [.606,.645,.688]:
            box('Carrier webbing',(s*.236,-.266,z),(.108,.025,.027),dark,.007,rot=(0,s*.17,0))
    for t in [.29,.64]:
        grip=p(t)
        elbow=Vector((-.50 if t<.4 else .51,-.08,.428 if t<.4 else .468))
        beam('Guarded forearm',elbow,grip+Vector((0,.035,-.042)),.117,.069,blue,10)
        pos=grip+Vector((-.015,-.083,-.037))
        ell('Armored glove',pos,(.085,.063,.079),rubber)
        for k in range(3):
            ell('Knuckle guard',pos+Vector((.012*k,-.054,.022*k-.016)),(.033,.029,.038),steel)


def widow_mine():
    ochre=mat('Mine industrial bronze','b88d53',.66,.35)
    for s in [-1,1]:
        for front in [-1,1]:
            a=Vector((s*.36,front*.23,.48));b=Vector((s*.70,front*.47,.53));c=Vector((s*.82,front*.65,.09))
            beam('Walking spindle',a,b,.116,.105,steel,18)
            ell('Rotating gear',b,(.113,.127,.124),rubber)
            swept('Burrowing claw',[(*b,.11,.085),(*b.lerp(c,.32),.14,.12),(*b.lerp(c,.83),.067,.058),
                                   (s*.94,front*.72,.045,.015,.015)],ochre,dark)
            beam('Leg bolt',b-Vector((s*.10,0,0)),b+Vector((s*.115,0,0)),.060,.055,steel,10)
    loft('Armored drum',[(0,0,.27,.36,.31),(0,0,.32,.50,.43),(0,0,.54,.60,.51),
                         (0,.015,.75,.52,.45),(0,.05,.79,.38,.35)],dark,14,1,'Z')
    for s in [-1,1]:
        swept('Articulated carapace',[(s*.19,-.48,.55,.033,.063),(s*.36,-.30,.66,.14,.15),
                                    (s*.44,.01,.69,.15,.17),(s*.38,.30,.65,.16,.16),(s*.27,.47,.54,.06,.055)],ochre)
        for y in [-.21,-.05,.13]:
            tube('Hazard chevron',[(s*.50,y,.71),(s*.46,y-.043,.78),(s*.39,y-.07,.82)],.023,rubber)
    # The compact missile is visibly cradled inside the two upturned shell doors.
    a=Vector((-.04,.03,.53));b=Vector((.095,-.085,1.18));ax=(b-a).normalized()
    beam('Warhead silo',a,b,.19,.15,white,20)
    beam('Missile band',b-ax*.12,b-ax*.06,.17,.16,amber,20)
    beam('Red nose cone',b-ax*.035,b+ax*.21,.16,.015,red,20)
    for s in [-1,1]:
        plate('Open silo cover',[(s*.16,-.22,.69),(s*.19,.31,.70),(s*.32,.26,1.01),(s*.29,-.15,1.04)],.065,dark,.029)
    for s in [-1,1]:
        plate('Lower mine skirt',[(s*.45,-.33,.486),(s*.48,-.21,.385),(s*.56,.09,.404),(s*.56,.16,.52)],.053,blue,.019)
        beam('Hip piston flex',(s*.45,-.18,.41),(s*.66,-.38,.47),.052,.046,steel,14)
        box('Silo latch',(s*.26,-.16,.81),(.073,.12,.042),amber,.016,rot=(0,s*.31,0))
    box('Sensor bar',(0,-.467,.58),(.35,.105,.13),steel,.04)
    for x in [-.094,.0,.094]:
        ell('Armed sensor',(x,-.521,.586),(.037,.022,.036),optic)


def engine_case(x):
    # The Viking's paired armoured nacelles have deep box inlets and segmented shoulders.
    rings=[(-.879,.151,.086,.42),(-.846,.181,.12,.427),(-.60,.206,.144,.445),
           (-.28,.214,.158,.45),(.50,.203,.143,.458),(.825,.15,.123,.439)]
    profile=[(-.72,-1),(.72,-1),(1,-.58),(1,.55),(.64,1),(-.64,1),(-1,.55),(-1,-.58)]
    verts=[(x+a*w,y,z+b*h) for y,w,h,z in rings for a,b in profile]
    faces=[tuple(range(8))];tags=[0]
    for i in range(len(rings)-1):
        for j in range(8):
            a=i*8+j;b=i*8+(j+1)%8;faces.append((a,b,b+8,a+8))
            tags.append(1 if j in (2,3,5) and i in (2,3) else 0)
    faces.append(tuple(range(len(verts)-8,len(verts))));tags.append(0)
    shell=mesh('Viking split engine plating',verts,faces,blue,False)
    shell.data.materials.append(red)
    for f,k in zip(shell.data.polygons,tags):f.material_index=k
    from studio import rounded
    rounded(shell,.020)
    for i,y in enumerate([-.56,-.22,.12,.45]):
        panel(shell,[(x-.10,y-.091),(x+.092,y-.091),(x+.126,y+.06),(x+.074,y+.089),(x-.094,y+.08)],
              red if i in (0,1) else blue,dark)
    box('Air intake',(x,-.885,.430),(.277,.035,.120),rubber,.019)
    for dx in [-.093,-.03,.034,.096]:
        box('Intake guides',(x+dx,-.912,.426),(.021,.066,.100),steel,.008)
    for j in range(2):
        beam('Thrust drum',(x+.075*(j*2-1),.70,.44),(x+.075*(j*2-1),.99,.43),.105,.080,dark,12)
    return shell


def wing(name,plan,z,thickness,color,bevel=.025):
    return plate(name,[(x,y,z+(0.04 if y>0 else 0)) for x,y in plan],thickness,color,bevel)


def canopy(y,z,sx,sy,sz):
    ell('Canopy rim',(0,y,z),(sx*1.11,sy*1.06,sz*.89),steel)
    ell('Flight canopy',(0,y-.017,z+.035),(sx,sy,sz),glass)
    for s in [-1,1]:
        tube('Windshield frame',[(s*sx*.22,y-sy*.94,z+.076),(s*sx*.72,y-sy*.44,z+sz*.72),
                                 (s*sx*.83,y+sy*.30,z+sz*.63)],.019,steel)


def viking():
    swept('Viking fuselage',[(0,-1.28,.37,.077,.034),(0,-1.02,.43,.20,.12),
                             (0,-.56,.47,.31,.20),(0,-.15,.48,.34,.24),
                             (0,.62,.44,.26,.21),(0,1.01,.43,.14,.13)],blue,dark)
    canopy(-.52,.614,.205,.41,.16)
    for s in [-1,1]:
        plan=[(s*.20,-.44),(s*.46,-.31),(s*1.13,.32),(s*1.18,.63),
              (s*.79,.49),(s*.55,.52),(s*.31,.72)]
        wing('Armored swept wing',plan,.424,.09,red)
        wing('Wing stripe',[(s*.70,.04),(s*.77,.09),(s*.98,.47),(s*.88,.43)],.486,.018,white,.009)
        engine_case(s*.487)
        wing('Forward canard',[(s*.53,-.58),(s*.775,-.53),(s*.877,-.30),(s*.716,-.35),(s*.543,-.37)],.454,.057,blue,.019)
        box('Canard insignia',(s*.74,-.453,.495),(.094,.048,.015),white,.005)
        box('Obsidian inlet',(s*.47,-.692,.463),(.275,.18,.162),dark,.04)
        barrel('Wingtip cannon',(s*.94,.33,.33),(s*.94,-.48,.32),.061)
        for j in range(3):
            box('Engine radiator',(s*.483,-.02+.115*j,.611),(.208,.047,.026),rubber,.008)
        plate('Canted tail',[(s*.40,.53,.48),(s*.53,1.01,.48),(s*.66,1.11,.89),(s*.62,.89,.89)],.047,blue,.020)
        barrel('Nacelle chin gun',(s*.493,-.63,.337),(s*.493,-1.022,.32),.060)
        for j in range(2):
            box('Wing linkage',(s*.66,.26+.16*j,.49),(.106,.067,.064),steel,.016,rot=(0,0,-s*.31))
    box('Dorsal brake',(0,.55,.641),(.27,.42,.058),dark,.035)



def raven():
    silver = mat('Drone pearl alloy','b7c4d2',.58,.34)
    iris = mat('Ruby scan lens','f0190a',.25,.18,.91)
    # The central shell bridges two independent, open-ring lift fans.
    loft('Dorsal keel',[(0,-1.12,.32,.12,.11),(0,-.93,.36,.34,.25),
         (0,-.38,.45,.36,.31),(0,.46,.54,.33,.27),(0,.92,.50,.26,.18),
         (0,1.18,.54,.12,.11)],dark,12,1)
    swept('Prow',[(0,-1.27,.49,.20,.05),(0,-.84,.60,.38,.14),
          (0,-.36,.66,.38,.19),(0,.28,.70,.31,.14),(0,.76,.63,.13,.09)],silver,blue)
    swept('Spine',[(0,-1.19,.53,.07,.04),(0,-.68,.75,.12,.067),
          (0,-.15,.83,.18,.075),(0,.44,.80,.19,.044),(0,.68,.73,.13,.045)],blue,dark)
    for i in range(3):
        box('Dorsal vents',(0,.04+i*.11,.891),(.209,.067,.046),rubber,.018)
    plate('Nav stripe',[(-.05,-.97,.673),(.05,-.97,.673),(.088,-.48,.849),(-.088,-.48,.849)],.018,amber,.009)
    box('Receiver',(0,.63,.74),(.38,.57,.14),blue,.06)
    for i in range(4):
        box('Cross vent',(0,.49+.097*i,.81),(.28,.05,.035),rubber,.015)
    # Suspended gimbal below the nose, with a large red glass aperture.
    ell('Gimbal',(0,-1.07,.31),(.32,.29,.286),rubber)
    for y,r,c in [(-1.27,.257,steel),(-1.32,.224,dark),(-1.35,.181,rubber)]:
        beam('Lens ring',(0,y+.04,.323),(0,y-.034,.323),r,r*.98,c,32)
    ell('Eye',(0,-1.375,.323),(.159,.077,.159),iris)
    ell('Ghost reflection',(-.039,-1.444,.375),(.043,.014,.04),white)
    for s in [-1,1]:
        x = .93*s
        wing('Armoured arch',[(s*.16,-.62),(s*.515,-.27),(s*.511,.51),
              (s*.434,.72),(s*.21,.64)],.45,.17,blue)
        plate('Forked rudder',[(s*.21,.37,.60),(s*.32,.85,1.075),(s*.36,1.25,1.13),
              (s*.29,1.16,.76),(s*.28,.89,.5)],.075,silver)
        plate('Rudder tip',[(s*.321,.854,1.077),(s*.361,1.25,1.135),
              (s*.351,1.24,1.03),(s*.301,.755,.988)],.084,blue,.009)
        box('Pylon',(s*.335,-.873,.4),(.11,.53,.23),blue,.038,(-.30,0,0))
        ell('Side pivot',(s*.31,-1.069,.32),(.072,.147,.133),steel)
        box('Cooling duct',(s*.373,-.728,.537),(.077,.299,.147),blue,.021,(.32,0,0))
        for j in range(3):
            box('Side intake',(s*.411,-.816+j*.072,.509+j*.02),(.028,.038,.095),rubber,.008,(.32,0,0))
        plate('Tail stripe',[(s*.308,.80,1.02),(s*.349,1.24,1.055),
              (s*.343,1.223,.995),(s*.293,.737,.961)],.09,red,.008)
        beam('Repeater',(s*.335,-.93,.39),(s*.335,-.75,.76),.043,.035,dark)
        beam('Whisker',(s*.335,-.75,.76),(s*.335,-.68,.92),.024,.016,steel)
        # Concentric lips with an exposed turbine and a chamfered, segmented rim.
        def ring(name, r, width, z, depth, color, start=0, span=math.tau):
            count = max(4, round(48*span/math.tau))
            points = []
            for i in range(count+1):
                a = start + span*i/count
                for radius,h in [(r,-depth),(r,depth*.33),(r-.035,depth),
                                 (r-width+.022,depth),(r-width,depth*.48),(r-width,-depth)]:
                    points.append((x+radius*math.cos(a),.04+radius*math.sin(a),z+h))
            faces = [(i*6+j, i*6+(j+1)%6, i*6+(j+1)%6+6, i*6+j+6)
                     for i in range(count) for j in range(6)]
            faces += [tuple(range(6)), tuple(range(count*6,count*6+6))]
            mesh(name,points,faces,color,False)
        beam('Jet basket',(x,.04,.19),(x,.04,.46),.38,.48,rubber,48)
        ring('Engine cowling',.554,.137,.461,.175,dark)
        ring('Intake lip',.455,.058,.59,.044,steel)
        for i in range(6):
            ring('Clamshell segment',.582,.127,.54,.136,silver if i%3 else blue,
                 i*math.pi/3+.02,math.pi/3-.04)
        for i in range(12):
            a = i*math.pi/6
            def blade(r, offset, z):
                return (x+math.cos(a+offset)*r, .04+math.sin(a+offset)*r, z)
            plate('Turbine blade',[blade(.088,0,.532),blade(.414,.25,.515),
                  blade(.41,.57,.476),blade(.102,.55,.493)],.021,steel,.006)
        ell('Hub',(x,.04,.521),(.146,.146,.113),blue)
        ell('Hub cap',(x,.04,.598),(.083,.083,.061),silver)
        for i in range(4):
            angle = (i+.5)*math.pi/2
            xx = x + .51*math.cos(angle)
            yy = .04 + .51*math.sin(angle)
            box('Engine clasp',(xx,yy,.676),(.104,.114,.038),blue,.011,(0,0,angle))
            box('Clasp collar',(xx,yy,.696),(.106,.051,.017),amber,.004,(0,0,angle))
        box('Navigation light',(x,-.534,.54),(.18,.055,.063),glow,.022)
        for i in range(3):
            box('Shoulder grille',(s*.287,-.39+i*.144,.716),(.091,.063,.027),dark,.016,(0,s*.70,0))



def herc():
    copper = mat('HERC construction orange','de6324',.47,.33)
    oxide = mat('HERC primer','803722',.53,.36)
    visor = mat('Rescue visor','39cdff',.35,.20,1.75)
    # A broad, low-slung industrial lifter with a dark articulated waist.
    box('Support frame',(0,.13,1.19),(.85,.59,.74),dark,.155)
    ell('Harness',(0,0,.92),(.44,.31,.33),rubber)
    loft('Chest cradle',[(0,0,.97,.24,.22),(0,0,1.14,.47,.35),
              (0,.02,1.44,.57,.41),(0,.085,1.67,.54,.35),
              (0,.10,1.72,.28,.24)],steel,12,1,'Z')
    for i in range(3):
        z = .902 + .093*i
        box('Belly band',(0,-.244,z),(.512+i*.033,.146,.091),blue,.031)
    box('Waist clasp',(0,-.328,.917),(.199,.101,.104),steel,.022)
    for s in [-1,1]:
        # A staggered stance keeps the near boot clear of the grapnel.
        hip=(s*.237,.019,.89)
        knee=(s*.354,-.08-s*.214,.552)
        x,y,z=(s*.402,.051-s*.30,.236)
        beam('Thigh',hip,knee,.154,.181,dark)
        box('Hip skirt',(s*.352,-.031-s*.1,.793),(.194,.287,.285),blue,.061,(0,-s*.36,0))
        beam('Greave',(x,y,z),knee,.171,.165,steel)
        box('Hydraulic boot',(x,y-.112,.151),(.412,.58,.249),dark,.081)
        box('Sole',(x,y-.118,.056),(.422,.61,.104),rubber,.036)
        for i in range(3):
            box('Tread',(x+(i-1)*.12,y-.427,.05),(.091,.042,.083),steel,.018)
        box('Toe cap',(x,y-.252,.187),(.427,.356,.165),blue,.062)
        box('Knee pad',(knee[0],knee[1]-.138,knee[2]),(.303,.169,.279),copper,.064,(-.21,0,0))
        for i in range(2):
            box('Knee notch',(knee[0],knee[1]-.213,knee[2]-.047+i*.046),(.168,.026,.02),oxide,.006,(-.21,0,0))
        beam('Ankle hub',(x,y,z),(x+s*.205,y,z),.111,.101,rubber)
        beam('Ankle hub bolt',(x+s*.183,y,z),(x+s*.221,y,z),.07,.069,steel)
        box('Backpack tower',(s*.343,.321,1.51),(.256,.312,.815),blue,.069)
        box('Cap',(s*.343,.321,1.892),(.262,.316,.151),steel,.049)
        for j in range(3):
            box('Tower intake',(s*.343,.225+j*.082,1.97),(.156,.054,.026),rubber,.008)
        tube('Harness return',[(s*.257,.187,1.495),(s*.39,.29,1.797),
              (s*.528,.082,1.53)],.042,rubber)
        plate('Chest plate',[(s*.017,-.42,1.47),(s*.394,-.319,1.58),
              (s*.475,-.291,1.412),(s*.32,-.339,1.222),
              (s*.121,-.391,1.185),(s*.016,-.423,1.306)],.087,copper,.032)
        box('Rescue stripe',(s*.216,-.415,1.383),(.278,.044,.075),white,.012,(0,-s*.29,s*.257))
        tube('Chest trim',[(s*.124,-.389,1.179),(s*.306,-.347,1.221),(s*.417,-.292,1.335)],.025,dark)
        for j in range(2):
            box('Collar vent',(s*(.131+j*.051),-.417,1.288+j*.017),(.023,.027,.054),oxide,.009)
        # Rounded layered pauldrons with hazard bands over the outer shoulder.
        x=s*.601
        ell('Shoulder socket',(x,.02,1.396),(.272,.256,.28),dark)
        for z,w,h,c in [(1.384,.296,.164,oxide),(1.462,.32,.175,steel),(1.569,.322,.27,copper)]:
            loft('Mantle',[(x,.017,z-.113,w,.32),(x,.017,z-.047,w*1.05,.351),
                  (x,.023,z+h*.48,w,.328),(x,.026,z+h*.69,.182,.239),
                  (x,.027,z+h*.71,.119,.142)],c,10,1,'Z')
        for i in range(2):
            tube('Safety stripe',[(s*(.63+i*.085),-.293,1.51),
                  (s*(.573+i*.088),-.273,1.641),(s*(.554+i*.088),-.194,1.715),
                  (s*(.554+i*.088),-.06,1.749)],.028,white)
        beam('Arm',(s*.59,.014,1.458),(s*.691,-.034,1.02),.183,.17,rubber)
        beam('Deltoid guard',(s*.621,.017,1.35),(s*.67,-.024,1.115),.203,.193,blue,10)
    # The dark, recessed face and bright slit remain visible at button size.
    ell('Neck seal',(0,-.20,1.548),(.333,.286,.206),rubber)
    ell('Helmet',(0,-.156,1.674),(.255,.26,.273),copper)
    box('Helmet brow',(0,-.347,1.787),(.441,.211,.155),copper,.063)
    box('Brow trim',(0,-.428,1.792),(.384,.072,.051),blue,.024)
    tube('Helmet marking',[(0,.002,1.893),(0,-.142,1.95),(0,-.281,1.912),(0,-.397,1.855)],.038,white)
    box('Mask',(0,-.36,1.653),(.428,.208,.26),dark,.091)
    box('Obsidian faceplate',(0,-.443,1.718),(.392,.09,.129),rubber,.043)
    box('Luminous visor',(0,-.491,1.724),(.313,.043,.062),visor,.021)
    for s in [-1,1]:
        box('Jaw plate',(s*.158,-.425,1.606),(.094,.121,.097),steel,.031)
        beam('Headset',(s*.179,-.189,1.689),(s*.285,-.189,1.689),.136,.105,blue)
    for j in [-1,0,1]:
        box('Breather intake',(j*.043,-.469,1.61),(.023,.021,.076),rubber,.009)
    # A clenched arm on the far side balances the large grapple in silhouette.
    beam('Elbow sleeve',(.69,-.023,1.033),(.746,-.523,1.096),.184,.147,steel)
    box('Forearm gauntlet',(.718,-.306,1.099),(.398,.411,.348),copper,.093)
    box('Fist',(.735,-.596,1.04),(.334,.238,.304),rubber,.09)
    for i in range(4):
        box('Knuckle',(.607+i*.08,-.693,1.081),(.076,.12,.165),steel,.026)
    elbow=Vector((-.65,-.051,1.058))
    palm=Vector((-.99,-.688,1.101))
    axis=(palm-elbow).normalized()
    for t,r,q,c in [(0,.165,.211,steel),(.23,.214,.246,copper),(.45,.23,.224,oxide),
                    (.60,.24,.254,copper),(.80,.254,.252,dark),(.94,.249,.241,steel)]:
        a=elbow.lerp(palm,t)
        beam('Grapple drum',a,a+axis*.15,r,q,c,16)
    ell('Cable boss',palm+axis*.113,(.19,.124,.194),rubber)
    for j in range(3):
        a=2*math.pi*j/3+.97
        radial=Vector((math.cos(a),0,math.sin(a)))
        p=palm+radial*.181
        mid=p+axis*.27+radial*.141
        end=p+axis*.493+radial*.108
        tip=p+axis*.625-radial*.071
        ell('Knuckle lug',p,(.103,.113,.11),dark)
        beam('Grapple shank',p,mid,.092,.078,amber,8)
        beam('Jaw shoulder',mid,end,.084,.072,white,8)
        beam('Hook tip',end,tip,.073,.009,steel,8)


BUILDERS={'agent':agent,'widow_mine':widow_mine,'viking':viking,'raven':raven,'herc':herc}
