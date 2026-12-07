class_name ExclusionZone
extends MonumentSite
## The Exclusion Zone: an abandoned, contaminated industrial site on the west plateau above the sea
## (IslandMap.ZONE), across the island from the military station, reached by the second dirt road from the camp.
## Models: assets/models/exclusion (tools/blender/make_exclusion_zone.py) plus reused military kit pieces
## (fence, containers, broken walls, rubble, rusty barrels, pallets). No NPCs, no lights, no per-frame scripts:
## the only state is the IndustrialCrates (server-rolled loot) and the radiation zones (Radiation).
##
## Layout (local metres from IslandMap.ZONE, +x east, +z south; the yard spans x -22..22, z -17..17):
##   north-west: the process hall, east bay collapsed (HOT inside: tanks, catwalk with a crate)
##   north-east: the sanitary checkpoint / decontamination block with suit lockers (SAFE)
##   south-west: the banded ventilation stack (edge contamination at its base)
##   centre-south: the waste basin with sunk drums (HOT), pipe racks over the yard
##   south-east: two storage tanks (CONTAMINATED), an open container with a crate between them and the fence (safe)
##   east gate (z 1..7) where the road comes in; radiation signs at the gate, the hall door and the basin.
## Radiation covers about a third of the yard; the gate, the decon block, the container and the racks are safe.

const YARD_FENCE := Vector2(21.3, 16.3)
const GATE_Z := Vector2(1.0, 7.0)          # east-side opening
const KIT := ["ez_hall", "ez_stack", "ez_admin", "ez_tank", "ez_piperack", "ez_pipe_low", "ez_waste_pit", "ez_drum", "ez_sign_rad"]
const KIT_DIR := "res://assets/models/exclusion/"

## model, x, z, yaw (deg), y offset, collision
const STRUCTURES := [
	["ez_hall", -6.0, -7.0, 0.0, 0.0, "tri"],
	["ez_admin", 13.0, -10.0, 0.0, 0.0, "tri"],
	["ez_stack", -17.0, 9.0, 0.0, 0.0, "tri"],
	["ez_tank", 12.0, 10.0, 0.0, 0.0, "tri"],
	["ez_tank", 18.5, 12.6, 140.0, 0.0, "tri"],
	["ez_waste_pit", -3.0, 11.0, 0.0, 0.0, "tri"],
	["ez_piperack", -2.0, 1.5, 0.0, 0.0, "tri"],
	["ez_piperack", 6.0, 1.5, 0.0, 0.0, "tri"],
	["container_open", 8.0, 15.0, 90.0, 0.0, "tri"],
	["container_white", -20.0, -1.5, 0.0, 0.0, "tri"],
	["container_red", 3.5, -14.0, 90.0, 0.0, "tri"],
	["wall_b", 6.5, -4.0, 30.0, 0.0, "tri"],
]

## model, x, z, yaw, y offset, collision, tilt
const PROPS := [
	["ez_sign_rad", 21.6, 0.2, 90.0, 0.0, "tri", 0.0],
	["ez_sign_rad", 21.6, 7.9, 90.0, 0.0, "tri", -5.0],
	["ez_sign_rad", -13.6, 0.6, 0.0, 0.0, "tri", 0.0],
	["ez_sign_rad", -3.0, 6.6, 180.0, 0.0, "tri", 8.0],
	["ez_sign_rad", 9.0, 6.0, 200.0, 0.0, "tri", 0.0],
	["ez_pipe_low", 4.0, 8.5, 20.0, 0.0, "tri", 0.0],
	["ez_pipe_low", -14.5, 3.0, -10.0, 0.0, "tri", 0.0],
	["ez_drum", -9.5, 3.2, 0.0, 0.0, "convex", 0.0],
	["ez_drum", -8.9, 3.7, 40.0, 0.0, "convex", 0.0],
	["ez_drum", -8.7, 2.6, 110.0, 0.3, "convex", 90.0],
	["ez_drum", 2.6, 10.2, 0.0, 0.0, "convex", 0.0],
	["ez_drum", 2.9, 12.8, 70.0, 0.3, "convex", 90.0],
	["ez_drum", -8.4, 12.4, 0.0, 0.0, "convex", 0.0],
	["ez_drum", -12.0, -3.2, 0.0, 0.12, "convex", 0.0],
	["ez_drum", -1.4, -4.0, 160.0, 0.42, "convex", 90.0],
	["barrel_rust", 15.5, 4.5, 0.0, 0.0, "convex", 0.0],
	["barrel_rust", 16.2, 4.9, 0.0, 0.0, "convex", 0.0],
	["barrel_rust", -19.0, 14.0, 20.0, 0.3, "convex", 90.0],
	["pallet", 18.5, -3.0, 15.0, 0.0, "convex", 0.0],
	["pallet", 18.5, -3.0, 8.0, 0.12, "convex", 0.0],
	["pallet", -6.0, -3.0, 30.0, 0.12, "convex", 0.0],
	["rubble", -10.0, 6.0, 0.0, 0.0, "tri", 0.0],
	["rubble", 1.0, -0.5, 140.0, 0.0, "tri", 0.0],
	["rubble", 15.0, -15.5, 80.0, 0.0, "tri", 0.0],
	["rubble", -20.0, 6.5, 200.0, 0.0, "tri", 0.0],
	["jersey", 18.0, 2.0, 0.0, 0.0, "convex", 0.0],
	["jersey", 17.5, 9.4, 10.0, 0.0, "convex", 0.0],
]

## Loot: kind, elite, x, z, y offset, yaw. Elite = inside a hot zone.
const CRATES := [
	[IndustrialLoot.Kind.SUPPLY, true, -15.95, -8.0, 3.2, 90.0],      # hall catwalk (hot)
	[IndustrialLoot.Kind.SUPPLY, true, -11.4, -4.6, 0.12, 15.0],      # hall floor between the tanks and the door (hot)
	[IndustrialLoot.Kind.SUPPLY, true, -6.2, 13.4, -0.35, 200.0],     # bottom of the waste basin (hot)
	[IndustrialLoot.Kind.SUPPLY, false, 8.0, 15.0, 0.17, 90.0],       # inside the open container (safe)
	[IndustrialLoot.Kind.SUPPLY, false, 19.2, -1.0, 0.0, -80.0],      # by the gate (safe)
	[IndustrialLoot.Kind.SUPPLY, false, -20.4, 12.8, 0.0, 10.0],      # behind the stack (edge)
	[IndustrialLoot.Kind.LOCKER, false, 15.0, -12.85, 0.12, 0.0],     # decon block lockers (safe)
	[IndustrialLoot.Kind.LOCKER, false, 16.0, -12.85, 0.12, 0.0],
	[IndustrialLoot.Kind.LOCKER, true, -16.1, -12.4, 0.12, 0.0],      # hall back wall (hot)
]

## Radiation zones: local x, z, radius, level (Radiation.LEVELS)
const RAD_ZONES := [
	[-11.0, -7.0, 7.0, "hot", "process hall"],
	[-1.5, -7.0, 6.5, "contaminated", "collapsed bay"],
	[-3.0, 11.0, 6.5, "hot", "waste basin"],
	[15.0, 11.5, 7.0, "contaminated", "storage tanks"],
	[-17.0, 9.0, 6.0, "edge", "ventilation stack"],
]

const FOOTPRINTS := {
	"ez_hall": [-11.3, -6.3, 11.3, 6.3],
	"ez_admin": [-5.2, -3.7, 5.2, 3.7],
	"ez_tank": [-3.35, -3.35, 3.35, 3.35],
	"ez_stack": [-2.4, -2.4, 2.4, 2.4],
	"container_open": [-1.22, -3.05, 1.22, 3.05],
	"container_white": [-1.22, -3.05, 1.22, 3.05],
	"container_red": [-1.22, -3.05, 1.22, 3.05],
}

var crates: Array[IndustrialCrate] = []


func build(island: IslandMap) -> void:
	map = island
	center = IslandMap.ZONE
	var t := Time.get_ticks_msec()
	for s in STRUCTURES:
		_plan.append(["Structures", s[0], s[1], s[2], s[3], s[4], s[5], 0.0, 600.0])
	_perimeter()
	for p in PROPS:
		_plan.append(["Props", p[0], p[1], p[2], p[3], p[4], p[5], p[6], 200.0])
	_build_layers()
	var loot := _group("Crates")
	for i in CRATES.size():
		var c: Array = CRATES[i]
		var crate := IndustrialCrate.new()
		crate.name = "EzCrate_%d" % i            # stable name: the RPC path is the same on every peer
		crate.setup_zone(c[0], c[1], 6151 * (i + 1) + Game.session_seed)
		crate.position = Vector3(c[2], _ground(c[2], c[3]) + c[4], c[3])
		crate.rotation.y = deg_to_rad(c[5])
		loot.add_child(crate)
		crates.append(crate)
	print("[ExclusionZone] built in %d ms: %d crates, %d radiation zones" % [Time.get_ticks_msec() - t, crates.size(), RAD_ZONES.size()])


func register_radiation(rad: Radiation) -> void:
	for z in RAD_ZONES:
		rad.add_zone(Vector3(center.x + z[0], 0.0, center.y + z[1]), z[2], z[3], z[4])


func _model_path(model: String) -> String:
	return (KIT_DIR if model in KIT else dir) + model + ".glb"


## Chain-link fence on the yard edge, gaps and broken stretches, east gate. Fixed seed: the same for everyone.
func _perimeter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1986
	var fx := YARD_FENCE.x
	var fz := YARD_FENCE.y
	var sides := [
		[Vector2(-fx, -fz), Vector2(1, 0), 0.0],
		[Vector2(fx, -fz), Vector2(0, 1), -90.0],
		[Vector2(fx, fz), Vector2(-1, 0), 180.0],
		[Vector2(-fx, fz), Vector2(0, -1), 90.0],
	]
	for side in sides:
		var a: Vector2 = side[0]
		var d: Vector2 = side[1]
		var yaw: float = side[2]
		var length := (fx if d.x != 0.0 else fz) * 2.0
		var n := int(length / 3.0)
		for k in n:
			var p := a + d * (3.0 * k)
			var mid := p + d * 1.5
			if d.y != 0.0 and absf(a.x - fx) < 0.1 and mid.y > GATE_Z.x - 1.5 and mid.y < GATE_Z.y + 1.5:
				continue                                   # east gate opening
			var r := rng.randf()
			if r < 0.12:
				continue                                   # fallen / missing panel
			elif r < 0.2:
				_plan.append(["Perimeter", "rubble", mid.x, mid.y, rng.randf() * 360.0, 0.0, "tri", 0.0, 200.0])
			elif r < 0.34:
				_plan.append(["Perimeter", "fence", p.x, p.y, yaw, -0.12, "tri", rng.randf_range(-18.0, -9.0) if rng.randf() < 0.5 else rng.randf_range(9.0, 18.0), 260.0])
			else:
				_plan.append(["Perimeter", "fence", p.x, p.y, yaw, 0.0, "tri", 0.0, 260.0])
	_plan.append(["Perimeter", "wall_b", fx, GATE_Z.x - 1.1, -90.0, 0.0, "tri", 0.0, 400.0])
	_plan.append(["Perimeter", "wall_b", fx, GATE_Z.y + 2.0, -90.0, 0.0, "tri", 0.0, 400.0])


## World-space corner polygons of every building footprint (for the island map).
static func footprints_world() -> Array:
	var out: Array = []
	for s in STRUCTURES:
		if not FOOTPRINTS.has(s[0]):
			continue
		var f: Array = FOOTPRINTS[s[0]]
		var b := Basis(Vector3.UP, deg_to_rad(s[3]))
		var c := Vector3(IslandMap.ZONE.x + s[1], 0, IslandMap.ZONE.y + s[2])
		var poly := PackedVector2Array()
		for q in [Vector3(f[0], 0, f[1]), Vector3(f[2], 0, f[1]), Vector3(f[2], 0, f[3]), Vector3(f[0], 0, f[3])]:
			var w: Vector3 = c + b * q
			poly.append(Vector2(w.x, w.z))
		out.append(poly)
	return out


## True under a building / tank: the grass scatter leaves these spots bare.
static func blocks_grass(x: float, z: float) -> bool:
	var lx := x - IslandMap.ZONE.x
	var lz := z - IslandMap.ZONE.y
	if absf(lx) > IslandMap.ZONE_HALF.x or absf(lz) > IslandMap.ZONE_HALF.y:
		return false
	for s in STRUCTURES:
		if not FOOTPRINTS.has(s[0]):
			continue
		var f: Array = FOOTPRINTS[s[0]]
		var a := deg_to_rad(s[3])
		var dx: float = lx - s[1]
		var dz: float = lz - s[2]
		var mx := cos(a) * dx - sin(a) * dz
		var mz := sin(a) * dx + cos(a) * dz
		if mx > f[0] - 0.3 and mx < f[2] + 0.3 and mz > f[1] - 0.3 and mz < f[3] + 0.3:
			return true
	return false
