class_name World
extends Node3D
## Builds the island: terrain, sea, vegetation and props.

signal built

var map: IslandMap
var terrain: Terrain
var vegetation: Vegetation
var props: Props


func build() -> void:
	var t0 := Time.get_ticks_msec()
	map = IslandMap.new(1337)
	map.generate()
	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	var tt := Time.get_ticks_msec()
	terrain.build(map)
	print("[Terrain] built in %d ms" % (Time.get_ticks_msec() - tt))
	var water := Water.new()
	water.name = "Sea"
	add_child(water)
	vegetation = Vegetation.new()
	vegetation.name = "Vegetation"
	add_child(vegetation)
	vegetation.build(map)
	props = Props.new()
	props.name = "Props"
	add_child(props)
	props.build(map, vegetation.tree_positions)
	print("[World] built in %d ms" % (Time.get_ticks_msec() - t0))
	built.emit()


func spawn_transform() -> Transform3D:
	var p := IslandMap.SPAWN + Vector2(-2.0, 3.0)
	var h := map.height_at(p.x, p.y)
	var look := Vector3(IslandMap.SPAWN.x + 4.0, h, IslandMap.SPAWN.y - 3.0)
	var pos := Vector3(p.x, h + 0.3, p.y)
	var yaw := atan2(-(look.x - pos.x), -(look.z - pos.z))
	return Transform3D(Basis(Vector3.UP, yaw), pos)
