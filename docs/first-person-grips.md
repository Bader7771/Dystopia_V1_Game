# First-person grip diagnosis

The starting point was a 1600 × 900 run of Godot's `grips` playtest
and a Blender 5.2 reimport of the shipped survivor GLB. The plan, packet,
cigarette, revolver, rock, hatchet, pickaxe, torch, AK, M4, shotgun, spear,
bow, satchel and lock all have a first-person model.

- The survivor binds both forearms to a wrist and each of the five fingers
  to a three-joint chain. Blender shows mirrored joint positions, and the
  hand and glove vertex weight sums are within floating-point tolerance of
  one. Isolated flexion renders retain the original wrist, palm and finger
  surfaces. Keep the shared bind pose and named deform bones for the
  existing clothing and locomotion retarget.
- The survivor GLB has no animation actions. The first-person skeleton is
  a separate instance under the player camera, rotated 180 degrees to
  align its +Z forward axis with camera -Z. The Universal Animation Library
  drives the world skeleton. World held-item IK runs after the library.
- The old grip test proved attachment only for the main palm. The item was
  reconstructed from that palm after wrist limiting. The second arm was
  then independently limited, so its palm could separate from the socket
  by rotation or reach even when all attachment assertions passed.
- Most digits only have a preset multiplied by a single curl weight. That
  cannot independently fit proximal, middle and distal joints against the
  item's surface. The Blender reviewer displayed bare hands without the
  item and did not inspect Godot's actual runtime transform.
- The smoking extraction visual used an independent cigarette socket from
  the active calibrated profile. Motion and the extracted prop could follow
  different contacts before the item handoff.

## Grip data and playback

`HoldProfiles` defines item-to-camera poses and item-to-palm sockets.
`HandPoses` defines the underlying digit shapes. `authored_grips.gd`
contains Blender-fitted contact offsets, three flex angles per digit, and
thumb spread and opposition adjustments. Movement shares the same contact
pose while bob, crouch, jump, and sprint move the item and both hands together.
The existing action clips drive offsets for gathering, reloads, and bow draw.
Smoking uses a different socket while extracting the cigarette and blends
that contact into the held pose before the inventory handoff.

The first-person solver fits a single rigid item frame for a two-handed hold.
It selects an elbow on the reachable circle before clamping the wrist and uses
the same resulting item frame for both hand sockets. The world skeleton reads
the completed first-person pose and applies its own arm solve after retargeted
locomotion. Both use the original survivor glTF skin and bone names.

## Editing and reviewing

Launch with `-- --grip-debug` and press **F7** in gameplay. Select an item, then
the item frame or a hand. The editor previews the original first-person rig
with the item in front, left, right, or gameplay view. Use **Reset preview**
to compare with the authored fit and **Reload saved** to read the saved
overrides from disk. It saves to `user://grip_profiles.cfg` unless passed
`--grip-profile-save=PATH`. Item scale is uniform and the skeletal targets
stay in metre units. The joint controls add degrees to the Blender-fitted pose.

Run the real game at the project resolution and capture each held item.

```sh
godot --path . --resolution 1600x900 -- --seed=1337 --skip-intro \
  --autotest=grips --grip-render-data --grip-debug \
  --building-save=/tmp/husk-base-test-grips.json \
  --save=/tmp/husk-grip-review-bags.json \
  --grip-profile-save=/tmp/husk-grip-review.cfg \
  --capture-dir=/tmp/husk-grip-review
```

Use a fresh calibration path for a default-pose review.
`--only=ITEM_ID` runs a single item. The cigarette test starts with the packet
so the extraction, handoff, lighting, and puff use the production interaction.

The Blender reviewer replays the saved skin transforms on the original armature
and the actual item meshes.

```sh
GRIP_SAVE_BLEND=1 blender -b -P tools/blender/review_item_grips.py -- \
  . /tmp/husk-grip-review/blender-poses.json /tmp/husk-grip-blender
```

Blender reports signed nearest-surface samples on the deformed distal skin
and renders the front, side, top and perspective. Negative measurements can
indicate penetration or inconsistent normals on open model surfaces. They
need visual confirmation. The cigarette contact is between the proximal
index and middle phalanges, so the distal report is not its contact metric.

To regenerate the checked-in fits from the same Blender fitting workflow,
capture the defaults with `--grip-unfitted` and a fresh calibration path. Set
`GRIP_FIT_OUTPUT=/tmp/authored_grips.gd` for the Blender command in place of
`GRIP_SAVE_BLEND`. Regenerate against the exact base pose after changing
the item mesh, base socket or hand rest pose.

## Verification

The Godot 4.7.2 Forward+ run captured 1600 × 900 first-person, front, and
side views for all 15 equipped models. The grip sweep passed 53 checks,
including two-hand tracking through movement, gather-impact contact, smoking,
firearm reloads, and saving individual joints through F7. The dedicated
shotgun regression passed 17 checks including sight projection, both shots,
the hinge, and full and partial reloads. The construction regression placed
foundations, perimeter pieces, and roof pieces with the held plan and
installed the door lock. Focused gameplay runs covered the final smoking,
rock, M4 and satchel adjustments.

Close Blender inspection still finds small fingertip overlaps on some
surfaces, including the satchel's little fingers. The gameplay tests sample
attachment through real movement and action frames. Triangle intersection
checks cover the sampled Blender poses.
