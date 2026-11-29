# DYSTOPIA: first playable MVP

A small first-person survival prototype with an old-school realistic survival look: a forested island with
pine and fir forest, meadows, a rocky mountain, beaches and sea. Built in **Godot 4.7** (Forward+).
All assets are original or legally reusable (CC0 / OFL). No assets from other games are used.

![Spawn](screenshots/01_spawn_view.png)

## Play

- **Double-click** `Play Dystopia.command`, or run `godot --path .` in this folder.
- Edit the project with `godot -e --path .`.

| Key | Action |
|---|---|
| W A S D | Move |
| Mouse | Look |
| Shift | Sprint |
| Space | Jump |
| Ctrl / C | Crouch |
| Tab / I | Open / close inventory |
| 1-6, mouse wheel | Select hotbar slot (tools appear in your hand) |
| Left mouse | Swing held tool |
| Esc | Pause / close inventory |
| F12 | Screenshot (saved to the Godot user folder) |

In the inventory, drag items between slots (backpack and belt) and right-click a stack to split it.

## What's in the MVP

- **Island** (~400 m across): procedural heightmap with hills, a ridged rocky mountain, a beach ring and the sea.
  The terrain shader blends 6 photo-scanned PBR materials (grass, dry grass, forest floor, dirt, rock, sand)
  by slope, height and a forest mask, with triplanar rock on cliffs and anti-tiling.
- **Vegetation**: about 880 conifers (4 fir and 3 pine variants generated in Blender from branch cards rendered
  from scanned saplings), about 107k grass clumps (cards rendered from scanned grass), scanned ferns, saplings,
  wind animation on everything.
- **Props**: scanned mossy rocks, boulders, cliffs, stumps, dead logs, branches, and a campfire with fire,
  smoke, embers and a flickering light at the spawn clearing.
- **Atmosphere**: HDRI sky with real clouds, sun with 4-split soft shadows, depth and volumetric fog,
  SSAO, AgX tonemapping, glow, colour adjustment, FSR2 temporal upscaling/AA.
- **Player**: a rigged human (MakeHuman CC0, generated with MPFB in Blender). A procedural animator drives the
  skeleton: walk and run cycles, jump, crouch, torso following the camera pitch, and two-bone IK hands.
  As in classic survival games, the first-person view shows arms and hands holding the tool; the full body casts the
  player's shadow and appears in the inventory preview.
- **Movement**: walk / sprint / crouch / jump, ground and air acceleration, gravity, slope limits, collision with
  terrain, trees, rocks and cliffs, head-bob, sprint FOV, landing dip, viewmodel sway.
- **Inventory**: 30-slot backpack, 6-slot belt (hotbar), 4 equipment slots, live 3D character preview,
  item info card, drag & drop, stack split. Items: Wood, Stone, Metal Fragments, Cloth, Stone Hatchet,
  Stone Pickaxe, Torch (rendered icons and 3D models).
- **HUD**: health / hunger / thirst bars (hunger and thirst drain slowly), hotbar, crosshair, item-name toast,
  pause overlay.

## Project layout

```
scenes/            main.tscn, player.tscn, ui/game_ui.tscn
scripts/core/      main.gd (boot), game_manager.gd (state + mouse), input_setup.gd (key bindings), autotest.gd
scripts/world/     island_map.gd (heights / masks), terrain.gd (mesh + collider), world.gd (builds the island)
scripts/environment/ sky_environment.gd, water.gd, vegetation.gd, props.gd, campfire_fx.gd
scripts/player/    player_controller.gd, player_camera.gd, player_stats.gd, player_body.gd,
                   character_animator.gd, player_interaction.gd
scripts/inventory/ item_data.gd, item_database.gd, inventory.gd
scripts/ui/        ui_style.gd, slot_ui.gd, hud.gd, inventory_ui.gd, game_ui.gd
shaders/           terrain, water, foliage, grass, fp_body (viewmodel clipping), ui_blur
assets/            imported game assets (models, textures, sky, icons, fonts)
tools/             asset pipeline: Blender scripts (character, trees, foliage cards, items + icons),
                   Poly Haven downloader, import patcher
source_assets/     raw downloads (ignored by Godot)
screenshots/       output of the automated playtest
```

## Automated playtest

```
godot --path . -- --autotest          # full: 26 checks + screenshots -> screenshots/results.txt
godot --path . -- --autotest=shots    # visual pass only
godot --path . -- --autotest=perf     # per-feature FPS / GPU cost table
```

The playtest drives the real game through Godot's input system (key presses, mouse motion). It checks
movement, sprint, jump, gravity, tree collision, mouse look, opening and closing the inventory (mouse release
and recapture, no camera turn or walking while open), pause, hotbar equip and tool swing, and saves screenshots.
Don't move the mouse over the game window while it runs: the window captures the real mouse.

## Rebuilding assets

```
python3 tools/fetch_polyhaven.py source_assets/textures tex 2k <asset...>     # Python stdlib only
blender -b -P tools/blender/render_cards.py -- source_assets/models assets/textures/foliage
blender -b -P tools/blender/make_trees.py -- .
blender -b -P tools/blender/make_items.py -- .
blender -b -P tools/blender/make_character.py -- assets/models/character/survivor.glb   # needs the MPFB extension
godot --headless --path . --import && python3 tools/patch_imports.py . && godot --headless --path . --import
```

`patch_imports.py` matters: textures loaded from code must be imported with VRAM compression and mipmaps.
Without it the game runs about 4x slower.

## Performance

Measured on an Apple M1 at 1600x900: about 48-50 FPS at spawn (vsync 60), world generation about 4.5 s.

## Credits and licences

- Textures, HDRI and scanned models: **Poly Haven** (CC0), https://polyhaven.com:
  leafy_grass, sparse_grass, forrest_ground_01, forest_ground_04, lichen_rock, coast_sand_01, knotted_pine_bark,
  bark_brown_02, hessian_230, rough_linen, rusty_metal, kloofendal_48d_partly_cloudy_puresky,
  rock_moss_set_01/02, boulder_01, namaqualand_boulder_02/05, mountainside, fern_02, tree_stump_01/02,
  dead_tree_trunk, dry_branches_medium_01, stone_fire_pit, fir_sapling, pine_sapling_small, grass_medium_01, stone_01.
- Human character: **MakeHuman** system assets (CC0) via **MPFB 2** for Blender.
- Fonts: **Oswald** and **Roboto Condensed** (SIL Open Font License, see assets/fonts/).
- Engine: Godot 4.7 (MIT). Trees, items, icons, shaders and code were made for this project.

## Not in this MVP (by design)

Multiplayer, crafting, building, gathering and resource nodes, animals, day/night, audio, saving.
