class_name FallingTree
extends Node3D
## Visual of a felled tree: creaks and leans, falls with accelerating rotation about its base, thumps into the
## ground with a small rebound, rests, then sinks away (its wood was already gathered hit by hit; nothing is left).

signal landed(base: Vector3, dir: Vector3, length: float)

var _mi: MeshInstance3D
var _xf: Transform3D
var _base: Vector3
var _axis: Vector3
var _dir: Vector3
var _length := 10.0
var _max_angle := 1.5


func setup(mesh: Mesh, xf: Transform3D, base: Vector3, dir: Vector3, scale_f: float, map: IslandMap) -> void:
	_mi = MeshInstance3D.new()
	_mi.mesh = mesh
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_mi)
	_xf = xf
	_base = base
	_dir = dir
	_axis = Vector3.UP.cross(dir).normalized()
	_length = mesh.get_aabb().size.y * scale_f * 0.95
	# rest angle: lie along the ground ahead (uphill ground stops it earlier)
	var probe := _length * 0.55
	var gh := map.height_at(base.x + dir.x * probe, base.z + dir.z * probe)
	_max_angle = clampf(PI * 0.5 - atan2(gh - base.y - 0.6, probe), 1.05, 1.72)
	_set_angle(0.0)


func _set_angle(a: float) -> void:
	var r := Transform3D(Basis(_axis, a), Vector3.ZERO)
	_mi.transform = Transform3D(Basis(), _base) * r * Transform3D(Basis(), -_base) * _xf


func play() -> void:
	Sfx.play_at("tree_crack", _base + Vector3(0, 2, 0), 2.0, 0.03)
	var tw := create_tween()
	tw.tween_method(_set_angle, 0.0, 0.06, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func(): Sfx.play_at("tree_fall", _base + _dir * _length * 0.4, 5.0, 0.03))
	tw.tween_method(_set_angle, 0.06, _max_angle, 1.75).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func(): landed.emit(_base, _dir, _length))
	tw.tween_method(_set_angle, _max_angle, _max_angle - 0.07, 0.16).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_angle, _max_angle - 0.07, _max_angle, 0.22).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.4)
	# sink away
	tw.tween_property(_mi, "position:y", _mi.position.y - 3.2, 2.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)
