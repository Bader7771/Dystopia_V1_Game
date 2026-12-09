class_name World
extends Node3D
## Builds the island: terrain, sea, vegetation, props, gatherable resources, loot crates and stone scatter,
## then hands it to the WorldStreamer (chunked collider / wildlife / monument streaming; -- --no-streaming: off).
## The terrain, forest and big props are fixed; stone deposits, crates and small stones use the per-session
## seed (Game.session_seed) and stay where they are for the whole session.

signal built

var map: IslandMap
var terrain: Terrain
var vegetation: Vegetation
var props: Props
var resources: ResourceManager
var loot: LootManager
var stones: RockScatter
var wildlife: WildlifeManager
var cloth_bushes: ClothBushes
var monument: MilitaryMonument
var exclusion: ExclusionZone        ## the radioactive industrial site (west plateau)
var radiation: Radiation            ## server-side radiation exposure of every player
var streamer: WorldStreamer
var construction: BuildingWorld
var respawn: RespawnSystem        ## death backpacks, beach respawn points, sleeping bags (node "Respawn")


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
	monument = MilitaryMonument.new()
	monument.name = "MilitaryMonument"
	add_child(monument)
	monument.build(map)
	exclusion = ExclusionZone.new()
	exclusion.name = "ExclusionZone"
	add_child(exclusion)
	exclusion.build(map)
	radiation = Radiation.new()
	radiation.name = "Radiation"
	add_child(radiation)
	exclusion.register_radiation(radiation)

	# shared occupancy so nothing spawns inside anything else
	var tree_grid := SpatialGrid.new(6.0)
	for p in vegetation.tree_positions:
		tree_grid.add(p, 0.4)
	var grid := SpatialGrid.new(6.0)
	var anchors: Array = []   # big rocks and cliffs: rubble and hill crates gather around them
	for e in props.placed:
		grid.add(e[0], e[1])
		if e[1] > 1.2:
			anchors.append(e)
	grid.add(Vector3(map.wake_spot.x, 0, map.wake_spot.y), 2.5)

	var s := Game.session_seed
	resources = ResourceManager.new()
	resources.name = "Resources"
	add_child(resources)
	resources.build(map, vegetation, props, grid, s)
	loot = LootManager.new()
	loot.name = "Loot"
	add_child(loot)
	loot.build(map, grid, tree_grid, anchors, s + 1)
	stones = RockScatter.new()
	stones.name = "Stones"
	add_child(stones)
	stones.build(map, grid, tree_grid, anchors, s + 2)
	wildlife = WildlifeManager.new()
	wildlife.name = "Wildlife"
	add_child(wildlife)
	wildlife.build(map, s + 3)
	cloth_bushes = ClothBushes.new()
	cloth_bushes.name = "ClothBushes"
	add_child(cloth_bushes)
	cloth_bushes.build(map, grid, tree_grid, s + 4)
	respawn = RespawnSystem.new()
	respawn.setup(self, grid, tree_grid)
	add_child(respawn)
	streamer = WorldStreamer.new()
	add_child(streamer)
	streamer.setup(self)
	construction = BuildingWorld.new()
	add_child(construction)
	construction.setup(self)
	print("[World] built in %d ms" % (Time.get_ticks_msec() - t0))
	built.emit()


## Standing spot after waking up: on the grass above the beach, facing the sea.
func spawn_transform() -> Transform3D:
	var p := map.wake_spot
	var h := map.height_at(p.x, p.y)
	var pos := Vector3(p.x, h + 0.05, p.y)
	var d := map.wake_sea_dir
	var yaw := atan2(-d.x, -d.y)
	return Transform3D(Basis(Vector3.UP, yaw), pos)


## The old spawn by the campfire (used by tests).
func camp_transform() -> Transform3D:
	var p := IslandMap.SPAWN + Vector2(-2.0, 3.0)
	var h := map.height_at(p.x, p.y)
	var look := Vector3(IslandMap.SPAWN.x + 4.0, h, IslandMap.SPAWN.y - 3.0)
	var pos := Vector3(p.x, h + 0.3, p.y)
	var yaw := atan2(-(look.x - pos.x), -(look.z - pos.z))
	return Transform3D(Basis(Vector3.UP, yaw), pos)
