"""Build the player survivor with MPFB (MakeHuman for Blender, CC0 assets) and export a GLB for Godot.
Run: blender -b --factory-startup? (no: MPFB must be enabled) -> blender -b -P make_character.py -- <out.glb>
"""
import bpy, sys, os

from bl_ext.user_default.mpfb.services.humanservice import HumanService
from bl_ext.user_default.mpfb.services.exportservice import ExportService

out = sys.argv[sys.argv.index("--") + 1]

# Empty scene
bpy.ops.wm.read_factory_settings(use_empty=True)

info = HumanService._create_default_human_info_dict()
info["name"] = "Survivor"
info["phenotype"].update({
    "gender": 1.0, "age": 0.5, "muscle": 0.62, "weight": 0.52,
    "proportions": 0.75, "height": 0.55,
    "race": {"asian": 0.1, "caucasian": 0.8, "african": 0.1},
})
info["rig"] = "game_engine"
info["eyes"] = "low-poly/low-poly.mhclo"
info["eyebrows"] = "eyebrow001/eyebrow001.mhclo"
info["eyelashes"] = ""
info["hair"] = "short02/short02.mhclo"
info["teeth"] = ""
info["tongue"] = ""
info["skin_mhmat"] = "young_caucasian_male/young_caucasian_male.mhmat"
info["skin_material_type"] = "MAKESKIN"
info["clothes_material_type"] = "MAKESKIN"
info["eyes_material_type"] = "MAKESKIN"
info["clothes"] = ["male_casualsuit05/male_casualsuit05.mhclo", "shoes03/shoes03.mhclo"]

settings = HumanService.get_default_deserialization_settings()
settings["subdiv_levels"] = 0
settings["scale"] = 0.1
basemesh = HumanService.deserialize_from_dict(info, settings)

# Bake clothes masks into the body (removes skin hidden under clothes) and delete helper geometry.
ExportService.bake_modifiers_remove_helpers(basemesh, bake_masks=True, bake_subdiv=False, remove_helpers=True)

# Remove shape keys (targets are baked into the mesh shape already) so the GLB is light.
for ob in bpy.data.objects:
    if ob.type == 'MESH' and ob.data.shape_keys:
        ob.active_shape_key_index = 0
        bpy.context.view_layer.objects.active = ob
        ob.shape_key_add(name="__mix", from_mix=True)
        for kb in list(ob.data.shape_keys.key_blocks):
            ob.shape_key_remove(kb)

for ob in bpy.data.objects:
    print("OBJ", ob.name, ob.type, ob.parent.name if ob.parent else None,
          len(ob.data.vertices) if ob.type == 'MESH' else "",
          [m.type for m in ob.modifiers] if ob.type == 'MESH' else "")

bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_apply=True,
                          export_animations=False, export_skins=True, export_yup=True)
print("EXPORTED", out)
