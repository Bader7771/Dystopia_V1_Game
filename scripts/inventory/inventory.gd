class_name Inventory
extends RefCounted
## Slot-based container. Slots 0..HOTBAR_SIZE-1 are the hotbar; the rest are the main grid.

signal changed

const HOTBAR_SIZE := 6
const MAIN_SIZE := 30

var slots: Array = []  # each: { "id": StringName, "qty": int } or null


func _init() -> void:
	slots.resize(HOTBAR_SIZE + MAIN_SIZE)
	slots.fill(null)


func size() -> int:
	return slots.size()


func get_slot(i: int):
	return slots[i]


## Adds items, filling existing stacks first, then empty slots (main grid first for resources,
## hotbar first for tools). Returns the amount that did not fit.
func add_item(id: StringName, qty: int) -> int:
	var data: ItemData = Items.get_item(id)
	if data == null or qty <= 0:
		return qty
	for i in slots.size():
		var s = slots[i]
		if s != null and s.id == id and s.qty < data.max_stack:
			var take: int = min(qty, data.max_stack - s.qty)
			s.qty += take
			qty -= take
			if qty == 0:
				changed.emit()
				return 0
	var order := range(slots.size())
	if data.category == ItemData.Category.RESOURCE:
		order = range(HOTBAR_SIZE, slots.size()) + range(HOTBAR_SIZE)
	for i in order:
		if slots[i] == null:
			var take: int = min(qty, data.max_stack)
			slots[i] = {"id": id, "qty": take}
			qty -= take
			if qty == 0:
				break
	changed.emit()
	return qty


func count(id: StringName) -> int:
	var n := 0
	for s in slots:
		if s != null and s.id == id:
			n += s.qty
	return n


## Move/merge/swap from one slot to another (drag & drop).
func move(from: int, to: int) -> void:
	if from == to or slots[from] == null:
		return
	var a = slots[from]
	var b = slots[to]
	if b != null and b.id == a.id:
		var data: ItemData = Items.get_item(a.id)
		var take: int = min(a.qty, data.max_stack - b.qty)
		b.qty += take
		a.qty -= take
		if a.qty <= 0:
			slots[from] = null
	else:
		slots[to] = a
		slots[from] = b
	changed.emit()


## Split half of a stack into the first empty slot.
func split(i: int) -> void:
	var s = slots[i]
	if s == null or s.qty < 2:
		return
	for j in range(HOTBAR_SIZE, slots.size()) + range(HOTBAR_SIZE):
		if slots[j] == null:
			var half: int = s.qty / 2
			s.qty -= half
			slots[j] = {"id": s.id, "qty": half}
			changed.emit()
			return
