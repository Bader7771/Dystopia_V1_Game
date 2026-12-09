class_name BuildingBreakFX
extends RefCounted

const TIMBER := preload("res://assets/models/building/weathered_timber.tres")
const DEBRIS_GROUP := &"raid_debris"
const MAX_DEBRIS := 32
const BREAK_TIME := 0.14
const LIFETIME := 2.2


static func break_piece(parent: Node3D, piece: BuildingPiece, blast: Transform3D) -> void:
	var available := MAX_DEBRIS - parent.get_tree().get_node_count_in_group(DEBRIS_GROUP)
	if available <= 0:
		return
	var leaf := piece.kind == BuildingData.DOOR
	var frame := piece.kind == BuildingData.FRAME
	var source := piece._model.global_transform
	var wood_box := piece.kind in [BuildingData.WALL, BuildingData.FRAME, BuildingData.DOOR]
	if wood_box:
		var locked := leaf and piece.record.has("lock_owner")
		if locked:
			var plate := BuildingData.model(BuildingData.LOCK).instantiate() as Node3D
			var mount := source.translated_local(BuildingData.LOCK_MOUNT)
			_tumble(parent, plate, mount, Vector3(0.11, 0.16, 0.05), blast)
			available -= 1
		var columns := 4 if leaf or frame else 5
		var width := 1.05 if leaf else 2.39
		var height := 2.0 if leaf else BuildingData.WALL_TOP
		var base := 0.055 if leaf else (-0.24 if not piece.record.has("supports") else 0.0)
		var start := 0.0 if leaf else -width * 0.5
		for i in columns:
			if frame and i in [1, 2]:
				continue
			var split := randf_range(0.35, 0.66)
			var gap := Vector2(width / columns - 0.012, 0.1)
			for row in 2:
				if available <= 0:
					return
				var length := height * (split if row == 0 else 1.0 - split)
				var center := Vector3(start + width / columns * (i + 0.5),
					base + (length * 0.5 if row == 0 else height - length * 0.5), 0)
				var size := Vector3(gap.x, length, gap.y)
				_tumble(parent, _splinter(size, row == 0), source.translated_local(center), size, blast)
				available -= 1
		if frame and available > 0:
			var size := Vector3(1.12, 0.22, 0.21)
			_tumble(parent, _splinter(size, true), source.translated_local(Vector3.UP * 2.17), size, blast)
	else:
		for i in mini(5, available):
			var size := Vector3(0.22, randf_range(0.55, 1.25), 0.085)
			var xf := source.translated_local(Vector3((i - 2) * 0.35, 0.09, randf_range(-0.5, 0.5)))
			xf.basis *= Basis(Vector3.RIGHT, PI * 0.5)
			_tumble(parent, _splinter(size, true), xf, size, blast)


static func _splinter(size: Vector3, upper_edge: bool) -> MeshInstance3D:
	var x := size.x * 0.5
	var y := size.y * 0.5
	var z := size.z * 0.5
	var outline := PackedVector2Array([Vector2(-x, -y), Vector2(x, -y), Vector2(x, y - 0.09),
		Vector2(x * 0.5, y), Vector2(x * 0.05, y - 0.12), Vector2(-x * 0.42, y - 0.035), Vector2(-x, y - 0.065)])
	if not upper_edge:
		for i in outline.size():
			outline[i] = -outline[i]
	var tris := Geometry2D.triangulate_polygon(outline)
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	mesh.set_material(TIMBER)
	var uv_offset := Vector2(randf(), randf())
	for face in [-z, z]:
		for index in tris.size():
			var i := index if face < 0.0 else tris.size() - 1 - index
			var point := outline[tris[i]]
			_vertex(mesh, Vector3(point.x, point.y, face), Vector2(point.x * 1.45, point.y * 0.52) + uv_offset)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		for point in [Vector3(a.x, a.y, -z), Vector3(a.x, a.y, z), Vector3(b.x, b.y, z),
				Vector3(a.x, a.y, -z), Vector3(b.x, b.y, z), Vector3(b.x, b.y, -z)]:
			var p: Vector3 = point
			_vertex(mesh, p, Vector2(p.z * 1.45, (p.y + p.x) * 0.52) + uv_offset)
	mesh.generate_normals()
	mesh.generate_tangents()
	var instance := MeshInstance3D.new()
	instance.mesh = mesh.commit()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


static func _vertex(mesh: SurfaceTool, point: Vector3, uv: Vector2) -> void:
	mesh.set_smooth_group(-1)
	mesh.set_uv(uv)
	mesh.add_vertex(point)


static func _tumble(parent: Node3D, visual: Node3D, xf: Transform3D, size: Vector3, blast: Transform3D) -> void:
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	body.angular_damp = 1.35
	body.linear_damp = 0.6
	var hitbox := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size * 0.8
	hitbox.shape = box
	body.add_child(hitbox)
	body.add_child(visual)
	body.add_to_group(DEBRIS_GROUP)
	parent.add_child(body)
	body.global_transform = xf
	var scatter := (xf.origin - blast.origin).limit_length(1.4) * 1.6
	body.linear_velocity = scatter - blast.basis.z * randf_range(1.65, 3.2) + Vector3.UP * randf_range(0.9, 2.9)
	body.angular_velocity = Vector3(randf_range(-7, 7), randf_range(-4, 4), randf_range(-6, 6))
	var life := body.create_tween()
	life.tween_interval(LIFETIME - 0.32)
	life.tween_property(visual, "scale", Vector3.ONE * 0.05, 0.32)
	life.tween_callback(body.queue_free)
