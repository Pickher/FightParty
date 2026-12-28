"""Bake the selected unrigged mudbeast into portable glTF morph clips. Python 3 + NumPy."""
import json
from pathlib import Path
import struct

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "data/forces/同化者/蚀泥兽/source/model_source.glb"
OUTPUT = ROOT / "assets/models/assimilator_mudbeast/assimilator_mudbeast.glb"
STRIDE = 1.10
SAMPLES = 16
DURATION = {"idle": 2.4, "move": 1.4, "spread": 2.4, "hit": .8, "death": 2.}


def ease(v):
    v = np.clip(v, 0, 1)
    return v*v*(3 - 2*v)


def shapes(points):
    """Absolute poses. All displacements agree on both sides of every UV seam."""
    x, y, z = points.T
    mantle = ease(y / .92)
    rim = ease((.5-y) / .43)
    # The pair of yellow-green lobes have different fill and release times.
    left = np.exp(-(((x+.21)/.28)**2 + ((z-.33)/.37)**2)) * mantle
    right = np.exp(-(((x-.21)/.28)**2 + ((z-.33)/.37)**2)) * mantle
    for name, sac, sign in (("SwellL", left, -1), ("SwellR", right, 1)):
        yield name, np.column_stack((x+.055*sign*sac, y+.098*sac, z+.066*sac))

    def pose(name, dx, dy, dz):
        return name, points + np.column_stack((dx, dy, dz))

    yield pose("Breathe", -.044*x*y, .078*y, .024*mantle-.042*z*y)
    yield pose("Listen", -.075*mantle, .032*z*y, .052*mantle+.06*x*y)
    # Lifting the crown draws the outer lobes inward before the pressure release.
    yield pose("DrawIn", -.16*x*(.8+.2*rim), .31*y, -.15*z-.12*mantle)
    yield pose("Discharge", x*(.29-.12*y), -.52*y, .285*z+.18*mantle)
    yield pose("Rebound", .077*x*rim, -.115*y, .12*mantle+.036*z)
    yield pose("Dent", -.205*mantle+.103*x*y, -.31*y-.14*z*y, -.38*mantle+.08*z*y)
    yield pose("Ripple", -.06*x*rim+.091*mantle, .12*y, .142*mantle)
    yield pose("List", .34*mantle+.105*x, -.39*y-.19*x*y, -.16*mantle+.07*z)
    # Drain first towards one flank, then spread under gravity, down to a film.
    fan = .39+.055*np.cos(5*np.arctan2(z, x)+.6)
    yield pose("Drain", x*fan+.13*mantle, -y*(.968+.008*x), z*fan-.062*mantle)

    # A contraction passes from the probing lip to the tail. In the planted
    # interval local -STRIDE velocity cancels the preview's forward translation.
    front = np.clip((z+.91)/1.82, 0., 1.)
    contact = ease((.48-y)/.41)
    for index in range(SAMPLES):
        u = index / SAMPLES
        phase = 2*np.pi*u
        q = (u + .58*front + .062*x - .008) % 1.
        sweep = STRIDE*(ease((q-.22)/.56)-q)
        lift = ease((.29-np.abs(q-.5))/.17)
        ripple = np.sin(phase+1.75*z-.48*x)
        # Push the mass forward behind the lip. The core lags the travelling skirt.
        dx = x*(.008*np.cos(phase-.98)-.018*ripple) * (1.-.72*contact)
        dx += .069*mantle*np.sin(phase-.82) + .044*x*lift*contact
        dy = .072*lift*contact + y*(-.14*np.cos(phase-1.25)+.023*ripple)
        dz = sweep*contact + (1-contact)*(.118*np.sin(phase-1.38)+.048*ripple)
        yield pose(f"Wave{index:02}", dx, dy, dz)


def keys(clip, t):
    def pulse(a, b, c):
        return ease((t-a)/(b-a)) * ease((c-t)/(c-b))

    if clip == "idle":
        return {"Breathe": np.sin(np.pi*t/2.4)**2, "Listen": pulse(.08, 1.62, 2.4),
                "SwellL": .67*pulse(.18, .89, 1.61), "SwellR": .62*pulse(.47, 1.22, 1.98)}
    if clip == "move":
        u = t*SAMPLES/DURATION["move"]
        i = int(u)
        return {f"Wave{i%SAMPLES:02}": 1-u+i, f"Wave{(i+1)%SAMPLES:02}": u-i,
                "SwellL": .32*pulse(.08, .48, .93), "SwellR": .34*pulse(.27, .65, 1.12)}
    if clip == "spread":
        return {"DrawIn": pulse(.08, .76, 1.09), "SwellL": pulse(0, .63, .98),
                "SwellR": pulse(.17, .8, 1.02), "Discharge": pulse(.795, 1.105, 1.64),
                "Breathe": pulse(1.21, 1.64, 2.15), "Rebound": .52*pulse(1.66, 1.94, 2.4)}
    if clip == "hit":
        return {"Dent": pulse(0, .125, .36), "Ripple": pulse(.19, .39, .67),
                "Rebound": .57*pulse(.4, .58, .8), "SwellR": .61*pulse(.08, .24, .48)}
    if clip == "death":
        drain = ease((t-.54)/1.07)
        return {"Dent": .62*pulse(0, .146, .4), "DrawIn": .48*pulse(.16, .38, .68),
                "SwellL": pulse(.13, .38, .58), "SwellR": .9*pulse(.2, .47, .68),
                "List": ease((t-.38)/.39)*(1-drain), "Drain": drain}
    raise ValueError(clip)


def build():
    raw = SOURCE.read_bytes()
    end = 20 + struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20:end])
    blob = bytearray(raw[end+8:])
    mesh = doc["meshes"][0]
    prim = mesh["primitives"][0]
    attrs = prim["attributes"]

    def read(i):
        acc = doc["accessors"][i]
        view = doc["bufferViews"][acc["bufferView"]]
        offset = view.get("byteOffset", 0)+acc.get("byteOffset", 0)
        return np.frombuffer(blob, {5123: "<u2", 5126: "<f4"}[acc["componentType"]],
                             acc["count"]*(3 if acc["type"] == "VEC3" else 1), offset).reshape(-1, 3)

    def add(values, kind, bounds=False):
        a = np.asarray(values, dtype="<f4")
        blob.extend(bytes(-len(blob) % 4))
        acc = dict(bufferView=len(doc["bufferViews"]), componentType=5126, count=len(a), type=kind)
        if bounds:
            acc.update(min=np.atleast_1d(a.min(0)).tolist(), max=np.atleast_1d(a.max(0)).tolist())
        doc["bufferViews"].append(dict(buffer=0, byteOffset=len(blob), byteLength=a.nbytes))
        doc["accessors"].append(acc)
        blob.extend(a.tobytes())
        return len(doc["accessors"])-1

    p, n = read(attrs["POSITION"]), read(attrs["NORMAL"])
    faces = read(prim["indices"]).copy()
    if p.shape != (4540, 3) or len(faces) != 7144 or "targets" in prim:
        raise ValueError("Re-check the source's orientation, lobe positions and contact surface.")
    # Rotate about Y once so the twin sacs lead along +Z. Preserve all three PBR images.
    p *= [-1, 1, -1]
    n *= [-1, 1, -1]
    doc["accessors"][attrs["POSITION"]].update(min=p.min(0).tolist(), max=p.max(0).tolist())
    base = p.astype(float)
    del p, n
    _, weld = np.unique(base, axis=0, return_inverse=True)
    weld = weld.ravel()

    def normals(v):
        a, b, c = v[faces].transpose(1, 0, 2)
        summed = np.zeros((weld.max()+1, 3))
        face = np.cross(b-a, c-a)
        for index in faces.T:
            np.add.at(summed, weld[index], face)
        return (summed / np.maximum(np.linalg.norm(summed, axis=1, keepdims=True), 1.e-9))[weld]

    def volume(v):
        a, b, c = v[faces].transpose(1, 0, 2)
        return np.sum(a*np.cross(b, c))/6.

    rest = normals(base)
    poses = dict(shapes(base))
    # Redistribute the displaced mass across the width and height of the
    # mantle without changing longitudinal traction or raising the sole.
    for name, v in poses.items():
        if name.startswith("Wave"):
            v[:, :2] *= np.sqrt(volume(base)/volume(v))
            v[:, 1] -= v[:, 1].min()
    mesh["weights"] = [0.] * len(poses)
    mesh["extras"] = {"targetNames": list(poses)}
    prim["targets"] = [dict(POSITION=add(v-base, "VEC3", True),
                            NORMAL=add(normals(v)-rest, "VEC3")) for v in poses.values()]
    doc["nodes"][0]["name"] = mesh["name"] = "Mudbeast"
    doc["animations"] = []
    for clip, duration in DURATION.items():
        # Preserve the exact wave knots while sampling the two independent sacs.
        t = np.linspace(0., duration, (SAMPLES*6 if clip == "move" else round(60*duration))+1)
        frames = (keys(clip, s) for s in t)
        values = np.array([[frame.get(k, 0.) for k in poses] for frame in frames])
        doc["animations"].append(dict(name=clip,
            samplers=[dict(input=add(t, "SCALAR", True), output=add(values.ravel(), "SCALAR"),
                           interpolation="LINEAR")],
            channels=[dict(sampler=0, target=dict(node=0, path="weights"))]))
    doc["buffers"][0]["byteLength"] = len(blob)
    doc["asset"]["generator"] = "FightParty / mudbeast"
    meta = json.dumps(doc, separators=(",", ":")).encode()
    meta += b" " * (-len(meta) % 4)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28+len(meta)+len(blob), len(meta), b"JSON")
                       + meta + struct.pack("<I4s", len(blob), b"BIN\0") + blob)
    print(OUTPUT.name, len(faces), "triangles,", len(poses), "shape keys,", list(DURATION))


if __name__ == "__main__":
    build()
