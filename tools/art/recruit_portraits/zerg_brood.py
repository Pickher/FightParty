"""Sculpted brood portraits, facing +X in the Swarm studio."""
from math import cos, sin, pi, sqrt


def queen(a):
    # The egg-bearing abdomen sits low, leaving open space above the walking legs.
    a.ell("abdomen", (-.44,0,.68), (.91,.49,.51), "skin", (0,-.16,0))
    a.tube("arched thorax", [(-.26,0,.68),(.12,0,.83),(.27,0,1.18),(.22,0,1.43),(.47,0,1.65)],
           [.39,.34,.245,.36,.24], "dark")
    for i in range(4):
        x=-1.01+i*.27
        a.plate("abdominal saddle", (x,0,.94+.083*i), (.39,.39+.047*i,.25), "shell", (0,-.14,0))
    for s in (-1,1):
        for x,y,z,r in [(-.92,.35,.66,.18),(-.65,.46,.70,.205),(-.34,.49,.73,.18)]:
            a.ell("transfusion gland", (x,s*y,z), (r,r*.74,r*1.1), "aqua")
            a.plate("gland cap", (x,s*(y-.047),z+.14), (.22,r,.15), "ridge", (-s*.7,-.21,0))
        for i,(x,kx,ky,kz,tx,ty) in enumerate([
                (.22,.49,.84,.98,.84,.97),(-.18,-.28,.98,.73,-.35,1.19),(-.63,-1.02,.68,.79,-1.33,.74)]):
            a.leg("stilt", (x,s*.28,.66), (kx,s*ky,kz), (tx,s*ty,.20), (tx+.12,s*ty,.006), .152-i*.012)
            a.plate("knee spur", (kx,s*ky,kz+.03), (.17,.14,.163), "ridge", (-s*.45,.21,.24*s))
            a.fang("spur",[(kx,s*ky,kz+.12),(kx-.16,s*(ky+.11),kz+.28)],.063)
        for i in range(4):
            z=.90+i*.154
            a.tube("rib", [(.04,s*.17,z+.09),(.30,s*.32,z+.046),(.48,s*.21,z+.03),(.55,s*.016,z-.04)],
                   [.085,.093,.078,.023],"bone" if i==2 else "ridge")
        # Paired dorsal crescents arch outside the crown.
        a.tube("dorsal spar",[(.12,s*.17,1.38),(-.26,s*.49,1.59),(-.5,s*.87,1.97),(-.39,s*1.02,2.27)],
               [.18,.158,.116,.097],"shell")
        a.ell("mantis hinge",(-.4,s*1.01,2.27),(.185,.128,.185),"ridge")
        a.tube("scythe", [(-.48,s*1.01,2.18),(-.21,s*1.08,2.48),(.23,s*1.10,2.59),(.68,s*1.07,2.44),
                           (1.04,s*1.02,2.14),(1.24,s*.98,1.81)],
               [.081,.178,.144,.101,.067,.001],"bone",.49)
        a.fang("elbow thorn", [(-.42,s,2.32),(-.64,s*1.03,2.55),(-.81,s*1.01,2.61)],.096,"ridge")
        a.tube("blade saddle", [(-.50,s*1.02,2.22),(-.23,s*1.08,2.55),(.03,s*1.095,2.67),(.29,s*1.10,2.71)],
               [.103,.133,.087,.002],"ridge",.71)
        a.plate("shoulder", (.16,s*.33,1.49), (.25,.216,.23), "shell", (s*.57,.11,.1*s))
        a.tube("lower arm",[(.18,s*.34,1.47),(.27,s*.55,1.20),(.51,s*.66,1.04),(.86,s*.62,1.20)],
               [.118,.106,.092,.13],"shell")
        a.fang("claw",[(.76,s*.64,1.16),(.99,s*.62,1.31),(1.25,s*.55,1.24),(1.42,s*.43,.99)],.111)
        a.fang("claw thumb",[(.84,s*.59,1.16),(1.09,s*.54,1.04),(1.22,s*.46,1.07)],.079)
    # A fluted skull with paired, ivory-tipped crown prongs.
    a.ell("face",(.57,0,1.78),(.34,.261,.324),"skin",(0,.24,0))
    a.plate("royal brow",(.48,0,1.914),(.449,.355,.215),"ridge",(0,.43,0))
    a.tube("median crest",[(.87,0,1.83),(.54,0,2.11),(.24,0,2.33),(.05,0,2.56)],
           [.035,.099,.066,.001],"bone",.76)
    for s in (-1,1):
        for i in range(3):
            y=.18+i*.088
            tip=(-.24+i*.18,s*(y+.17),2.58-i*.267)
            a.tube("temple flange",[(.72,s*.16,1.94),(.36,s*y,2.1-.098*i),
                                    (.004+i*.13,s*(y+.10),2.23-.17*i),tip],
                   [.062,.146,.112,.001],"shell" if i==1 else "ridge",.69)
            a.fang("crown",[(.005+i*.13,s*(y+.107),2.23-.17*i),
                            (-.17+i*.16,s*(y+.165),2.46-.25*i),tip],.082)
        a.ell("eye socket",(.79,s*.178,1.826),(.157,.079,.083),"dark",(0,.4,s*-.46))
        a.ell("eye",(.812,s*.207,1.827),(.121,.061,.052),"aqua",(0,.38,s*-.46))
        a.tube("mandible",[(.53,s*.244,1.75),(.72,s*.262,1.62),(.89,s*.154,1.54),(.98,s*.075,1.65)],
               [.074,.092,.051,.003],"bone",.61)
        a.ell("jaw",(.797,s*.08,1.674),(.145,.081,.097),"obsidian",(0,.49,0))


def overseer(a):
    # A heavy floating air sac above trailing feelers. Offset the lens so the
    # iris turns slightly outward from the head, toward the viewer.
    a.ell("mantle", (-.12,0,1.18), (1.04,.78,.79),"dark")
    a.ell("air bladder", (-.25,0,1.17), (.97,.797,.62),"rust",(0,-.18,0))
    for x,z,w in [(-.76,1.56,.56),(-.38,1.74,.72),(.03,1.80,.75),(.38,1.71,.56)]:
        a.plate("nuchal shield", (x,0,z), (.48,w,.335), "shell", (0,-.12,0))
        a.plate("spinal keel", (x-.04,0,z+.255), (.36,.114,.136), "ridge", (0,.17,0))
    a.tube("tail fan", [(-.9,0,1.38),(-1.26,0,1.41),(-1.55,0,1.57),(-1.83,0,1.83)],
           [.346,.22,.125,.002], "ridge",.85)
    for s in (-1,1):
        for i,(x,y,z,r) in enumerate([(-.75,.52,1.27,.32),(-.4,.69,1.32,.375),(.00,.71,1.32,.38),(.36,.60,1.36,.29)]):
            a.ell("respiratory sac", (x,s*y,z), (r*.88,r*.67,r), "skin")
            a.plate("lateral shell", (x,s*y,z+.252), (r*1.19,r*.924,.203),"ridge" if i%2 else "shell",
                    (-s*.78,.11,s*.15))
            a.ell("spiracle", (x-.03,s*(y+r*.645),z+.006), (.069,.041,.097),"dark",(0,-.52,0))
            a.ell("compound ocellus", (x-.03,s*(y+r*.683),z+.012), (.042,.033,.063),"amber",(0,-.52,0))
            a.tube("sac rib", [(x-.163,s*(y+.031),z-.32),(x-.172,s*(y+.185),z-.15),
                               (x-.191,s*(y+.215),z+.093),(x-.24,s*(y+.162),z+.26)],
                   [.008,.045,.057,.036],"ridge")
        a.tube("ear carina",[(.37,s*.35,1.67),(.07,s*.67,1.76),(-.33,s*.95,1.69),(-.9,s*1.10,1.52)],
               [.174,.187,.146,.011],"shell",.64)
        a.fang("lateral thorn",[(-.27,s*.94,1.70),(-.77,s*1.13,1.63),(-1.20,s*1.13,1.62)],.103)
        a.fang("dorsal spike",[(.26,s*.29,1.924),(-.09,s*.43,2.19),(-.36,s*.52,2.27)],.14)
        # Two long feelers interleave with shorter and thinner streamers.
        for i,(x,y,d) in enumerate([(-.72,.35,.65),(-.38,.52,1.0),(.01,.57,.84),(.41,.42,1.18)]):
            depth=d*(1.29 if s<0 else 1.06)
            path=[(x,s*y,.94),(x+.015,s*(y+.03),.64),(x-.16,s*(y+.05),.63-.38*depth),
                  (x-.44,s*(y+.058),.62-.57*depth),(x-.76,s*(y+.02),.63-.76*depth),
                  (x-.91-.04*i,s*(y+.13),.93-.91*depth)]
            a.tube("hanging tendril",path,[.129,.103,.066,.04,.019,.002],"skin" if i%2 else "ridge",.85)
            a.ell("pedicle",path[1],(.119,.124,.182),"shell",(0,.4,0))
            if i%2:
                a.tube("photophore",path[2:5],[.024,.055,.004],"sac",.64)
        a.tube("buoyancy horn",[(.43,s*.44,1.08),(.70,s*.66,.92),(.67,s*.80,.66),(.40,s*.84,.39),(.19,s*.83,.29)],
               [.18,.126,.086,.049,.001],"bone",.75)
    # A ring of overlapping eyelid plates cradles the golden cornea.
    normal=(.878,-.479)
    phi=-.50
    def lens(u,y,z):
        return (.59+u*normal[0]-y*normal[1],-.04+u*normal[1]+y*normal[0],1.29+z)
    def lobe(name,x,y,z,rx,ry,rz,mat):
        a.ell(name,lens(x,y,z),(rx,ry,rz),mat,(0,0,phi))
    lobe("socket",.02,0,.006,.469,.63,.66,"obsidian")
    for i in range(11):
        th=2*pi*i/11
        a.ell("lid",lens(.12,.543*cos(th),.55*sin(th)),(.28,.171,.218),
              "shell" if i%2 else "ridge",(th,0,phi))
    lobe("eye lining",.303,0,0,.277,.538,.537,"dark")
    lobe("cornea",.372,0,0,.286,.463,.478,"sac")
    lobe("luminous iris",.514,0,.014,.173,.377,.365,"amber")
    # Radiating fibres follow the curved front of the cornea.
    for i in range(34):
        th=2*pi*i/34
        inner=.49+.17*abs(sin(th))
        outer=.84+.08*sin(7*th)
        fibres=[]
        for t in [0,.32,.62,.85,1.]:
            r=inner+(outer-inner)*t
            fibres.append(lens(.515+.173*sqrt(1-r*r),.377*r*cos(th+t*.08),.014+.365*r*sin(th+t*.08)))
        a.tube("iris fibre",fibres,[.010,.012,.007,.004,.001],"rust" if i%3 else "bone")
    lobe("iris depth",.564,0,.020,.151,.204,.289,"dark")
    lobe("vertical pupil",.637,0,.021,.090,.114,.296,"obsidian")
    lobe("main highlight",.685,-.136,.194,.035,.069,.077,"bone")
    lobe("secondary highlight",.717,-.05,.122,.019,.023,.024,"bone")
    for s in (-1,1):
        a.fang("brow", [lens(.24,.01,.51),lens(.33,s*.26,.512),lens(.35,s*.50,.28),lens(.24,s*.58,.01)],.154,"ridge")
        a.fang("lower lid",[lens(.12,s*.53,-.23),lens(.33,s*.351,-.449),lens(.39,0,-.553)],.115)
