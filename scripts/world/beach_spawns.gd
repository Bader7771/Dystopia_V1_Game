class_name BeachSpawns
extends RefCounted
## Fixed set of safe beach spawn points spread round the whole island, used when a player respawns without a
## sleeping bag. Built once from the IslandMap and the world's occupancy grids:
##   * one search ray per compass direction (every 4 degrees) walked in from the sea to the first dry sand;
##   * the spot must be sand (above the surf, below the grass), flat, inside the playable radius, with open sand
##     and then water toward the sea;
##   * clear of rocks, cliffs, crates and resources (world grid) and trees (tree grid), and far from the military
##     monument;
##   * points closer than MIN_SPACING to an accepted one are skipped, so the set is spread evenly.
## pick() chooses randomly among the points, never one of the last few used, and re-checks each candidate at
## that moment (hostile soldiers / animals nearby, anything placed or dropped there since).

const MIN_SPACING := 24.0          ## metres between two spawn points
const MONUMENT_CLEAR := 70.0       ## metres from the military monument's yard
const RECENT := 4                  ## the last N points used are not picked again
const HOSTILE_CLEAR := 30.0        ## no living soldier / wolf / bear this close at spawn time
const MAX_RADIUS := 222.0          ## inside PlayerController.world_radius

var points: Array[Transform3D] = []    ## standing spot on the sand, facing inland
var _recent: Array[int] = []


func build(map: IslandMap, grid: SpatialGrid, tree_grid: SpatialGrid) -> void:
	points.clear()
	var steps := 90
	for k in steps:
		var a := k * TAU / steps
		var d := Vector2(cos(a), sin(a))
		var r := 250.0
		# walk inland from the sea to the first sand clearly above the surf
		while r > 40.0 and map.height_at(d.x * r, d.y * r) < 0.9:
			r -= 0.5
		if r <= 40.0:
			continue
		# a couple of metres further up the beach, still on sand
		var best := Vector2.INF
		for extra in [2.0, 3.5, 5.0, 1.0]:
			var p: Vector2 = d * (r - extra)
			if _valid(map, grid, tree_grid, p, d):
				best = p
				break
		if best == Vector2.INF:
			continue
		var pos := Vector3(best.x, map.height_at(best.x, best.y) + 0.05, best.y)
		var far := true
		for q in points:
			if Vector2(q.origin.x, q.origin.z).distance_to(best) < MIN_SPACING:
				far = false
				break
		if not far:
			continue
		var inland := -d
		points.append(Transform3D(Basis(Vector3.UP, atan2(-inland.x, -inland.y)), pos))


func _valid(map: IslandMap, grid: SpatialGrid, tree_grid: SpatialGrid, p: Vector2, sea_dir: Vector2) -> bool:
	if p.length() > MAX_RADIUS or not map.is_inside(p.x, p.y, 8.0):
		return false
	var h := map.height_at(p.x, p.y)
	if h < 0.6 or h > 2.6:                       # sand band: above the waterline, below the grass
		return false
	for o in [Vector2.ZERO, Vector2(1.5, 0), Vector2(-1.5, 0), Vector2(0, 1.5), Vector2(0, -1.5)]:
		if map.normal_at(p.x + o.x, p.y + o.y).y < 0.94:
			return false
	if map.monument_dist(p.x, p.y) < MONUMENT_CLEAR:
		return false
	if map.road_at(p.x, p.y) > 0.1:
		return false
	var p3 := Vector3(p.x, 0.0, p.y)
	if grid and not grid.is_free(p3, 2.5):
		return false
	if tree_grid and not tree_grid.is_free(p3, 3.0):
		return false
	# open water toward the sea (not a cove behind a rock spit)
	return map.height_at(p.x + sea_dir.x * 30.0, p.y + sea_dir.y * 30.0) < -0.5


## A random beach spot: not one of the last RECENT used, and checked against what is there right now.
## `rng` comes from the server. Falls back to any point if every candidate is blocked.
func pick(rng: RandomNumberGenerator, tree: SceneTree, space: PhysicsDirectSpaceState3D = null) -> Transform3D:
	if points.is_empty():
		return Transform3D.IDENTITY
	var order: Array[int] = []
	for i in points.size():
		if not _recent.has(i):
			order.append(i)
	if order.is_empty():
		for i in points.size():
			order.append(i)
	# shuffle with the server rng (deterministic per seed)
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t := order[i]
		order[i] = order[j]
		order[j] = t
	var chosen := order[0]
	for i in order:
		if is_safe_now(points[i], tree, space):
			chosen = i
			break
	_recent.append(chosen)
	while _recent.size() > mini(RECENT, points.size() - 1):
		_recent.pop_front()
	return points[chosen]


## True if no hostile creature or soldier is near and nothing solid stands on the spot.
static func is_safe_now(xf: Transform3D, tree: SceneTree, space: PhysicsDirectSpaceState3D) -> bool:
	var p := xf.origin
	for group in ["soldiers", "animals"]:
		for n in tree.get_nodes_in_group(group):
			var n3 := n as Node3D
			if n3 == null or not n3.is_inside_tree():
				continue
			if n.has_method("is_dead") and n.is_dead():
				continue
			if group == "animals" and "species" in n and n.species and not (n.species.id in [&"wolf", &"bear"]):
				continue
			if n3.global_position.distance_to(p) < HOSTILE_CLEAR:
				return false
	if space:
		var q := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.45
		cap.height = 1.7
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 1.0)
		q.collision_mask = 1 | 16
		for hit in space.intersect_shape(q, 4):
			if hit.collider is Node and (hit.collider as Node).name != "TerrainCollider":
				return false
	return true
