"""The closed alternative to the scanned open left hand, in WristL space."""
import numpy as np


# Swatches from the existing 1024 px armour sheet. Each band charts a small
# area rather than a single texel so the importer can still derive tangents.
LINER, CUFF, STEEL, PLATE, EDGE = (46, 329), (712, 367), (631, 589), (15, 535), (261, 819)


def shell(sections, sides=8, straight=False):
    """Loft rounded cross sections along the centreline of a curled finger or plate."""
    center = np.array([p[:3] for p in sections]) * .001
    radii = np.array([p[3:5] for p in sections]) * .001
    swatches = np.array([p[5] for p in sections])
    tangent = np.gradient(center, axis=0)
    if straight:
        tangent[:] = (1., 0., 0.)
    radial = np.cross([0, 0, 1], tangent)
    radial /= np.linalg.norm(radial, axis=1, keepdims=True)
    across = np.cross(tangent, radial)
    across /= np.linalg.norm(across, axis=1, keepdims=True)
    angle = np.arange(sides) * 2 * np.pi / sides
    rings = (center[:, None, :] + (radial*radii[:, :1])[:, None, :]*np.cos(angle)[:, None]
             + (across*radii[:, 1:])[:, None, :]*np.sin(angle)[:, None])
    points = np.concatenate([rings.reshape(-1, 3), center[[0, -1]]])
    faces, uv = [], []
    for i in range(len(center)-1):
        for j in range(sides):
            a = i*sides+j
            b = i*sides+(j+1)%sides
            faces.extend(((a,b,b+sides), (a,b+sides,a+sides)))
            u = 10*j/sides-5
            v = u+10/sides
            uv.extend(swatches[i]+np.array([[[u,-4],[v,-4],[v,4]],[[u,-4],[v,4],[u,4]]]))
    for j in range(sides):
        k = (j+1)%sides
        tail = (len(center)-1)*sides
        faces.extend(((tail+sides,k,j),(tail+sides+1,tail+j,tail+k)))
        uv.extend(swatches[[0,-1],None,:]+np.array([[0,4],[-4,-4],[4,-4]]))

    faces = np.array(faces)
    triangles = points[faces]
    normal = np.zeros_like(points)
    face_normal = np.cross(triangles[:,1]-triangles[:,0], triangles[:,2]-triangles[:,0])
    np.add.at(normal, faces, face_normal[:,None,:])
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    return np.concatenate([triangles, normal[faces], np.array(uv)/1024.], axis=2)


def closed_hand():
    """+X points along the hand, +Y through the back and +Z across the palm."""
    # Each section holds x, y, z, height radius and width radius in thousandths
    # of a model unit, then the swatch for the next strip.
    palm = shell([
        (-67,  0, 0, 16, 17, LINER), (-36,  0, 0, 62, 62, CUFF),
        (  1,  2, 0, 73, 71, STEEL), ( 17,  6, 0, 73, 81, CUFF),
        ( 47, 24, 0, 63, 84, LINER), ( 77, 54, 0, 39, 89, LINER),
        (107, 66, 0, 28, 90, LINER), (140, 64, 0, 17, 72, LINER),
    ], 10, straight=True)
    plate = shell([
        (-33, 66, 0,  4, 11, STEEL), ( 13,  79, 0, 18, 69, PLATE),
        ( 55, 87, 0, 22, 87, STEEL), ( 98,  93, 0, 19, 77, CUFF),
        (121, 88, 0,  9, 63, CUFF),
    ])
    crest = shell([
        (18,  96, 0,  3,  7, CUFF), ( 79, 108, 0, 10, 29, EDGE),
        (94, 108, 0, 10, 25, STEEL), (119, 99, 0,  3,  6, STEEL),
    ], 6)
    digits = []
    for z, end in [(-66,-110),(-22,-129),(22,-135),(66,-121)]:
        # The inside of each arc touches the haft at X=0.110. The smaller
        # sections give the knuckles a recess between overlapping plates.
        sections = []
        for angle, depth, width, paint in [
            (101,21,18,CUFF), (73,29,23,STEEL), (53,30,22,PLATE),
            (29,28,21,CUFF), (18,22,20,LINER), (5,26,22,STEEL),
            (-23,25,22,CUFF), (-39,21,20,LINER), (-58,23,21,STEEL),
            (-87,22,20,CUFF), (end,10,13,CUFF),
        ]:
            a = np.deg2rad(angle)
            sections.append((110+64*np.cos(a), 64*np.sin(a), z, depth, width, paint))
        digits.append(shell(sections, 6))
    thumb = shell([
        ( 13,  17, 61, 21, 20, CUFF), ( 41,   5, 78, 37, 36, STEEL),
        ( 49, -35, 85, 32, 32, PLATE), ( 72, -70, 73, 30, 27, CUFF),
        ( 93, -87, 54, 23, 25, LINER), (113, -94, 31, 23, 25, STEEL),
        (139, -84, 14, 12, 15, CUFF),
    ])
    return np.concatenate([palm,plate,crest,*digits,thumb])
