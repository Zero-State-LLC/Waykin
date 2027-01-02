"""Run in background Blender with Lira_AR_Base_with_clips.blend, without saving the source.
Bake a Dawn palette atlas into one skinned primitive so the Lens needs no live lighting.
"""
from pathlib import Path
import json
import struct

import bpy
from mathutils import Vector

out = Path('spectacles/WaykinLens/Assets/Lira').resolve()
out.mkdir(exist_ok=True, parents=True)
target = out / 'Lira_Spectacles.glb'
scene = bpy.context.scene
rig = bpy.data.objects['LiraArmature']
rig.data.pose_position = 'REST'
scene.render.fps = 30
scene.frame_set(1)
bpy.context.view_layer.update()

palette = ['E8D9C4', '35515B', 'D4A45A', '7A9E99', 'BE7359', 'FFEFA3', 'B1FBF3', 'FFF5E5']
slots = {name: i for i, name in enumerate(('Body', 'Accent', 'Glow', 'Filament', 'InnerEar', 'Eyes'))}
# Keep the authored eyes and add two inset shapes for readability at distance.
for side in (-1, 1):
    for kind, radius, pos in [
        ("Pupil", (.012, .0075, .0175), (side * .040, -.245, .425)),
        ("Reflection", (.0047, .0038, .0055), (side * .040 - .004, -.252, .433))
    ]:
        bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, location=pos)
        eye = bpy.context.object
        eye.name = kind + ("L" if side > 0 else "R")
        eye.scale = radius
        eye.data.materials.append(bpy.data.materials["MAT_Lira_Accent"])
        eye.vertex_groups.new(name="Head").add(list(range(len(eye.data.vertices))), 1, 'REPLACE')
bpy.context.view_layer.update()
meshes = []
for obj in list(scene.objects):
    if obj.type != 'MESH':
        continue
    # Shadow is rendered separately. Rig control markers aren't body geometry.
    if not obj.data.materials:
        bpy.data.objects.remove(obj, do_unlink=True)
        continue
    meshes.append(obj)
    world = obj.matrix_world.copy()
    if obj.parent_type == 'BONE':
        group = obj.vertex_groups.get(obj.parent_bone) or obj.vertex_groups.new(name=obj.parent_bone)
        group.add(list(range(len(obj.data.vertices))), 1, 'REPLACE')
    obj.parent = None
    obj.matrix_world = world
    obj.modifiers.clear()
    bpy.context.view_layer.objects.active = obj
    if len(obj.data.polygons) > 48:
        dec = obj.modifiers.new('Mobile', 'DECIMATE')
        dec.ratio = 0.56
        bpy.ops.object.modifier_apply(modifier=dec.name)
    # Assign one strip per colour. Shade with static local normals, never real-world light.
    if obj.name.startswith("Lira_InnerEar"):
        world.translation.y -= .017
        world.translation.z -= .009
    if obj.name.startswith("Lira_TempleMark"):
        world.translation.z += .009
    if obj.name == "CoreGlow":
        world.translation.y -= .013
    obj.data.transform(world)
    obj.matrix_world = world.Identity(4)
    obj.data.update()
    while obj.data.uv_layers:
        obj.data.uv_layers.remove(obj.data.uv_layers[0])
    uv = obj.data.uv_layers.new(name='Dawn')
    for face in obj.data.polygons:
        kind = obj.data.materials[face.material_index].name.removeprefix('MAT_Lira_')
        if obj.name.startswith('Filament'):
            kind = 'Filament' if obj.name == 'Filament' else 'Glow'
        shade = 7 if obj.name.startswith("Reflection") else slots[kind]
        for i in face.loop_indices:
            v = obj.data.vertices[obj.data.loops[i].vertex_index]
            light = v.normal.dot(Vector((0.39, -0.48, 0.78)))
            u = 0.94 if shade in (2, 5, 7) else 0.5 + 0.47 * light
            uv.data[i].uv = (u, (shade + 0.5) / 8)

bpy.ops.object.select_all(action='DESELECT')
for obj in meshes:
    obj.select_set(True)
bpy.context.view_layer.objects.active = bpy.data.objects['Body']
bpy.ops.object.join()
body = bpy.context.object
body.name = 'Lira_Dawn'
body.data.name = 'Lira_Dawn'
body.parent = rig
body.modifiers.new('Armature', 'ARMATURE').object = rig
bpy.ops.object.vertex_group_limit_total(limit=4)
bpy.ops.object.vertex_group_normalize_all(lock_active=False)
points = [v.co.z for v in body.data.vertices]
factor = .72 / (max(points) - min(points))
rig.scale = (factor,) * 3
rig.location.z = -min(points) * factor
rig.data.pose_position = 'POSE'
bpy.context.view_layer.update()

atlas = bpy.data.images.new("Dawn", width=512, height=512, alpha=False)
pixels = []
for color in palette:
    rgb = [((int(color[i:i + 2], 16) / 255 + .055) / 1.055) ** 2.4 for i in (0, 2, 4)]
    row = []
    for x in range(512):
        t = x / 511
        row.extend([min(1, c * (.23 + .89 * t) + .022 * t ** 4) for c in rgb] + [1])
    pixels.extend(row * 64)
atlas.pixels[:] = pixels
atlas.filepath_raw = str(out / 'Dawn.png')
atlas.file_format = 'PNG'
atlas.save()
mat = bpy.data.materials.new('Mat_Lira_Body_Dawn')
if bpy.app.version < (5, 0, 0):
    mat.use_nodes = True
tree = mat.node_tree
tree.nodes.clear()
node = tree.nodes.new('ShaderNodeTexImage')
node.image = bpy.data.images.load(atlas.filepath_raw)
emit = tree.nodes.new('ShaderNodeEmission')
output = tree.nodes.new('ShaderNodeOutputMaterial')
tree.links.new(node.outputs['Color'], emit.inputs['Color'])
tree.links.new(emit.outputs[0], output.inputs[0])
body.data.materials.clear()
body.data.materials.append(mat)
for face in body.data.polygons:
    face.material_index = 0
# Bake ground contact into Root in the native rig's local space at every exported frame.
# Sample a whole action before adding keys, so corrections never feed the next sample.
rig.animation_data.use_nla = False
root = rig.pose.bones["Root"]
basis = root.bone.matrix_local.to_3x3().inverted()
for action in list(bpy.data.actions):
    rig.animation_data.action = action
    rig.animation_data.action_slot = action.slots[0]
    samples = []
    for frame in range(int(action.frame_range.x), int(action.frame_range.y) + 1):
        scene.frame_set(frame)
        ev = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
        floor = min((ev.matrix_world @ v.co).z for v in ev.data.vertices)
        samples.append((frame, root.location.copy() + basis @ Vector((0, 0, -floor / factor))))
    for frame, pos in samples:
        root.location = pos
        root.keyframe_insert(data_path="location", frame=frame)
rig.animation_data.action = bpy.data.actions["Lira_Idle"]
scene.frame_set(1)
rig.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=str(target), export_format='GLB', use_selection=True, export_yup=True,
    export_animations=True, export_animation_mode='ACTIONS', export_force_sampling=True,
    export_frame_range=False, export_skins=True, export_all_influences=False,
    export_texcoords=True, export_normals=True, export_tangents=False,
    export_image_format='AUTO', export_draco_mesh_compression_enable=False)

# Explicitly use KHR_materials_unlit, including for importers that interpret emission as PBR.
data = target.read_bytes()
length = struct.unpack_from('<I', data, 12)[0]
doc = json.loads(data[20:20 + length])
binary = data[20 + length:]
assert len(doc['images']) == 1 and len(doc['textures']) == 1
doc['materials'] = [dict(name=mat.name, extensions={'KHR_materials_unlit': {}},
                         pbrMetallicRoughness=dict(baseColorTexture=dict(index=0)))]
doc['extensionsUsed'] = ['KHR_materials_unlit']
doc['scenes'][0]['name'] = 'Scene'
# Skinning uses the joint matrices. Only the joints should inherit the armature transform.
# Keep the untransformed skinned geometry at scene root for strict glTF importers.
node_id, node = next((i, n) for i, n in enumerate(doc['nodes']) if 'skin' in n)
assert not {'translation', 'rotation', 'scale', 'matrix', 'children'}.intersection(node)
roots = doc['scenes'][0]['nodes']
if node_id not in roots:
    parent = next(n for n in doc['nodes'] if node_id in n.get('children', []))
    parent['children'].remove(node_id)
    roots.append(node_id)
packed = json.dumps(doc, separators=(',', ':')).encode()
packed += b' ' * (-len(packed) % 4)
target.write_bytes(struct.pack('<4sIII4s', b'glTF', 2, 20 + len(packed) + len(binary),
                               len(packed), b'JSON') + packed + binary)
tris = sum(doc['accessors'][p['indices']]['count'] // 3 for m in doc['meshes'] for p in m['primitives'])
actions = {a['name'] for a in doc['animations']}
print(target, target.stat().st_size, 'bytes', tris, 'triangles', len(doc['skins'][0]['joints']), 'bones', actions)
assert tris <= 15000 and len(doc['skins'][0]['joints']) == 25 and target.stat().st_size <= 4_000_000
assert actions == {'Lira_' + s for s in ['Idle', 'Celebrate', 'Alert', 'Follow', 'Investigate', 'Spawn']}
