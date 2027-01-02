"""Author the small unlit surfaces for the standalone scene. Run from repo root with Pillow."""
from io import BytesIO
from pathlib import Path
import json
import math
import struct
from PIL import Image, ImageDraw, ImageOps

assets = Path("spectacles/WaykinLens/Assets")
for name in ("UI", "Publish", "Lira"):
    (assets / name).mkdir(parents=True, exist_ok=True)
glyph = Image.open("docs/assets/companion/generated/glyphs/Lira_Glyph_Dawn.png").convert("RGBA")
glyph.resize((256, 256), Image.Resampling.LANCZOS).save(assets / "UI/Lira_Glyph_Dawn.png")
glyph.resize((512, 512), Image.Resampling.LANCZOS).save(assets / "Publish/Icon.png")
# Keep the whole emblem within the central crop of the 3:4 card.
preview = ImageOps.fit(glyph, (1080, 1440), method=Image.Resampling.LANCZOS)
preview.save(assets / "Publish/Preview_3x4.png")

shadow = Image.new("RGBA", (256, 256))
shadow.putdata([(27, 45, 50, round(155 * max(0, 1 - ((x-127.5)**2 + (y-127.5)**2) / 16384)**2))
                for y in range(256) for x in range(256)])
shadow.save(assets / "Lira/lira_shadow_256.png")

# One prefab supplies immutable meshes and materials for the pooled scene visuals.
doc = dict(asset={"version": "2.0"}, scene=0, scenes=[dict(name="Scene", nodes=[])],
           extensionsUsed=["KHR_materials_unlit"], buffers=[], bufferViews=[], accessors=[],
           nodes=[], textures=[], images=[], meshes=[], materials=[])
data = bytearray()


def view(content):
    index = len(doc["bufferViews"])
    doc["bufferViews"].append(dict(buffer=0, byteOffset=len(data), byteLength=len(content)))
    data.extend(content)
    data.extend(bytes(-len(data) % 4))
    return index


def accessor(values, kind, scalar="f"):
    index = len(doc["accessors"])
    flat = [x for row in values for x in row]
    item = dict(bufferView=view(struct.pack("<" + str(len(flat)) + scalar, *flat)), count=len(values),
                type=kind, componentType=5126 if scalar == "f" else 5123)
    doc["bufferViews"][item["bufferView"]]["target"] = 34963 if kind == "SCALAR" else 34962
    if kind == "VEC3":
        item.update(min=list(map(min, zip(*values))), max=list(map(max, zip(*values))))
    doc["accessors"].append(item)
    return index


def surface(name, color, image=None, ball=False):
    w, h = (18, 12) if ball else (1, 1)
    vertices, normals, uv, indices = [], [], [], []
    for y in range(h + 1):
        for x in range(w + 1):
            u, v = x / w, y / h
            a, b = u * 2 * math.pi, (v - .5) * math.pi
            normal = (math.cos(a)*math.cos(b), math.sin(b), math.sin(a)*math.cos(b))
            normals.append(normal if ball else (0, 0, 1))
            vertices.append(tuple(.005 * t for t in normal) if ball else ((u-.5)*.01, (v-.5)*.01, 0))
            uv.append((u, 1-v))
            if x < w and y < h:
                i = y * (w+1) + x
                indices.extend([(j,) for j in (i, i+1, i+w+2, i, i+w+2, i+w+1)])
    attr = dict(POSITION=accessor(vertices, "VEC3"), NORMAL=accessor(normals, "VEC3"))
    if image:
        attr["TEXCOORD_0"] = accessor(uv, "VEC2")
    index = len(doc["nodes"])
    base = dict(baseColorFactor=color)
    if image:
        raw = BytesIO()
        image.save(raw, format="PNG")
        base.update(baseColorTexture=dict(index=len(doc["textures"])))
        doc["textures"].append(dict(source=len(doc["images"])))
        doc["images"].append(dict(mimeType="image/png", bufferView=view(raw.getvalue())))
    mat = dict(name=name, extensions={"KHR_materials_unlit": {}}, doubleSided=True, pbrMetallicRoughness=base,
               alphaMode="BLEND" if image or color[3] < 1 else "OPAQUE")
    doc["materials"].append(mat)
    doc["meshes"].append(dict(name=name, primitives=[dict(attributes=attr, material=index,
                                indices=accessor(indices, "SCALAR", "H"))]))
    doc["nodes"].append(dict(name=name, mesh=index))
    doc["scenes"][0]["nodes"].append(index)


def plate(color, radius, stroke):
    img = Image.new("RGBA", (512, 256))
    ImageDraw.Draw(img).rounded_rectangle((1, 1, 510, 254), radius, color, stroke, width=3)
    return img


white = [1, 1, 1, 1]
surface("Night", white, plate("#1E2430EE", 30, "#537079"))
surface("Guide", white, plate("#236760", 63, "#76D0BE"))
surface("Neutral", white, plate("#304358", 63, "#728D99"))
surface("Hover", white, plate("#41695F", 63, "#FFDA94"))
surface("Glyph", white, glyph.resize((256, 256), Image.Resampling.LANCZOS))
surface("Shadow", white, shadow)
surface("Echo", [.81, .69, .55, .22])
surface("Fallback", [.81, .69, .55, 1], ball=True)
surface("Point", [1, .75, .22, 1], ball=True)
for name, rgb in (("Investigate", "E0B040"), ("Alert", "D17A4A"), ("Celebrate", "D4A45A")):
    # glTF base-color factors are linear. Keep the indicator palette independent of the body atlas.
    color = [((int(rgb[start:start+2], 16) / 255 + .055) / 1.055) ** 2.4 for start in (0, 2, 4)]
    surface(name, color + [1], ball=True)
doc["buffers"].append(dict(byteLength=len(data)))
js = json.dumps(doc, separators=(",", ":")).encode()
js += b" " * (-len(js) % 4)
(assets / "UI/Surfaces.glb").write_bytes(
    struct.pack("<4sIII4s", b"glTF", 2, 28 + len(js) + len(data), len(js), b"JSON") +
    js + struct.pack("<I4s", len(data), b"BIN\0") + data)
