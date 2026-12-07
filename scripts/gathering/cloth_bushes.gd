class_name ClothBushes
extends Node3D
## Scatters the wild cotton shrubs (ClothBush) over the island: grassland and forest edges, dry and not too steep,
## clear of rocks, crates, trees and the military yard, at least MIN_GAP apart; a few within a short walk of the
## wake-up beach so a fresh castaway finds cloth early. Placed after every other scatter with its own seed, so
## nothing that existed before moves.

const COUNT := 60
const NEAR_WAKE := 3
const MIN_GAP := 14.0

var bushes: Array[ClothBush] = []


func build(map: IslandMap, grid: SpatialGrid, tree_grid: SpatialGrid, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var tries := 0
	while bushes.size() < NEAR_WAKE and tries < 3000:
		tries += 1
		var a := rng.randf() * TAU
		var r := rng.randf_range(16.0, 45.0)
		_try(map, grid, tree_grid, rng, map.wake_spot.x + cos(a) * r, map.wake_spot.y + sin(a) * r)
	tries = 0
	while bushes.size() < COUNT and tries < 40000:
		tries += 1
		var x := rng.randf_range(-IslandMap.HALF + 20, IslandMap.HALF - 20)
		var z := rng.randf_range(-IslandMap.HALF + 20, IslandMap.HALF - 20)
		# mostly open grass and forest edges, rarer in deep forest
		if rng.randf() > 1.0 - map.forest_at(x, z) * 0.6:
			continue
		_try(map, grid, tree_grid, rng, x, z)
	print("[ClothBushes] %d bushes" % bushes.size())


func _try(map: IslandMap, grid: SpatialGrid, tree_grid: SpatialGrid, rng: RandomNumberGenerator, x: float, z: float) -> bool:
	if not map.is_inside(x, z, 20.0):
		return false
	var h := map.height_at(x, z)
	if h < 2.8 or h > 45.0 or map.normal_at(x, z).y < 0.86:
		return false
	if map.near_monument(x, z, 12.0) or map.keep_clear(x, z, 3.0) or map.road_at(x, z) > 0.1 or map.wake_dist(x, z) < 6.0:
		return false
	var p := Vector3(x, h, z)
	if not grid.is_free(p, 0.9, 0.5) or not tree_grid.is_free(p, 1.4):
		return false
	for b in bushes:
		if Vector2(b.position.x - x, b.position.z - z).length() < MIN_GAP:
			return false
	var bush := ClothBush.new()
	bush.name = "ClothBush_%d" % bushes.size()
	var s := rng.randf_range(1.0, 1.3)
	bush.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, h - 0.04, z))
	add_child(bush)
	grid.add(p, 0.6)
	bushes.append(bush)
	return true
