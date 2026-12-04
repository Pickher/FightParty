"""Transfer the deployed Liberator's painted UVs to the articulated, lit game model."""

from io import BytesIO

import numpy as np
from PIL import Image
from scipy.ndimage import maximum_filter

from rigid_glb import palette_png


# Same ordered finishes as the hinge caps, launcher wells and sockets in the rig.
# Match the graphite, garnet and warm engine throats of the uploaded shell.
HARDWARE = [
    (103, 90, 104), (94, 54, 70), (55, 54, 65), (158, 156, 172),
    (28, 29, 36), (137, 66, 71), (197, 188, 194), (40, 55, 70),
    (95, 144, 164), (236, 172, 114),
]


def _encode(rgb, fmt, **options):
    data = BytesIO()
    Image.fromarray(np.rint(np.clip(rgb, 0, 1) * 255).astype(np.uint8)).save(data, fmt, **options)
    return data.getvalue()


def _ramp(values, low, high):
    t = np.clip((values - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _paint(doc, blob):
    mat = doc["materials"][doc["meshes"][0]["primitives"][0]["material"]]
    # The source stores its entire prelit image in the glTF emission slot.
    texture = doc["textures"][mat["emissiveTexture"]["index"]]
    view = doc["bufferViews"][doc["images"][texture["source"]]["bufferView"]]
    start = view.get("byteOffset", 0)
    with Image.open(BytesIO(blob[start:start + view["byteLength"]])) as img:
        rgb = np.asarray(img.convert("RGB").resize((1024, 1024), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0

    # Recover dark painted armour and retain raised silver edges at the game's
    # overhead exposure. A modest shadow lift also keeps the aft pylons legible.
    albedo = 0.075 + 0.88 * rgb**0.73
    r, g, b = rgb.transpose(2, 0, 1)
    warm = _ramp(r - b, 0.11, 0.32) * _ramp(r, 0.45, 0.8)
    cyan = _ramp(b - r, 0.11, 0.33) * _ramp(g - r, 0.075, 0.25) * _ramp(g, 0.44, 0.77)
    glow = np.maximum(warm, cyan)
    # Include the near-white cores connected to coloured vent glow, while
    # ordinary bright scratches and armour highlights continue to respond to light.
    cores = maximum_filter(glow, size=7) * _ramp(rgb.min(axis=2), 0.60, 0.90)
    emissive = rgb * np.maximum(glow, cores)[:, :, None]
    return _encode(albedo, "JPEG", quality=94, subsampling=0), _encode(emissive, "PNG", optimize=True)


def install_livery(doc, deployed_doc, deployed_blob, put_view):
    """Append the source-UV skin to a completed rigid_glb document. Return its material index."""
    # The palette remains nearest-filtered on exposed hardware. Its positions
    # in the original atlas stay fixed so mechanical UVs need no remapping.
    pbr = doc["materials"][0]["pbrMetallicRoughness"]
    tex = doc["textures"][pbr["baseColorTexture"]["index"]]
    doc["images"][tex["source"]]["bufferView"] = put_view(palette_png(np.array(HARDWARE) / 255.0))
    # Retint the nozzles' emissive swatch from ion blue to the donor's amber.
    lamps = doc["textures"][doc["materials"][0]["emissiveTexture"]["index"]]
    rgb = np.zeros((len(HARDWARE), 3))
    rgb[-2:] = ((0.10, 0.18, 0.22), (0.74, 0.43, 0.19))
    doc["images"][lamps["source"]]["bufferView"] = put_view(palette_png(rgb))

    sampler = len(doc["samplers"])
    doc["samplers"].append({"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497})
    paint, glow = _paint(deployed_doc, deployed_blob)
    def add_texture(name, mime, raw):
        image = len(doc["images"])
        doc["images"].append({"name": name, "mimeType": mime, "bufferView": put_view(raw)})
        index = len(doc["textures"])
        doc["textures"].append({"sampler": sampler, "source": image})
        return {"index": index}

    skin = add_texture("Liberator hull paint", "image/jpeg", paint)
    lamps = add_texture("Liberator vent illumination", "image/png", glow)
    index = len(doc["materials"])
    doc["materials"].append({
        "name": "Garnet hull and machined steel",
        "pbrMetallicRoughness": {"baseColorTexture": skin, "metallicFactor": 0.25, "roughnessFactor": 0.53},
        "emissiveTexture": lamps, "emissiveFactor": [0.5, 0.5, 0.5],
        "doubleSided": True,
    })
    return index
