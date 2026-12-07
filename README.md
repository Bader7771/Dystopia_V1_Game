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
| Space (on the beach at start) | Wake up |
| E | Collect pickups, open loot crates |
| Tab / I | Open / close inventory |
| 1-6, mouse wheel | Select hotbar slot (tools and weapons appear in your hands) |
| Left mouse (hold) | Swing tool / attack (hatchet chops trees, pickaxe mines stone); AK-47: fire (automatic); bow: hold to draw, release to shoot; spear: thrust |
| Right mouse (hold) | AK-47: aim down the sights; spear: throwing stance (then left click throws) |
| R | Reload the AK-47 (uses Rifle Ammo from the inventory) |
| F | Inspect the AK-47 (shooting, aiming or reloading interrupts it) |
| E (on a dead animal) | Harvest raw meat, animal hide and arrows stuck in it |
| Esc | Pause / close inventory |
| F12 | Screenshot (saved to the Godot user folder) |

In the inventory, drag items between slots (backpack, belt, the six equipment slots and an open crate), right-click a
stack to split it, double-click to wear clothing, eat or use an item, or move items between crate and backpack.
Click an item to select it (details + USE / SPLIT / DROP); hover for a tooltip; drag an item out of the panels onto
the world to drop it on the ground. The crafting panel on the right lists every recipe: pick one, set the amount and
press CRAFT. The materials are taken when the job is queued; cancel a job (✕) to get them back; crafting continues
with the inventory closed.
Command-line options: `-- --seed=N` (fixed world layout), `-- --skip-intro` (start awake).

## Weapons and wildlife

- **AK-47** (rare): the only guaranteed one is in the most remote crate (a hill stash or the far camp), with a
  partly loaded magazine and spare Rifle Ammo. 30-round magazine stored on the item itself, hitscan with spread
  (tighter when aiming, wider when moving), camera recoil, muzzle flash, ejected casings, R to reload.
- **Bow + arrows**: hold to draw (power and accuracy grow with the draw), arrows fly as projectiles with gravity,
  stick into trees / ground and can be picked up again; arrows that stay in an animal come back when you harvest it.
  At full draw the arrow's tip sits on the crosshair, and the shot leaves from the arrow you see, toward the point
  under the crosshair, so what you see is the line it flies.
- **Spear**: two-handed thrust (long reach), or hold right mouse for the throwing stance and click to throw it.
- **Wolves** hunt in packs of 2-3 in the forests; **bears** are rarer, slower and much tougher, and only attack
  when you get close or hurt them. Both wander, notice you (sight + hearing; crouching helps), growl, chase,
  attack, give up when you get away and return home. Gunshots carry far and alert animals.
- Kill an animal and press **E** on the carcass for Raw Meat (edible, a bit risky) and Animal Hide.
- If your health reaches zero you collapse and wake up again on the beach (inventory kept).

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
- **Player**: a rigged human survivor (adult man, brown skin, shaved head, no beard; MakeHuman CC0, generated
  with MPFB in Blender). A procedural animator drives the
  skeleton: walk and run cycles, jump, crouch, torso following the camera pitch, and two-bone IK hands.
  As in classic survival games, the first-person view shows arms and hands holding the tool; the full body casts the
  player's shadow and appears in the inventory preview.
- **Movement**: walk / sprint / crouch / jump, ground and air acceleration, gravity, slope limits, collision with
  terrain, trees, rocks and cliffs, head-bob, sprint FOV, landing dip, viewmodel sway.
- **Inventory** (over the live, lightly blurred world): full-body 3D survivor (drag to turn him), six equipment
  slots (head, chest armour, jacket/shirt, gloves, pants, boots), 30-slot backpack, 6-slot belt (hotbar), selected
  item panel, cursor tooltips, drag & drop, stack split, drop to the ground, and the crafting panel.
- **Crafting**: 12 recipes (stone hatchet and pickaxe, torch, spear, bow, arrows, leather helmet, hide chest armour,
  leather gloves, T-shirt, jeans, bandage) with required / owned materials, amount, total output and time, a queue
  of up to 8 jobs with progress, and cancel with refund. Finished items go into the inventory (or onto the ground
  if it is full).
- **HUD**: health / hunger / thirst bars (hunger and thirst drain slowly), hotbar, crosshair, item-name toast,
  pause overlay.

## First survival experience

- **Wake-up**: a new game opens on a cinematic shot of the survivor asleep in underwear on the grass by the
  beach, with a "PRESS SPACE TO WAKE UP" prompt. Space plays a 5 s procedural stand-up (stir, elbows, sit, crouch,
  stand) while the camera glides into the eyes, then first-person play starts. Only on a new game.
- **Trees**: every conifer is a resource (name + health on the crosshair). The hatchet is required; hits within
  2.7 m do 19-26 damage with sound, wood chips and a wobble; the tree falls over with a crash, needles and dust,
  leaves a stump, and drops 3 log bundles.
- **Stone**: about 70 pale granite deposits (distinct from the dark mossy decorative rocks), mined with the pickaxe;
  they shake, chip and crumble into stone pickups. Decorative stones: ~260 medium rocks with collision, ~1100 small
  rocks and ~5000 pebbles in biome clusters and rubble around cliffs, seated on the slope, kept clear of trees,
  props, crates and each other. Layout is fixed per session seed.
- **Pickups**: 3D log bundles and stone chunks with physics; "E Collect Wood ×14"; stacks merge; with a full
  inventory the remainder stays on the ground; "+14 Wood" notifications.
- **Loot**: wooden supply crates at two camps, on beaches, in the forest and on hills. E opens the lid and a loot
  panel next to the inventory (Take All, drag, double-click). Contents are curated per location; the crates nearest
  the start hold the four clothing pieces.
- **Clothing and armour**: Worn T-Shirt or Field Jacket (one top at a time), Denim Jeans, Leather Boots, Leather
  Helmet, Hide Chest Armour, Leather Gloves. Wearing them changes the world body, the shadow, the inventory preview
  and the first-person arms (sleeves, gloves). Armour pieces absorb part of incoming damage (shown in the
  inventory, capped at 60%). The underwear stays visible wherever nothing covers it.
- **Audio**: synthesized hit, fall, break, pickup, cloth, crate and breathing sounds, plus surf and wind ambience
  that follow distance to the coast.

## Project layout

```
scenes/            main.tscn, player.tscn, ui/game_ui.tscn
scripts/core/      main.gd (boot), game_manager.gd (state + mouse), input_setup.gd (key bindings), autotest.gd
scripts/world/     island_map.gd (heights / masks), terrain.gd (LOD chunk meshes + collider), world.gd (builds the island),
                   world_streamer.gd (chunk streaming), military_monument.gd (core / streamed detail / FarProxy)
scripts/environment/ sky_environment.gd, water.gd, vegetation.gd, props.gd, campfire_fx.gd
scripts/player/    player_controller.gd, player_camera.gd, player_stats.gd, player_body.gd,
                   character_animator.gd, player_interaction.gd
scripts/player/    ... equipment_manager.gd, outfit.gd, wake_up_sequence.gd
scripts/gathering/ resource_node.gd, tree_resource_node.gd, rock_resource_node.gd, resource_manager.gd,
                   resource_pickup.gd, falling_tree.gd, impact_fx.gd
scripts/loot/      loot_container.gd, loot_manager.gd
scripts/inventory/ item_data.gd, item_database.gd, inventory.gd
scripts/weapons/   weapon_data.gd (per-item weapon stats), weapon_controller.gd (input -> attacks, ammo, reload),
                   hold_profiles.gd (first-person poses, grips, animation clips), projectile.gd (arrows, thrown spear)
scripts/player/    viewmodel.gd (first-person arms + item), arm_rig.gd (two-bone IK, palm frames, finger curls)
scripts/wildlife/  animal_species.gd, animal.gd (AI state machine), quadruped_rig.gd (procedural animation),
                   wildlife_manager.gd (spawning / respawning)
scripts/ui/        ui_style.gd, slot_ui.gd, hud.gd, weapon_hud.gd, inventory_ui.gd, game_ui.gd
shaders/           terrain, water, foliage, grass, fp_body + viewmodel (first-person projection), fur, ui_blur
assets/            imported game assets (models, textures, sky, icons, fonts)
tools/             asset pipeline: Blender scripts (character, trees, foliage cards, items + icons),
                   Poly Haven downloader, import patcher
source_assets/     raw downloads (ignored by Godot)
screenshots/       output of the automated playtest
```

## Automated playtest

```
godot --path . -- --autotest          # full: 76 checks + screenshots -> screenshots/results.txt
godot --path . -- --autotest=intro    # wake-up sequence only
godot --path . -- --autotest=gather --skip-intro   # chop, mine, collect, loot, clothing, full inventory
godot --path . -- --autotest=shots    # visual pass only
godot --path . -- --autotest=perf     # per-feature FPS / GPU cost table
godot --path . -- --autotest=combat --skip-intro    # weapons, wildlife AI, harvesting, reload, death / respawn
godot --path . -- --autotest=vm --skip-intro        # first-person screenshots of every held item -> screenshots/vm/
godot --path . -- --autotest=inventory --skip-intro # crafting queue, 6 equipment slots, armour, drag / split / drop
godot --path . -- --autotest=wildlife --skip-intro  # animal animation showcase -> screenshots/wildlife/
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
blender -b -P tools/blender/make_character.py -- assets/models/character/survivor.glb source_assets   # needs MPFB
blender -b -P tools/blender/make_survival_assets.py -- . assets/models/character/survivor.glb   # crate, log/stone pickups, pebbles, icons
blender -b -P tools/blender/make_weapons.py -- .     # Bow, arrow, spear, ammo, meat, hide and icons
blender -b -P tools/blender/make_animals.py -- .     # wolf and bear (sculpted, rigged)
python3 tools/make_sounds.py assets/audio                                 # synthesized sound effects
python3 tools/make_sounds_wildlife.py assets/audio                        # weapon, animal and combat sounds
godot --headless --path . --import && python3 tools/patch_imports.py . && godot --headless --path . --import
```

`patch_imports.py` matters: textures loaded from code must be imported with VRAM compression and mipmaps.
Without it the game runs about 4x slower.

## Performance

Measured on an Apple M1 at 1600x900: about 48-50 FPS at spawn (vsync 60), world generation about 4.5 s.

## World streaming

`scripts/world/world_streamer.gd` streams the island in 8 x 8 chunks of 64 m around every player (on a server, all
players; the local camera too; plus each player's position 1.5 s ahead, so chunks in the direction of travel come first).
- Terrain: three LOD meshes per chunk (1 / 2 / 4 m grid, switched at 128 / 256 m from the chunk centre) with hidden
  skirts, so chunks at different LODs never show a gap. Collision always uses the full heightmap.
- Colliders: a chunk's static bodies (props, tree trunks, medium rocks, stone deposits) are in the physics space only
  within 160 m of somebody (out beyond 200 m), switched through a time-budgeted queue, nearest first.
- Wildlife: animals beyond 150 m of everybody are suspended (resumed within 128 m, or at once if hurt).
- Military monument: crates, soldiers and FarProxy (one merged low-detail mesh) are always resident; the detail layer
  (models, textures, colliders) loads on a worker thread within 280 m, is built a few pieces per frame, drawn within
  230 m of the camera and freed beyond 320 m. Soldiers wake at 170 m, so it is always there before they do.
Gameplay state is never streamed out, so loot, dead soldiers, felled trees and mined deposits stay as they are.
`-- --no-streaming` turns it off (old terrain, no switching) for A/B comparisons.

```
godot --path . -- --skip-intro --seed=11 --autotest=stream-bench [--no-streaming] [--texdump]  # FPS / memory / chunks
godot --path . -- --skip-intro --seed=11 --autotest=stream-persist  # unload / reload keeps state, 2nd player, no dupes
godot --path . -- --skip-intro --seed=11 --autotest=stream-shots    # detail vs FarProxy, terrain LOD seams
```

## Credits and licences

- Textures, HDRI and scanned models: **Poly Haven** (CC0), https://polyhaven.com:
  leafy_grass, sparse_grass, forrest_ground_01, forest_ground_04, lichen_rock, coast_sand_01, knotted_pine_bark,
  bark_brown_02, hessian_230, rough_linen, rusty_metal, kloofendal_48d_partly_cloudy_puresky,
  rock_moss_set_01/02, boulder_01, namaqualand_boulder_02/05, mountainside, fern_02, tree_stump_01/02,
  dead_tree_trunk, dry_branches_medium_01, stone_fire_pit, fir_sapling, pine_sapling_small, grass_medium_01, stone_01,
  weathered_planks, green_rough_planks, rusty_metal_02.
- Clothing: MakeHuman system assets (CC0): male_casualsuit05/06, shoes03.
- Sounds: synthesized for this project by tools/make_sounds.py and tools/make_sounds_wildlife.py (no recordings used).
- Survival weapons, ammo, meat, hide, wolf and bear models were generated using the Blender scripts in `tools/blender`.
- The AK-47 uses “Ak47 Rust” by Kuba.Bajster. It was rescaled and fitted with separate magazine and charging-handle meshes and game sockets in `tools/blender/fit_legacy_ak.py`. [Original model](https://sketchfab.com/3d-models/ak47-rust-e62f7e5b297046a9872ed362b9706654) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- The double-barrel shotgun uses “Rust Double Barrel Shotgun” by jeod007. The game model and icon were adapted with a silver and rust finish, revised scale, a separate barrel assembly, and game sockets. The adapted model and icon are under CC BY-NC-SA 4.0. [Original model](https://sketchfab.com/3d-models/rust-double-barrel-shotgun-d97444ed26ca489ca1b7a82fcf8d79dd) · [License](https://creativecommons.org/licenses/by-nc-sa/4.0/)
- Human character: **MakeHuman** system assets (CC0) via **MPFB 2** for Blender.
- Fonts: **Oswald** and **Roboto Condensed** (SIL Open Font License, see assets/fonts/).
- Engine: Godot 4.7 (MIT). Trees, items, icons, shaders and code were made for this project.

## Not in this MVP (by design)

Multiplayer (the project is single-player; nothing to synchronise), building, day/night, saving, clothing warmth
effects, cooking, item loss on death.

## Graphics: look and quality presets

`scripts/core/graphics_settings.gd` (autoload `Graphics`) layers a **look** and a **quality** preset over the original
environment in `scripts/environment/sky_environment.gd`. No material or texture is changed.

- **F7** toggles the look: *Rust Legacy* (warm, dusty, faded; default) ↔ *Original*.
- **F8** cycles quality: *Legacy Low* → *Legacy Balanced* (default, MacBook Air M1) → *Legacy High*.
- The choice is saved in `user://graphics.cfg`. Command-line overrides (not saved): `-- --look=legacy|original --quality=low|balanced|high|original`.
  `--look=original --quality=original` is exactly the pre-preset game.
- Benchmark + same-camera screenshots (quiet, forest, monument, monument combat):
  `godot --path . -- --skip-intro --seed=11 --autotest=look-bench --look=legacy --quality=balanced [--breakdown]`
