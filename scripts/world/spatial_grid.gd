class_name SpatialGrid
extends RefCounted
## 2D (xz) hash of circles for fast "is this spot free?" checks while scattering objects.

var cell := 4.0
var _cells := {}
var _max_r := 0.0


func _init(cell_size := 4.0) -> void:
	cell = cell_size


func _key(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x / cell)), int(floor(z / cell)))


func add(p: Vector3, r: float) -> void:
	var k := _key(p.x, p.z)
	if not _cells.has(k):
		_cells[k] = []
	_cells[k].append(Vector3(p.x, r, p.z))
	_max_r = maxf(_max_r, r)


## True if a circle of radius r at p overlaps nothing (with an extra gap).
func is_free(p: Vector3, r: float, gap := 0.0) -> bool:
	var reach := r + _max_r + gap
	var k0 := _key(p.x - reach, p.z - reach)
	var k1 := _key(p.x + reach, p.z + reach)
	for cz in range(k0.y, k1.y + 1):
		for cx in range(k0.x, k1.x + 1):
			var arr = _cells.get(Vector2i(cx, cz))
			if arr == null:
				continue
			for c in arr:
				var dx: float = c.x - p.x
				var dz: float = c.z - p.z
				var rr: float = c.y + r + gap
				if dx * dx + dz * dz < rr * rr:
					return false
	return true


## Distance to the nearest stored circle centre (capped at max_d).
func nearest(p: Vector3, max_d: float) -> float:
	var best := max_d
	var k0 := _key(p.x - max_d, p.z - max_d)
	var k1 := _key(p.x + max_d, p.z + max_d)
	for cz in range(k0.y, k1.y + 1):
		for cx in range(k0.x, k1.x + 1):
			var arr = _cells.get(Vector2i(cx, cz))
			if arr == null:
				continue
			for c in arr:
				best = minf(best, Vector2(c.x - p.x, c.z - p.z).length())
	return best
