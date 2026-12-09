class_name BuildingData
extends RefCounted

const PLAN := &"building_plan"
const LOCK := &"door_lock"
const SATCHEL := &"satchel_charge"
const SATCHEL_FUSE := 5.0
const SATCHEL_REACH := 2.8
const SATCHEL_DAMAGE := 115.0
const SATCHEL_RADIUS := 2.45
const SATCHEL_SURFACE_OFFSET := 0.081
const MAX_ACTIVE_SATCHELS := 12
const LOCK_MOUNT := Vector3(0.925, 1.24, 0.044)
const FOUNDATION := &"foundation"
const ROOF := &"roof"
const WALL := &"wall"
const FRAME := &"doorway"
const DOOR := &"door"
const STORAGE := &"storage"
const ORDER := [FOUNDATION, WALL, FRAME, DOOR, ROOF, STORAGE]
const GROUPS := [
	{"title": "Foundations", "first": 0, "end": 1},
	{"title": "Walls", "first": 1, "end": 4},
	{"title": "Roofs", "first": 4, "end": 5},
	{"title": "Storage", "first": 5, "end": 6},
]
const PLACEMENT := {
	FOUNDATION: "Aim at level ground or an existing foundation edge",
	WALL: "Aim at the edge of a foundation",
	FRAME: "Aim at an empty foundation edge",
	DOOR: "Aim at an empty doorway",
	ROOF: "Aim above supported walls",
	STORAGE: "Aim at the floor inside your building zone",
}
const PIECES := {
	FOUNDATION: {"health": 335.0, "blast_resistance": 0.22, "title": "Wooden foundation", "wood": 75, "stone": 25,
		"footprint": Vector2(2.4, 2.4), "height": 0.0},
	ROOF: {"health": 180.0, "blast_resistance": 0.09, "title": "Wooden roof", "wood": 60, "stone": 0,
		"footprint": Vector2(2.4, 2.4), "height": 0.23},
	WALL: {"health": 270.0, "blast_resistance": 0.15, "title": "Wooden wall", "wood": 100, "stone": 50,
		"footprint": Vector2(2.4, 0.27), "height": 2.32},
	FRAME: {"health": 240.0, "blast_resistance": 0.12, "title": "Wooden doorway", "wood": 85, "stone": 35,
		"footprint": Vector2(2.4, 0.27), "height": 2.32},
	DOOR: {"health": 185.0, "blast_resistance": 0.08, "title": "Wooden door", "wood": 60, "stone": 0,
		"footprint": Vector2(1.06, 0.22), "height": 2.08},
	STORAGE: {"health": 150.0, "blast_resistance": 0.04, "title": "Large wooden box", "wood": 120, "stone": 0,
		"footprint": Vector2(1.76, 1.02), "height": 0.80},
}

const RADIUS := 9.0
const GRID := 1.2
const TILE := GRID * 2.0
const WALL_TOP := 2.32
const FLOOR_CLEARANCE := 0.12
const FOOTING_DEPTH := 0.47
const NEIGHBORS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]
const STORAGE_GRID := 0.25
const REACH := 5.5
const STORAGE_SLOTS := 18
const DOOR_HINGE := Vector3(-0.55, 0, 0)
const DOOR_OPEN := -PI * 0.5
const DOOR_CENTER := Vector3(0.53, 1.055, 0)

static func is_segment(kind: StringName) -> bool:
	return kind == WALL or kind == FRAME


static func model(kind: StringName, legacy := false) -> PackedScene:
	var asset := "framed_%s" % kind if is_segment(kind) and not legacy else String(kind)
	return load("res://assets/models/building/%s.glb" % asset) as PackedScene


static func cost(kind: StringName) -> Dictionary:
	var piece: Dictionary = PIECES[kind]
	return {&"wood": piece.wood, &"stone": piece.stone}
