class_name IslandMap
extends RefCounted
## Deterministic island data: heights, forest density and ground-variation fields.
## Shared by the terrain mesh, the terrain shader control map and the vegetation scatter.

const SIZE := 512             # metres, square, centred on origin
const HALF := SIZE / 2
const N := SIZE + 1           # height samples per side (1 m spacing)
const SEA_LEVEL := 0.0
const SPAWN := Vector2(38.0, 62.0)
const SPAWN_CLEARING_RADIUS := 16.0   # the old camp clearing (campfire) around SPAWN
const WAKE_CLEAR_RADIUS := 9.0         # kept free of trees / rocks around the beach where the player wakes up
## Abandoned Military Supply Station: centre and half extents (x, z) of its levelled yard, in the open east meadow.
const MONUMENT := Vector2(130.0, 34.0)
const MONUMENT_HALF := Vector2(30.0, 26.0)
const MONUMENT_FADE := 14.0             # metres over which the levelled pad blends back into the hills
## Dirt road from the monument's west gate to the old campfire clearing.
const ROAD := [Vector2(98.0, 35.5), Vector2(88.0, 39.0), Vector2(76.0, 45.0), Vector2(64.0, 51.0), Vector2(53.0, 56.5)]
const ROAD_HALF_WIDTH := 1.8
## Exclusion Zone (ExclusionZone): the abandoned radioactive industrial site on the west plateau above the sea,
## across the island from the military monument. Levelled the same way; a second dirt road runs to it from the
## camp clearing, down the west slope and across the lowland.
const ZONE := Vector2(-136.0, 46.0)
const ZONE_HALF := Vector2(22.0, 17.0)
const ZONE_FADE := 14.0
const ZONE_ROAD := [Vector2(-113.0, 50.0), Vector2(-104.0, 58.0), Vector2(-92.0, 66.0), Vector2(-74.0, 68.5),
	Vector2(-52.0, 68.0), Vector2(-30.0, 67.0), Vector2(-12.0, 65.5), Vector2(6.0, 64.0), Vector2(23.0, 62.5)]
const ROADS := [ROAD, ZONE_ROAD]

var heights := PackedFloat32Array()
var forest := PackedFloat32Array()   # 0..1 per sample
var variation := PackedFloat32Array()  # 0..1, grass tint / patch variation
var dirt := PackedFloat32Array()     # 0..1 dirt patches
var road := PackedFloat32Array()     # 0..1 road / gravel yard (terrain shader: control alpha)

var _coast := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _forest := FastNoiseLite.new()
var _var := FastNoiseLite.new()
var _warp := FastNoiseLite.new()
var _spawn_h := 0.0
var monument_height := 0.0           ## ground level of the levelled monument yard
var zone_height := 0.0               ## ground level of the levelled exclusion zone

## Where the survivor wakes up: on the grass just above a beach, and the direction to the sea.
var wake_spot := Vector2.ZERO
var wake_sea_dir := Vector2(0, 1)


func _init(seed_value: int = 1337) -> void:
	_coast.seed = seed_value; _coast.frequency = 1.0 / 45.0; _coast.fractal_octaves = 3
	_hills.seed = seed_value + 1; _hills.frequency = 1.0 / 210.0; _hills.fractal_octaves = 5
	_ridge.seed = seed_value + 2; _ridge.frequency = 1.0 / 95.0; _ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED; _ridge.fractal_octaves = 4
	_detail.seed = seed_value + 3; _detail.frequency = 1.0 / 22.0; _detail.fractal_octaves = 3
	_forest.seed = seed_value + 4; _forest.frequency = 1.0 / 120.0; _forest.fractal_octaves = 4
	_var.seed = seed_value + 5; _var.frequency = 1.0 / 35.0; _var.fractal_octaves = 3
	_warp.seed = seed_value + 6; _warp.frequency = 1.0 / 160.0; _warp.fractal_octaves = 2


func generate() -> void:
	var t0 := Time.get_ticks_msec()
	_spawn_h = _raw_height(SPAWN.x, SPAWN.y)
	monument_height = snappedf(_raw_height(MONUMENT.x, MONUMENT.y), 0.05)
	zone_height = snappedf(_raw_height(ZONE.x, ZONE.y), 0.05)
	heights.resize(N * N)
	forest.resize(N * N)
	variation.resize(N * N)
	dirt.resize(N * N)
	road.resize(N * N)
	for j in N:
		var z := float(j - HALF)
		for i in N:
			var x := float(i - HALF)
			var k := j * N + i
			var h := _shaped_height(x, z)
			heights[k] = h
			var f := 0.0
			if h > 2.6 and h < 38.0:
				var w := _warp.get_noise_2d(x, z) * 40.0
				f = smoothstep(-0.12, 0.2, _forest.get_noise_2d(x + w, z - w))
				f *= smoothstep(2.6, 5.0, h) * (1.0 - smoothstep(30.0, 38.0, h))
				var ds := Vector2(x, z).distance_to(SPAWN)
				f *= smoothstep(SPAWN_CLEARING_RADIUS, SPAWN_CLEARING_RADIUS + 14.0, ds)
			forest[k] = f
			variation[k] = clamp(_var.get_noise_2d(x, z) * 0.9 + 0.5, 0.0, 1.0)
			dirt[k] = smoothstep(0.42, 0.62, _detail.get_noise_2d(x * 0.8 + 500.0, z * 0.8))
			road[k] = _road_mask(x, z)
	_find_wake_spot()
	_clear_forest_around(wake_spot, WAKE_CLEAR_RADIUS + 4.0, 12.0)
	print("[IslandMap] generated in %d ms, wake spot %s" % [Time.get_ticks_msec() - t0, str(wake_spot)])


## Scan the coast for a gently sloping grassy spot right above the sand with open sea in front of it.
## Prefers the side of the island facing the old camp so the first walk inland finds it.
func _find_wake_spot() -> void:
	var best := -1e9
	var pref := SPAWN.normalized()
	for k in 240:
		var a := k * TAU / 240.0
		var d := Vector2(cos(a), sin(a))
		var r := 250.0
		while r > 30.0 and height_at(d.x * r, d.y * r) < 3.55:
			r -= 0.5
		var p := d * r
		var h := height_at(p.x, p.y)
		if h < 3.45 or h > 4.3:
			continue
		var flat := 1.0
		for o in [Vector2.ZERO, Vector2(2.5, 0), Vector2(-2.5, 0), Vector2(0, 2.5), Vector2(0, -2.5)]:
			flat = minf(flat, normal_at(p.x + o.x, p.y + o.y).y)
		if flat < 0.96:
			continue
		# sand then water in front
		if height_at(p.x + d.x * 40.0, p.y + d.y * 40.0) > -0.5 or height_at(p.x + d.x * 9.0, p.y + d.y * 9.0) > 3.4:
			continue
		var score := flat * 6.0 + d.dot(pref) * 2.5 - forest_at(p.x, p.y) * 2.0 - absf(h - 3.7)
		if score > best:
			best = score
			wake_spot = p
			wake_sea_dir = d
	if best < -1e8:
		wake_spot = SPAWN
		wake_sea_dir = SPAWN.normalized()


func _clear_forest_around(c: Vector2, r0: float, fade: float) -> void:
	var r1 := r0 + fade
	for j in range(int(c.y - r1) + HALF, int(c.y + r1) + HALF + 1):
		for i in range(int(c.x - r1) + HALF, int(c.x + r1) + HALF + 1):
			if i < 0 or j < 0 or i >= N or j >= N:
				continue
			var d := Vector2(i - HALF, j - HALF).distance_to(c)
			if d < r1:
				forest[j * N + i] *= smoothstep(r0, r1, d)


## Distance (metres, xz) from the wake-up spot.
func wake_dist(x: float, z: float) -> float:
	return Vector2(x, z).distance_to(wake_spot)


func _raw_height(x: float, z: float) -> float:
	var p := Vector2(x * 0.93, z * 1.08)
	var r := p.length()
	var ang := atan2(p.y, p.x)
	var coast_r := 182.0 + _coast.get_noise_2d(cos(ang) * 55.0, sin(ang) * 55.0) * 34.0
	var mask := clampf(1.0 - (r - (coast_r - 30.0)) / 55.0, 0.0, 1.0)

	var w := _warp.get_noise_2d(x, z) * 35.0
	var hills := _hills.get_noise_2d(x + w, z - w) * 16.0 + 7.0
	var mc := Vector2(-60.0, -92.0)
	var dm := Vector2(x + (z + 92.0) * 0.35, z).distance_to(mc)  # skewed into a ridge line
	var bump := exp(-pow(dm / 72.0, 2.0))
	var ridge := _ridge.get_noise_2d(x, z) * 0.5 + 0.5
	var mountain := bump * (44.0 + 34.0 * ridge * ridge) + pow(bump, 6.0) * 18.0
	var detail := _detail.get_noise_2d(x, z) * 1.3

	var land := 3.2 + maxf(hills, 0.0) * 0.9 + hills * 0.25 + mountain + detail
	# coast profile: sea floor -> flat beach band -> land
	var beach := lerpf(-7.0, 1.4, smoothstep(0.0, 0.42, mask))
	var inland := smoothstep(0.34, 0.8, mask)
	return beach + maxf(land - 1.4, 0.0) * inland


func _shaped_height(x: float, z: float) -> float:
	var h := _raw_height(x, z)
	# flatten a clearing around the spawn point
	var d := Vector2(x, z).distance_to(SPAWN)
	var t := smoothstep(SPAWN_CLEARING_RADIUS + 10.0, SPAWN_CLEARING_RADIUS - 6.0, d)
	h = lerpf(h, lerpf(h, _spawn_h, 0.85), t)
	# level the monument yard (exactly flat inside, blended out over MONUMENT_FADE)
	var dm := military_dist(x, z)
	if dm < MONUMENT_FADE:
		h = lerpf(h, monument_height, smoothstep(MONUMENT_FADE, 0.0, dm))
	var dz := zone_dist(x, z)
	if dz < ZONE_FADE:
		h = lerpf(h, zone_height, smoothstep(ZONE_FADE, 0.0, dz))
	# ease the road's cross-slope a little
	var rd := _road_dist(x, z)
	if rd < 4.0:
		h = lerpf(h, _road_level(x, z, h), smoothstep(4.0, 1.0, rd) * 0.5)
	return h


## Distance (m, xz) from the nearest monument's levelled yard rectangle (0 inside): the military station or the
## exclusion zone. Everything that keeps out of "the monument" (scatter, animals, beach spawns) avoids both.
func monument_dist(x: float, z: float) -> float:
	return minf(military_dist(x, z), zone_dist(x, z))


func military_dist(x: float, z: float) -> float:
	var q := (Vector2(x, z) - MONUMENT).abs() - MONUMENT_HALF
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length()


func zone_dist(x: float, z: float) -> float:
	var q := (Vector2(x, z) - ZONE).abs() - ZONE_HALF
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length()


## True if (x, z) is on a monument yard or within `margin` metres of it (scatter keeps out).
func near_monument(x: float, z: float, margin := 2.0) -> bool:
	return monument_dist(x, z) < margin


func _road_dist(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := 1e9
	for road_pts: Array in ROADS:
		for i in road_pts.size() - 1:
			var a: Vector2 = road_pts[i]
			var b: Vector2 = road_pts[i + 1]
			var ab := b - a
			var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			best = minf(best, p.distance_to(a + ab * t))
	return best


func _road_level(x: float, z: float, h: float) -> float:
	# average of the ground a few metres to either side: removes most of the camber across the road
	var hs := 0.0
	for o in [Vector2(2.5, 0), Vector2(-2.5, 0), Vector2(0, 2.5), Vector2(0, -2.5)]:
		hs += _raw_height(x + o.x, z + o.y)
	return lerpf(h, hs * 0.25, 0.6)


## 0..1: the dirt road, and patchy gravel / bare earth across the monument yard.
func _road_mask(x: float, z: float) -> float:
	var r := 1.0 - smoothstep(ROAD_HALF_WIDTH - 0.6, ROAD_HALF_WIDTH + 0.9, _road_dist(x, z))
	r *= 0.85 + 0.15 * _detail.get_noise_2d(x * 3.0, z * 3.0)
	var dm := military_dist(x, z)
	if dm < 3.0:
		var patch := smoothstep(-0.25, 0.35, _var.get_noise_2d(x * 1.7 + 90.0, z * 1.7))
		var yard := (1.0 - smoothstep(0.0, 3.0, dm)) * lerpf(0.35, 0.95, patch)
		# the drive from the gate to the yard centre stays bare
		var lp := Vector2(x, z) - MONUMENT
		if absf(lp.y - 1.5) < 3.0 and lp.x < 6.0:
			yard = maxf(yard, 0.9 * (1.0 - smoothstep(2.0, 3.0, absf(lp.y - 1.5))))
		r = maxf(r, yard)
	var dz := zone_dist(x, z)
	if dz < 3.0:
		# the industrial site: mostly cracked concrete / gravel, a few weedy patches
		var patch := smoothstep(-0.35, 0.3, _var.get_noise_2d(x * 1.4 - 70.0, z * 1.4))
		var yard := (1.0 - smoothstep(0.0, 3.0, dz)) * lerpf(0.45, 1.0, patch)
		var lp := Vector2(x, z) - ZONE
		if absf(lp.y - 4.0) < 3.0 and lp.x > -6.0:          # drive in from the east gate
			yard = maxf(yard, 0.9 * (1.0 - smoothstep(2.0, 3.0, absf(lp.y - 4.0))))
		r = maxf(r, yard)
	return clampf(r, 0.0, 1.0)


func road_at(x: float, z: float) -> float:
	return _bilinear(road, x, z)


## Scatter (trees, rocks, grass...) keeps off the monument yard and the road. Callers test this AFTER their random
## draws, so the rest of the island keeps exactly the layout it had before the monument existed.
func keep_clear(x: float, z: float, margin := 4.0) -> bool:
	return monument_dist(x, z) < margin or road_at(x, z) > 0.25


func _idx(i: int, j: int) -> int:
	return clampi(j, 0, N - 1) * N + clampi(i, 0, N - 1)


func _bilinear(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx := x + HALF
	var fz := z + HALF
	var i := int(floor(fx))
	var j := int(floor(fz))
	var tx := fx - i
	var tz := fz - j
	var a := arr[_idx(i, j)]
	var b := arr[_idx(i + 1, j)]
	var c := arr[_idx(i, j + 1)]
	var d := arr[_idx(i + 1, j + 1)]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func height_at(x: float, z: float) -> float:
	return _bilinear(heights, x, z)


func forest_at(x: float, z: float) -> float:
	return _bilinear(forest, x, z)


func variation_at(x: float, z: float) -> float:
	return _bilinear(variation, x, z)


func normal_at(x: float, z: float) -> Vector3:
	var hl := height_at(x - 1.0, z)
	var hr := height_at(x + 1.0, z)
	var hd := height_at(x, z - 1.0)
	var hu := height_at(x, z + 1.0)
	return Vector3(hl - hr, 2.0, hd - hu).normalized()


func is_inside(x: float, z: float, margin: float = 2.0) -> bool:
	return absf(x) < HALF - margin and absf(z) < HALF - margin


## RGBA8 control texture for the terrain shader: R forest, G variation, B dirt, A road / gravel yard.
func make_control_image() -> Image:
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for j in N:
		for i in N:
			var k := j * N + i
			img.set_pixel(i, j, Color(forest[k], variation[k], dirt[k], road[k]))
	return img
