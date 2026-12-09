"""Fit item-specific wrist and finger offsets to the imported, skinned geometry.

Run through review_item_grips.py with GRIP_FIT_OUTPUT set to the output .gd path.
Start from an uncalibrated Godot --grip-render-data capture.
"""
import math

from mathutils import Matrix, Quaternion, Vector


def fit_hand(side, frame, arm, body, item_matrix, surface, transform, to_godot, digits):
    hand = f"hand_{side}"
    chains = [[f"{digit}_{joint:02}_{side}" for joint in range(1, 4)] for digit in digits]
    names = {name for chain in chains for name in chain} | {hand}
    bones = arm.pose.bones
    info = frame["hands"][side]
    actual_palm = arm.matrix_world @ transform(info["palm"])
    intended_palm = item_matrix @ transform(frame["sockets"][side])
    to_item = item_matrix.inverted()
    correction = to_item @ intended_palm @ actual_palm.inverted() @ arm.matrix_world
    wrist = correction @ bones[hand].matrix
    baseline = {name: bones[bones[name].parent.name].matrix.inverted() @ bones[name].matrix
                for chain in chains for name in chain}
    inv_bind = {name: bones[name].bone.matrix_local.inverted() for name in names}
    def in_blender_axis(name, axis):
        godot_rest = Matrix(frame["bones"][name][0][:3]).transposed()
        world_axis = to_godot.inverted().to_3x3() @ godot_rest @ Vector(axis)
        return (inv_bind[name].to_3x3() @ world_axis).normalized()

    axes = []
    limits = []
    thumb = chains[0][0]
    thumb_rest = inv_bind[hand] @ bones[thumb].bone.matrix_local
    thumb_spread = (baseline[thumb].to_quaternion().inverted() @ thumb_rest.to_quaternion()
                    @ in_blender_axis(thumb, info["thumb_spread"]))
    thumb_roll = in_blender_axis(thumb, info["thumb_roll"])
    for digit, chain in zip(digits, chains):
        for joint, name in enumerate(chain):
            axis, bend = info["axes"][digit][joint]
            axes.append(in_blender_axis(name, axis))
            limits.append((max(-45.0, -5.0 - bend), min(44.0, 100.0 - bend)))
    mesh_to_bind = arm.matrix_world.inverted() @ body.matrix_world
    group_names = {group.index: group.name for group in body.vertex_groups}
    samples = {name: [] for name in names}
    for vertex in body.data.vertices:
        weights = [(group_names[g.group], g.weight) for g in vertex.groups if g.weight > .002]
        if not weights or any(name not in names for name, _ in weights):
            continue
        dominant = max(weights, key=lambda pair: pair[1])[0]
        local = mesh_to_bind @ vertex.co
        samples[dominant].append((local, [(name, inv_bind[name] @ local, weight) for name, weight in weights]))
    # Keep enough samples to cover all sides of each phalanx throughout the fit.
    dense = frame["id"] in {"m4", "satchel_charge", "rock"}
    for name, group in samples.items():
        count = (72 if name == hand else 90) if dense else (45 if name == hand else 26)
        if not group:
            continue
        selected = [0]
        distances = [math.inf] * len(group)
        for _ in range(min(count, len(group)) - 1):
            last = group[selected[-1]][0]
            distances = [min(distance, (point - last).length_squared)
                         for distance, (point, _) in zip(distances, group)]
            selected.append(max(range(len(group)), key=distances.__getitem__))
        samples[name] = [group[index][1] for index in selected]

    def score(values):
        posed = {hand: Matrix.Translation(Vector(values[:3])) @ wrist}
        distances = {}
        for digit, chain in enumerate(chains):
            parent = hand
            for joint, name in enumerate(chain):
                i = digit * 3 + joint
                rotation = Quaternion(axes[i], math.radians(values[3 + i])).to_matrix().to_4x4()
                if i == 0:
                    spread = Quaternion(thumb_spread, math.radians(values[18]))
                    roll = Quaternion(thumb_roll, math.radians(values[19]))
                    rotation = (spread @ roll @ rotation.to_quaternion()).to_matrix().to_4x4()
                posed[name] = posed[parent] @ baseline[name] @ rotation
                parent = name
        penalty = 0.0
        for name, group in samples.items():
            signed = []
            for weights in group:
                point = sum((posed[bone] @ position * weight for bone, position, weight in weights), Vector())
                location, normal, _, length = surface.find_nearest(point)
                if location is not None:
                    signed.append(1000 * length * (1 if (point - location).dot(normal) >= 0 else -1))
            if not signed:
                continue
            distances[name] = min(signed)
            # Protect the whole pad and phalanx, including the palm and proximal joint.
            # Bone-head distance alone cannot detect any of these intersections.
            penalty += 9.0 * max(0.0, -min(signed) - 1.0) ** 2
            penalty += sum(max(0.0, -d - 0.6) ** 2 for d in signed) / len(signed)
        for digit, chain in enumerate(chains):
            nearest = min(distances.get(name, 50.0) for name in chain[1:])
            clearance = 3.0 if digit == 0 else 2.0
            if digit == 0:
                penalty += .38 * max(0.0, distances.get(chain[-1], 50.0) - 5.0) ** 2
            # The index can rest outside the trigger guard. Other digits and thumb close on the handle.
            if digit == 1 and frame["id"] in ("ak47", "m4", "shotgun", "revolver") and side == "r":
                clearance = 8.0
            penalty += .75 * max(0.0, nearest - clearance) ** 2
        penalty += 1.8 * max(0.0, distances.get(hand, 20.0) - 5.0) ** 2
        penalty += sum((1000 * v) ** 2 for v in values[:3]) * .055
        penalty += sum(v * v for v in values[3:]) * .022
        return penalty

    maximum_shift = .055 if frame["id"] == "satchel_charge" else (.043 if frame["id"] in ("rock", "door_lock") else .028)
    bounds = [(-maximum_shift, maximum_shift)] * 3 + limits + [(-24, 24), (-28, 28)]
    values = [0.0] * len(bounds)
    initial = best = score(values)
    for linear, angular in ((.009, 12), (.006, 8), (.004, 6), (.002, 4), (.001, 2)):
        for _ in range(3):
            changed = False
            for i, (low, high) in enumerate(bounds):
                delta = linear if i < 3 else angular
                new = values[i]
                for candidate in (max(low, values[i] - delta), min(high, values[i] + delta)):
                    trial = values.copy()
                    trial[i] = candidate
                    cost = score(trial)
                    if cost + .00001 < best:
                        best, new, changed = cost, candidate, True
                values[i] = new
            if not changed:
                break
    print(f"FIT {frame['id']} {side}: {initial:.1f} -> {best:.1f}")
    offset = to_godot.to_3x3() @ Vector(values[:3])
    return {
        "position": tuple(round(v, 4) for v in offset),
        "joints": [values[3 + digit * 3:6 + digit * 3] for digit in range(5)],
        "thumb_spread": values[18], "thumb_roll": values[19],
    }


def write_fits(path, poses):
    lines = ["extends RefCounted", "", "## Fitted against the posed survivor and item meshes in Blender.",
             "## Position is in metres in item space. Joint flex offsets are in degrees.", "const ITEMS := {"]
    for name, hands in sorted(poses.items()):
        lines.append(f'\t&"{name}": {{')
        for side, entry in sorted(hands.items()):
            offset = ", ".join(f"{0.0 if abs(v) < .00005 else v:.4f}" for v in entry["position"])
            joint_angles = str([[round(angle, 2) for angle in digit] for digit in entry["joints"]])
            lines.append(f'\t\t"{side}": {{"position": Vector3({offset}), "joints": {joint_angles}, '
                         f'"thumb_spread": {entry["thumb_spread"]}, "thumb_roll": {entry["thumb_roll"]}}},')
        lines.append("\t},")
    lines += ["}", ""]
    path.write_text("\n".join(lines))
