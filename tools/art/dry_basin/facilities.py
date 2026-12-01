"""Ground-level mining facilities for Dry Basin. One Blender unit is one map cell."""

import math
import random
from array import array

import bpy
from mathutils import Vector


# Display sRGB; muted surfaces keep the original unit and economy overlays readable.
FINISHES = {
    "footing": ("806f5c", .03, .93), "deck": ("777469", .18, .86),
    "deck_light": ("807c70", .15, .88), "deck_worn": ("817969", .11, .91),
    "rim": ("5c605b", .43, .77), "steel": ("535e5e", .51, .73),
    "iron": ("414a4b", .42, .83), "slot": ("303839", .20, .92),
    "copper": ("997354", .43, .78), "ivory": ("b2aa91", .05, .91),
    "ochre": ("b09a69", .06, .91), "blue": ("70948f", .28, .72),
}


def _linear(channel):
    return channel / 12.92 if channel <= .04045 else ((channel + .055) / 1.055) ** 2.4


def _aggregate_texture(name, rgb, seed):
    """Very low contrast aggregate and rolled-metal wear; packed for native glTF export."""
    size = 128
    rng = random.Random(seed)
    broad = [rng.uniform(-1, 1) for _ in range(8 * 8)]
    fine = [rng.uniform(-1, 1) for _ in range(32 * 32)]
    variation = [0.] * (size * size)
    for y in range(size):
        for x in range(size):
            value = rng.uniform(-.017, .017)
            for field, cells, weight in ((broad, 8, .046), (fine, 32, .024)):
                px, py = x * cells / size, y * cells / size
                ix, iy = int(px), int(py)
                fx, fy = px - ix, py - iy
                a = field[iy * cells + ix]
                b = field[iy * cells + (ix + 1) % cells]
                c = field[((iy + 1) % cells) * cells + ix]
                d = field[((iy + 1) % cells) * cells + (ix + 1) % cells]
                value += ((a * (1-fx) + b * fx) * (1-fy) + (c * (1-fx) + d * fx) * fy) * weight
            variation[y*size+x] = value
    for _ in range(22):
        x, y = rng.randrange(size), rng.randrange(size)
        length = rng.randrange(2, 12)
        for k in range(length):
            iy = (y + k // 4) % size
            variation[iy * size + (x + k) % size] -= rng.uniform(.014, .048)
    pixels = array("f")
    for delta in variation:
        pixels.extend([min(1., max(0., c * (1 + delta))) for c in rgb] + [1.])
    image = bpy.data.images.new(name, width=size, height=size, alpha=False)
    image.colorspace_settings.name = "sRGB"
    image.pixels.foreach_set(pixels)
    image.pack()
    return image


def _materials():
    result = {}
    for index, (key, (color, metal, rough)) in enumerate(FINISHES.items()):
        name = "Basin / " + key.replace("_", " ")
        mat = bpy.data.materials.get(name)
        if mat is None:
            mat = bpy.data.materials.new(name)
            mat.use_nodes = True
            rgb = [v / 255 for v in bytes.fromhex(color)]
            linear = tuple(_linear(c) for c in rgb) + (1.,)
            mat.diffuse_color = linear
            shader = mat.node_tree.nodes.get("Principled BSDF")
            shader.inputs["Base Color"].default_value = linear
            shader.inputs["Metallic"].default_value = metal
            shader.inputs["Roughness"].default_value = rough
            if key in ("footing", "deck", "deck_light", "deck_worn"):
                tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
                tex.image = _aggregate_texture("Basin grain / " + key, rgb, 290 + index)
                mat.node_tree.links.new(tex.outputs["Color"], shader.inputs["Base Color"])
        result[key] = mat
    return result


def _rect(x, y, length, width, angle=0):
    co, si = math.cos(angle), math.sin(angle)
    return [(x + a * co - b * si, y + a * si + b * co)
            for a, b in ((-length/2, -width/2), (length/2, -width/2),
                         (length/2, width/2), (-length/2, width/2))]


def _cut_box(x, y, length, width, cut):
    a, b = length/2, width/2
    return [(x+u, y+v) for u, v in [(-a+cut,-b), (a-cut,-b), (a,-b+cut), (a,b-cut),
                                      (a-cut,b), (-a+cut,b), (-a,b-cut), (-a,-b+cut)]]


def _inset(loop, amount):
    if amount == 0:
        return loop
    result = []
    for i, (x, y) in enumerate(loop):
        px, py = loop[i-1]
        nx, ny = loop[(i+1) % len(loop)]
        lengths = math.hypot(x-px, y-py), math.hypot(nx-x, ny-y)
        n1 = (-(y-py)/lengths[0], (x-px)/lengths[0])
        n2 = (-(ny-y)/lengths[1], (nx-x)/lengths[1])
        offset = amount / max(.1, 1 + n1[0]*n2[0] + n1[1]*n2[1])
        result.append((x + (n1[0]+n2[0])*offset, y + (n1[1]+n2[1])*offset))
    return result


def _clip(loop, ax, ay, limit):
    result = []
    for i, end in enumerate(loop):
        start = loop[i-1]
        a = ax*start[0] + ay*start[1] - limit
        b = ax*end[0] + ay*end[1] - limit
        if (a < 0) != (b < 0):
            t = a / (a-b)
            result.append((start[0] + (end[0]-start[0])*t, start[1] + (end[1]-start[1])*t))
        if b < 0:
            result.append(end)
    return result


class _Batch:
    def __init__(self, name, x, map_y, sign, materials):
        self.name, self.x, self.y, self.sign = name, x, -map_y, sign
        self.materials = materials
        self.vertices, self.faces, self.ids = [], [], []
        self.slots = {}

    def face(self, ids, finish):
        self.faces.append(ids)
        self.ids.append(self.slots.setdefault(finish, len(self.slots)))

    def ring(self, loop, z):
        ids = list(range(len(self.vertices), len(self.vertices) + len(loop)))
        self.vertices.extend((x*self.sign, y*self.sign, z) for x,y in loop)
        return ids

    def section(self, points):
        ids = list(range(len(self.vertices), len(self.vertices) + len(points)))
        self.vertices.extend((x*self.sign, y*self.sign, z) for x,y,z in points)
        return ids

    def member(self, start, end, width, depth, finish, round_section=False):
        start, end = Vector(start), Vector(end)
        axis = (end-start).normalized()
        normal = Vector((0., 1., 0.)) if abs(axis.z) > .92 else Vector((0., 0., 1.))
        across = normal.cross(axis).normalized()
        up = axis.cross(across)
        if round_section:
            profile = [(math.cos(i*math.tau/10), math.sin(i*math.tau/10)) for i in range(10)]
        else:
            profile = [(-1.,-1.), (1.,-1.), (1.,1.), (-1.,1.)]
        offsets = [across*(width*.5*a) + up*(depth*.5*b) for a,b in profile]
        a = self.section([start+offset for offset in offsets])
        b = self.section([end+offset for offset in offsets])
        self.face(tuple(reversed(a)), finish)
        self.sides(a, b, finish)
        self.face(b, finish)

    def sides(self, a, b, finish):
        for i in range(len(a)):
            j = (i+1) % len(a)
            self.face((a[i], a[j], b[j], b[i]), finish)

    def plate(self, loop, bottom, top, finish, bevel=0, edge=None):
        lower = self.ring(loop, bottom)
        self.face(tuple(reversed(lower)), edge or finish)
        if bevel:
            waist = self.ring(loop, max(bottom + .001, top-bevel))
            self.sides(lower, waist, edge or finish)
            lower = waist
        cap = self.ring(_inset(loop, bevel), top)
        self.sides(lower, cap, edge or finish)
        self.face(cap, finish)

    def stripe(self, x, y, length, width, z, finish, angle=0):
        self.face(self.ring(_rect(x,y,length,width,angle), z), finish)

    def bolt(self, x, y, radius, z):
        pts = [(x+radius*math.cos(k*math.tau/6), y+radius*math.sin(k*math.tau/6)) for k in range(6)]
        self.plate(pts,z,z+.035,"rim",.012,"iron")

    def sector(self, inner, outer, start, end, z, top, finish, bevel=.035, edge=None):
        steps = max(2, math.ceil((end-start)/5))
        angles = [math.radians(start+(end-start)*k/steps) for k in range(steps+1)]
        def radial(r, seq):
            return [(r*math.cos(a), r*math.sin(a)) for a in seq]
        loop = radial(outer, angles) + radial(inner, reversed(angles))
        self.plate(loop,z,top,finish,bevel,edge)

    def finish(self):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.materials.clear()
        for slot in self.slots:
            mesh.materials.append(self.materials[slot])
        mesh.polygons.foreach_set("material_index", self.ids)
        mesh.update()
        uv = mesh.uv_layers.new(name="Facility metres")
        coords = array("f")
        for vi in (lp.vertex_index for lp in mesh.loops):
            x, y, z = self.vertices[vi]
            coords.extend((x/6.4 + z*.08, y/6.4 + z*.12))
        uv.data.foreach_set("uv", coords)
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.location = (self.x, self.y, 0)
        return obj


def _grate(batch, x, y, length, width, height, angle=0):
    co, si = math.cos(angle), math.sin(angle)
    batch.plate(_rect(x,y,length,width,angle), height, height+.062, "rim", .034)
    batch.plate(_rect(x,y,length-.22,width-.17,angle), height+.062, height+.072, "slot")
    # Slanted overlapping louvres reveal dark ventilation slots in plan view.
    count = max(4, int((length-.28)/.37))
    for k in range(count):
        t = (k+.5) * (length-.3)/count - (length-.3)/2
        batch.plate(_rect(x+t*co,y+t*si,.13,width-.24,angle+.15),
                    height+.071,height+.126,"steel",.018)


def _apron(batch):
    hull = [(-13,-3.68),(-10,-7.32),(-4.5,-7.32),(-3.6,-8.08),(5.75,-8.08),
            (9.55,-4.57),(12.0,-3.35),(12.0,3.35),(9.55,4.57),(5.75,8.08),
            (-3.6,8.08),(-4.5,7.32),(-10,7.32),(-13,3.68)]
    batch.plate(hull,-.20,.14,"footing",.22)
    skin = _inset(hull,.42)
    batch.plate(skin,.095,.20,"iron",.065)
    # Offset scarf joints across rows avoid a grid-like foundation.
    panels = _inset(skin,.12)
    rows = [-9,-4.45,-.80,3.15,9.]
    cuts = [(-15,-6.1,1.3,7.3,15),(-15,-8.6,-1.7,5.6,15),
            (-15,-6.9,2.6,8.3,15),(-15,-8.8,-2.7,4.0,15)]
    finishes = ["deck", "deck_light", "deck_worn", "deck"]
    for j in range(len(rows)-1):
        row = _clip(_clip(panels,0,-1,-rows[j]),0,1,rows[j+1])
        for k,(a,b) in enumerate(zip(cuts[j],cuts[j][1:])):
            loop = _clip(_clip(row,-1,-.18,-a),1,.18,b)
            if len(loop) >= 3:
                batch.plate(_inset(loop,.036),.198,.272,finishes[(k+j)%4],.032)
    for flank in (-1,1):
        # Low edge girders follow the cut corner instead of drawing a perimeter.
        angle=flank*math.radians(-43)
        batch.plate(_rect(7.45,flank*5.89,4.37,.49,angle),.18,.36,"rim",.065)
        for k in (-1.45,1.45):
            batch.bolt(7.45+k*math.cos(angle),flank*5.89+k*math.sin(angle),.082,.36)
        _grate(batch,-.72,flank*6.99,6.15,.80,.272)
        batch.stripe(-4.70,flank*4.99,4.65,.16,.278,"ivory")
        batch.stripe(.52,flank*4.99,3.51,.16,.278,"ivory")
        batch.stripe(3.08,flank*4.99,.87,.16,.278,"ochre")
        batch.plate(_cut_box(-9.75,flank*2.32,1.89,2.72,.21),.27,.34,"iron",.038)
        _grate(batch,-9.75,flank*2.32,2.39,1.50,.337,math.pi/2)
        for tx in (-6.52,4.85):
            batch.bolt(tx,flank*4.19,.105,.272)
            batch.bolt(tx+.37,flank*4.19,.076,.272)
        for k in range(3):
            batch.stripe(9.08+k*.52,flank*2.89,.21,.47,.277,"ochre",flank*.45)
        batch.stripe(-5.27,flank*6.58,.85,.075,.277,"blue")
    # The apron ends in shallow, dust-coated expansion plates at the roadhead.
    for k in range(3):
        length=1.35
        height=.19-.055*k
        batch.plate(_cut_box(12.25+k*1.42,0,length,5.85-k*.52,.23),-.13,height,
                    "deck_worn",.079,"footing")


def _spawn(batch):
    # Two embedded deployment skids leave the spawning lane open in the middle.
    for side in (-1,1):
        y=side*2.05
        rail=[(-5.4,-.64),(2.75,-.64),(5.35,-.19),(5.35,.42),
              (3.8,.65),(-4.72,.65),(-5.4,.21)]
        batch.plate([(x,y+v) for x,v in rail],-.13,.095,"footing",.079)
        batch.plate(_cut_box(-.69,y,7.52,.80,.20),.085,.15,"rim",.048)
        _grate(batch,-2.57,y,2.61,.58,.147)
        batch.stripe(.72,y,1.72,.13,.153,"ivory")
        batch.stripe(2.08,y,.52,.13,.153,"ochre")


def _receiving_bay(batch):
    batch.plate(_cut_box(0,0,8.65,5.45,1.01),-.16,.11,"footing",.10)
    for k in range(3):
        batch.plate(_cut_box(-2.42+2.42*k,0,2.34,4.62,.30),.08,.19,
                    ("deck_worn","deck_light","deck")[k],.052)
    for side in (-1,1):
        _grate(batch,.2,side*1.78,4.70,.65,.19)
        batch.plate(_cut_box(-4.82,side*1.29,2.45,.48,.17),-.10,.085,"rim",.04)
    batch.stripe(2.65,0,.12,1.06,.194,"ochre")


def _survey(batch):
    # Only these arcs survive. Broad gaps along the access routes expose the rock.
    for j,(a,b) in enumerate(((24,55),(74,91),(126,154),(206,234),(254,273),(307,338))):
        n = 3 if b-a>=25 else 2
        for k in range(n):
            t0=a+(b-a)*k/n+.35
            t1=a+(b-a)*(k+1)/n-.35
            batch.sector(16.46,17.47,t0,t1,-.105,.115,"footing",.094)
            batch.sector(16.58,17.26,t0+.18,t1-.18,.105,.160,
                         ("deck_worn","deck","rim")[(j+k)%3],.039)
            if k==0:
                batch.sector(16.65,16.81,t0+.5,t1-.8,.16,.172,"copper",.008)
        # A pair of simple throw-off slots belongs to the same cast rail.
        ang=math.radians(a+2.8);x=16.99*math.cos(ang);y=16.99*math.sin(ang)
        batch.stripe(x,y,.11,.33,.164,"iron",ang)


def _well(batch):
    # Flush shaft: the inspection grating sits inside a raised bronze/steel
    # lip, so real highlights, recesses and short shadows survive an overhead bake.
    sides=72
    disk=[(2.72*math.cos(k*math.tau/sides),2.72*math.sin(k*math.tau/sides)) for k in range(sides)]
    batch.plate(disk,-.13,.063,"iron",.055)
    for k in range(8):
        a=k*45
        batch.sector(1.76,2.80,a+.65,a+44.35,.055,.28,
                     ("deck_worn","rim","deck_light","deck")[k%4],.075,"rim")
        batch.sector(1.54,1.80,a+.50,a+44.5,.063,.34,"steel",.034)
        if k in (0,3,4,7):
            batch.sector(2.44,2.55,a+5,a+24,.28,.288,"ochre",.006)
        for off in (7,37):
            ang=math.radians(a+off)
            batch.bolt(2.30*math.cos(ang),2.30*math.sin(ang),.082,.28)
    for i in range(-4,5):
        y=i*.293
        length=2*math.sqrt(1.60**2-y*y)
        co,si=math.cos(.29),math.sin(.29)
        batch.plate(_rect(-y*si,y*co,length,.121,.29),.066,.147,"steel",.019)
    for x in (-.68,.68):
        batch.plate(_rect(x,0,.16,2.82,.29),.068,.121,"copper",.022)
    for side in (-1,1):
        batch.plate(_cut_box(.15,side*2.83,1.28,.49,.095),-.05,.18,"iron",.042)
        batch.stripe(.15,side*2.83,.62,.07,.184,"blue")


def _gantry(batch):
    # A stopped ore conveyor: the belt climbs away from the open hopper, with
    # a short cantilever and a turning drum beyond the final pair of trestles.
    def lane(x, offset=0., lift=0.):
        return (x, .64 + x*.095 + offset, 1.49 + x*.185 + lift)

    batch.plate(_cut_box(-3.49,-1.31,4.87,2.56,.34),-.25,.21,"footing",.085)
    batch.plate(_cut_box(-3.56,-1.34,4.36,2.09,.20),.16,1.36,"deck_worn",.10,"rim")
    batch.plate(_cut_box(-3.56,-1.34,4.52,2.23,.24),1.31,1.50,"rim",.08)
    for x in (-5.14,-4.55,-3.96):
        batch.member((x,-2.39,.45),(x,-2.39,1.28),.15,.14,"iron")
    _grate(batch,-3.94,-1.34,2.52,1.42,1.51)
    batch.plate(_cut_box(-2.01,-1.41,.93,1.46,.12),1.49,1.59,"deck",.045)
    batch.stripe(-2.01,-1.41,.44,.12,1.595,"ochre")

    # An open bevelled receiving funnel; the lower walls also show inside it.
    hx,hy=-4.37,.96
    hopper=[]
    for length,width,z in ((.98,.69,.48),(2.90,2.29,1.87),(3.04,2.44,2.12),
                            (2.72,2.12,2.12),(2.58,1.97,1.89),(.72,.43,.62)):
        hopper.append(batch.ring(_cut_box(hx,hy,length,width,min(.20,width*.19)),z))
    for i,mat in enumerate(("copper","steel","ochre","rim","iron")):
        batch.sides(hopper[i],hopper[i+1],mat)
    batch.face(tuple(reversed(hopper[0])),"iron")
    batch.face(hopper[-1],"slot")
    for x in (-5.49,-3.26):
        for y in (.10,1.80):
            batch.plate(_cut_box(x,y,.61,.62,.09),-.20,.23,"footing",.04)
            batch.member((x,y,.22),(x,y,1.74),.17,.17,"rim")

    # One unbroken belt and two tiers of open, triangulated side frames.
    batch.member(lane(-3.51),lane(5.99),.83,.13,"slot")
    batch.member(lane(-3.40,0,-.28),lane(5.94,0,-.28),.65,.061,"iron")
    stations=(-3.44,-1.94,-.43,1.08,2.59,4.10,5.65)
    for side in (-1,1):
        off=side*.52
        batch.member(lane(-3.51,off,-.29),lane(6.00,off,-.29),.115,.15,"steel")
        batch.member(lane(-3.51,off,.45),lane(6.00,off,.45),.14,.15,"copper")
        for i,(left,right) in enumerate(zip(stations,stations[1:])):
            l,r=(-.24,.42) if i%2==0 else (.42,-.24)
            batch.member(lane(left,off,l),lane(right,off,r),.092,.10,"rim")
            batch.member(lane(left,off,-.25),lane(left,off,.43),.085,.095,"steel")
    for x in (-2.71,-1.15,.40,1.95,3.50,5.05):
        batch.member(lane(x,-.64,-.13),lane(x,.64,-.13),.17,.17,"rim",True)
    batch.member(lane(5.87,-.72,-.05),lane(5.87,.72,-.05),.48,.48,"steel",True)
    batch.member(lane(5.87,.72,-.05),lane(5.87,.84,-.05),.36,.36,"copper",True)
    batch.member(lane(-.89,-.92,-.11),lane(2.84,-.92,-.11),.52,.105,"deck_worn")
    for x in (-.84,1.01,2.81):
        batch.member(lane(x,-1.12,-.10),lane(x,-1.12,.49),.066,.066,"steel")
    batch.member(lane(-.86,-1.12,.51),lane(2.84,-1.12,.51),.072,.072,"ochre")
    for x in (-1.26,2.72):
        for side in (-1,1):
            foot=(x-.33,lane(x)[1] + side*1.04)
            batch.plate(_cut_box(*foot,.79,.71,.12),-.22,.28,"footing",.055)
            batch.member((*foot,.26),lane(x,side*.49,-.21),.20,.20,"steel")
        batch.member(lane(x,-.53,-.3),lane(x,.53,-.3),.20,.20,"copper")
        batch.member((x-.33,lane(x)[1]-.96,.33),lane(x,.45,-.35),.11,.11,"rim")

    # Bent parallel supply lines leave the side of the machine and turn down
    # into a buried manifold. Short flange sleeves bridge each pipe joint.
    batch.plate(_cut_box(2.43,-1.79,1.48,.98,.16),-.18,.19,"footing",.05)
    for index,(radius,material) in enumerate(((.155,"copper"),(.115,"steel"))):
        y=-2.34-index*.40
        points=[(-1.63,-1.93-index*.18,.57),(-.98,y,.57),
                (1.62-index*.16,y,.57),(2.22+index*.40,y+.48,.57),
                (2.22+index*.40,-1.79,.53),(2.22+index*.40,-1.79,.11)]
        for a,b in zip(points,points[1:]):
            batch.member(a,b,radius*2,radius*2,material,True)
        for x in (-.76,.60,1.40):
            batch.member((x-.055,y,.57),(x+.055,y,.57),radius*2+.11,radius*2+.11,"rim",True)
    for x in (-.67,.62):
        batch.plate(_cut_box(x,-2.53,.41,1.22,.08),-.1,.38,"footing",.046)


def build_facilities():
    """Append the two installations and the central well to the active collection."""
    materials = _materials()
    batches = []
    for tag, sign in (("West",1),("East",-1)):
        for label, build, x, y in (("landing apron",_apron,26.5,59),
                ("deployment skids",_spawn,30,41),("receiving bay",_receiving_bay,62,59)):
            if sign==-1:
                x,y=196-x,118-y
            batch=_Batch(tag+" "+label,x,y,sign,materials)
            build(batch)
            batches.append(batch.finish())
        # The geology leaves these two pier beds level and the central lane clear.
        x,y=(54,28) if sign==1 else (142,90)
        batch=_Batch(tag+" ore transfer gantry",x,y,sign,materials)
        _gantry(batch)
        structure=batch.finish()
        structure.rotation_euler.z=math.radians(-13)
        batches.append(structure)
    for name, builder in (("Survey rail fragments",_survey),("Extraction well",_well)):
        batch=_Batch(name,98,59,1,materials)
        builder(batch)
        batches.append(batch.finish())
    return batches
