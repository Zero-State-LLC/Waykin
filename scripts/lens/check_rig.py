"""Validate the exported skin in a clean, background Blender process (--factory-startup)."""
from pathlib import Path
import bpy

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30
model = Path("spectacles/WaykinLens/Assets/Lira/Lira_Spectacles.glb")
bpy.ops.import_scene.gltf(filepath=str(model.resolve()))
arm = next(obj for obj in scene.objects if obj.type == 'ARMATURE')
body = next(obj for obj in scene.objects if obj.type == 'MESH')


def height_range():
    bpy.context.view_layer.update()
    ev = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
    levels = [(ev.matrix_world @ v.co).z for v in ev.data.vertices]
    return min(levels), max(levels)


arm.animation_data_clear()
arm.data.pose_position = 'REST'
floor, top = height_range()
print('Rest pose (metres)', floor, top)
assert abs(floor) < .001 and abs(top - .72) < .001
assert len(arm.data.bones) == 25
assert len(body.data.materials) == 1
assert len(bpy.data.actions) == 6
arm.data.pose_position = 'POSE'
arm.animation_data_create()
worst = 0
for action in bpy.data.actions:
    arm.animation_data.action = action
    arm.animation_data.action_slot = action.slots[0]
    levels = []
    for frame in range(round(action.frame_range.x), round(action.frame_range.y) + 1):
        scene.frame_set(frame)
        levels.append(height_range()[0])
    drift = max(map(abs, levels))
    print(action.name, len(levels), 'sampled frames, maximum ground error (metres)', drift)
    worst = max(drift, worst)
assert worst < .001, 'Check the root correction in export_lira.py'
