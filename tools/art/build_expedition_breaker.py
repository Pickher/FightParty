"""Build the 4 m carried vehicle in +Z, using the original maps and lamp mask."""
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "data/forces/远征军/破阵战车/source"
OUT = ROOT / "assets/models/expedition_breaker/expedition_breaker.glb"


def build():
    original = (SOURCE / "model_source.glb").read_bytes()
    length = struct.unpack_from("<I", original, 12)[0]
    doc = json.loads(original[20:20 + length])
    data = bytearray(original[28 + length:])

    # The original mesh is already in the nose-forward coordinate system.
    mesh = doc["meshes"][0]
    doc["nodes"][0]["name"] = mesh["name"] = "Breaker"
    attr = doc["accessors"][mesh["primitives"][0]["attributes"]["POSITION"]]
    view = doc["bufferViews"][attr["bufferView"]]
    assert attr["type"] == "VEC3" and attr["componentType"] == 5126
    offset = view.get("byteOffset", 0) + attr.get("byteOffset", 0)
    stride = view.get("byteStride", 12)
    low, high = attr["min"], attr["max"]
    scale = 4.0 / (high[2] - low[2])
    origin = [(low[0]+high[0])/2, low[1], (low[2]+high[2])/2]

    def convert(xyz):
        return [(v - base) * scale for v, base in zip(xyz, origin)]

    for i in range(attr["count"]):
        start = offset + stride * i
        coords = struct.unpack_from("<3f", data, start)
        struct.pack_into("<3f", data, start, *convert(coords))
    attr.update(min=convert(low), max=convert(high))

    lamps = (SOURCE / "texture_emissive.png").read_bytes()
    doc["bufferViews"].append({"buffer": 0, "byteOffset": len(data), "byteLength": len(lamps)})
    doc["images"].append({"name": "lamps", "mimeType": "image/png",
                          "bufferView": len(doc["bufferViews"])-1})
    doc["textures"].append({"sampler": 0, "source": len(doc["images"])-1})
    doc["materials"][0].update(emissiveTexture={"index": len(doc["textures"])-1},
                               emissiveFactor=[1.0, 1.0, 1.0])
    data.extend(lamps)
    doc["buffers"][0]["byteLength"] = len(data)
    data.extend(bytes(-len(data) % 4))
    raw = json.dumps(doc, separators=(",", ":")).encode()
    raw += b" " * (-len(raw) % 4)
    header = struct.pack("<4sIIII", b"glTF", 2, 28+len(raw)+len(data), len(raw), 0x4E4F534A)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(header + raw + struct.pack("<I4s", len(data), b"BIN\0") + data)


if __name__ == "__main__":
    build()
