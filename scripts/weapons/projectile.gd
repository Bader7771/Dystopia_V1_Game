class_name Projectile
extends Node3D
## Arrow or thrown spear in flight: ballistic motion with a swept ray every physics step (fast projectiles never
## tunnel through thin trees), nose follows the velocity. On impact:
##   animal - damage (+ blood); arrows sometimes stay in the body and are recovered when it is harvested,
##            a thrown spear drops next to it
##   world  - sticks into the tree / ground at the hit point and becomes a pickup (E to collect again);
##            arrows can break on rock
## The pickup is a regular ResourcePickup, so it uses the normal inventory path (give / stacking / full inventory).

const MASK := 1 | 16
const GRAVITY := 9.8

var item_id: StringName
var velocity := Vector3.ZERO
var damage := 0.0
var shooter: Node3D
var _life := 0.0
var _model: Node3D
var _exclude: Array[RID] = []


static func launch(parent: Node, id: StringName, from: Vector3, vel: Vector3, dmg: float, who: Node3D) -> Projectile:
	var p := Projectile.new()
	p.item_id = id
	p.velocity = vel
	p.damage = dmg
	p.shooter = who
	parent.add_child(p)
	p.global_position = from
	p._orient()
	return p


func _ready() -> void:
	var d: ItemData = Items.get_item(item_id)
	if d and d.held_model:
		_model = d.held_model.instantiate() as Node3D
		add_child(_model)
		if item_id == &"spear":
			_model.position.z = 0.55   # spear origin is at the rear grip; fly around its middle
	if shooter is CollisionObject3D:
		_exclude.append((shooter as CollisionObject3D).get_rid())
	add_to_group("projectiles")


func _orient() -> void:
	if velocity.length() > 0.01:
		var z := -velocity.normalized()
		var up := Vector3.UP if absf(z.y) < 0.98 else Vector3.RIGHT
		var x := up.cross(z).normalized()
		global_basis = Basis(x, z.cross(x), z)


func _physics_process(delta: float) -> void:
	if Game.state == Game.State.PAUSED:
		return
	_life += delta
	velocity.y -= GRAVITY * delta * (0.6 if item_id == &"arrow" else 0.9)
	var from := global_position
	var tip := 0.76 if item_id == &"arrow" else 0.7
	var dir := velocity.normalized()
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to + dir * tip, MASK, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		_impact(hit, dir)
		return
	global_position = to
	_orient()
	if _life > 12.0 or global_position.y < -12.0:
		queue_free()


func _impact(hit: Dictionary, dir: Vector3) -> void:
	var scene := get_tree().current_scene
	var col: Object = hit.collider
	if col.has_method("take_damage"):
		var killed: bool = col.take_damage(damage, shooter.global_position if shooter else hit.position, hit.position)
		ImpactFX.blood(scene, hit.position, -dir)
		Sfx.play_at("hit_flesh", hit.position, 0.0)
		var wc := shooter.get_node_or_null("Weapons") if shooter else null
		if wc:
			wc.hit_confirmed.emit(killed)
		if item_id == &"arrow":
			if randf() < 0.6 and col.has_method("keep_arrow"):
				col.keep_arrow()
		else:
			_drop_pickup(hit.position + Vector3.UP * 0.3, false, dir)
		queue_free()
		return
	var res := ResourceNode.from_hit(col, hit.shape)
	var is_wood := res is TreeResourceNode
	var is_rock := res is RockResourceNode or (col is Node and String((col as Node).name).to_lower().contains("rock"))
	if is_wood:
		Sfx.play_at("arrow_hit", hit.position, -2.0)
		ImpactFX.wood_chips(scene, hit.position, hit.normal)
	elif is_rock:
		Sfx.play_at("wrong_tool", hit.position, -6.0)
		ImpactFX.stone_chips(scene, hit.position, hit.normal)
	else:
		Sfx.play_at("hit_ground", hit.position, -2.0)
		ImpactFX.dust(scene, hit.position, hit.normal)
	if item_id == &"arrow" and is_rock and randf() < 0.5:
		queue_free()      # the stone head shattered
		return
	var embed := 0.12 if is_wood else (0.04 if is_rock else 0.2)
	if item_id == &"spear":
		embed = 0.25 if not is_rock else 0.05
	_drop_pickup(hit.position, true, dir, embed)
	queue_free()


## Leave the arrow / spear in the world as a collectible pickup.
func _drop_pickup(at: Vector3, stuck: bool, dir: Vector3, embed := 0.0) -> void:
	var pk := ResourcePickup.create(item_id, 1)
	if stuck:
		pk.freeze = true
	get_tree().current_scene.add_child(pk)
	var z := -dir
	var up := Vector3.UP if absf(z.y) < 0.98 else Vector3.RIGHT
	var x := up.cross(z).normalized()
	var b := Basis(x, z.cross(x), z)
	if stuck:
		# the tip (forward end) sits `embed` inside the surface
		var length := 0.76 if item_id == &"arrow" else 1.24
		var origin := at + dir * embed - dir * length
		pk.global_transform = Transform3D(b, origin)
		if pk.has_method("set_physics_process"):
			pk.set_physics_process(false)
	else:
		pk.global_transform = Transform3D(b, at)
		pk.linear_velocity = Vector3(randf_range(-0.5, 0.5), 1.0, randf_range(-0.5, 0.5))
