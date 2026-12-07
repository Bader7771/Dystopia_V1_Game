class_name TreeResourceNode
extends ResourceNode
## One conifer of the island forest. The tree itself is an instance in a chunked MultiMesh (see Vegetation);
## hits make that instance shake, and felling it hides the instance and hands the mesh to a FallingTree.

## Wood per tree by tool: the starter rock gets 50-60, a hatchet 70-80. A new axe goes here with its range.
const TREE_YIELDS := {&"stone_hatchet": Vector2i(70, 80), &"rock": Vector2i(50, 60)}

var rec: Dictionary   ## Vegetation tree record: pos, xf, mesh, is_pine, scale, mmi, index, shape
var _shake_tw: Tween


func _init(record: Dictionary, mgr: ResourceManager, rng: RandomNumberGenerator) -> void:
	rec = record
	manager = mgr
	var s: float = rec.scale
	display_name = "Pine Tree" if rec.is_pine else "Fir Tree"
	max_health = roundf(lerpf(90.0, 135.0, clampf((s - 0.8) / 0.45, 0.0, 1.0)))
	health = max_health
	tool = &"stone_hatchet"
	yields = TREE_YIELDS
	yield_item = &"wood"
	roll_seed = rng.randi()
	yield_amount = total_for(tool)
	(rec.shape as CollisionShape3D).set_meta("resource", self)


func world_position() -> Vector3:
	return rec.pos


func _set_instance(xf: Transform3D) -> void:
	(rec.mmi as MultiMeshInstance3D).multimesh.set_instance_transform(rec.index, xf)
	if rec.has("lod"):
		(rec.lod as MultiMeshInstance3D).multimesh.set_instance_transform(rec.index, xf.scaled_local(rec.lod_scale))


## Lean the tree a few degrees away from `dir` around its base and spring back.
func _wobble(amount: float, dir: Vector3) -> void:
	var axis := Vector3.UP.cross(dir).normalized()
	if axis.length() < 0.1:
		return
	var base: Transform3D = rec.xf
	var pivot: Vector3 = rec.pos
	var apply := func(a: float) -> void:
		if not alive:
			return
		var r := Transform3D(Basis(axis, a), Vector3.ZERO)
		var t := Transform3D(Basis(), pivot) * r * Transform3D(Basis(), -pivot)
		_set_instance(t * base)
	if _shake_tw and _shake_tw.is_valid():
		_shake_tw.kill()
	_shake_tw = manager.create_tween()
	_shake_tw.tween_method(apply, 0.0, amount, 0.06).set_ease(Tween.EASE_OUT)
	_shake_tw.tween_method(apply, amount, -amount * 0.45, 0.16).set_trans(Tween.TRANS_SINE)
	_shake_tw.tween_method(apply, -amount * 0.45, 0.0, 0.22).set_trans(Tween.TRANS_SINE)


func _on_hit(point: Vector3, normal: Vector3, from: Vector3) -> void:
	var away := Vector3(point.x - from.x, 0, point.z - from.z).normalized()
	_wobble(0.022 + 0.01 * (1.0 - health_frac()), away)
	Sfx.play_at("axe_hit", point, 0.0)
	ImpactFX.wood_chips(manager, point, normal)
	ImpactFX.needles(manager, (rec.pos as Vector3) + Vector3(0, 5.0 * rec.scale, 0), 6.0 * rec.scale)


func _on_destroyed(from: Vector3) -> void:
	if _shake_tw and _shake_tw.is_valid():
		_shake_tw.kill()
	# hide the instance and its trunk collider; a FallingTree takes over the visuals
	var gone: Transform3D = rec.xf
	gone.basis = Basis().scaled(Vector3.ONE * 0.0001)
	_set_instance(gone)
	(rec.shape as CollisionShape3D).set_deferred("disabled", true)
	var away := Vector3(rec.pos.x - from.x, 0, rec.pos.z - from.z)
	if away.length() < 0.01:
		away = Vector3.FORWARD
	manager.fell_tree(self, away.normalized())
