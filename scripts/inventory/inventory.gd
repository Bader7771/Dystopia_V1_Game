class_name Inventory
extends RefCounted
## Slot-based container, used for the player and for loot containers.
## Player layout: slots 0..HOTBAR_SIZE-1 are the hotbar (belt), then the main grid (backpack), then
## EQUIP_SIZE equipment slots (head, chest armour, torso, hands, legs, feet, face: see ItemData.Slot) that only accept
## matching clothing.
## A loot container is a plain grid: Inventory.new(n, false).

signal changed

const HOTBAR_SIZE := 6
const MAIN_SIZE := 30
const EQUIP_SIZE := ItemData.Slot.FACE + 1
const EQUIP_START := HOTBAR_SIZE + MAIN_SIZE

var slots: Array = []  # each: { "id": StringName, "qty": int, ...extra per-item state (e.g. "ammo") } or null
var storage_size := 0  # slots that hold anything (hotbar + backpack, or the whole container)
var player_layout := true


func _init(n_storage: int = HOTBAR_SIZE + MAIN_SIZE, is_player: bool = true) -> void:
	player_layout = is_player
	storage_size = n_storage
	slots.resize(n_storage + (EQUIP_SIZE if is_player else 0))
	slots.fill(null)


func size() -> int:
	return slots.size()


func get_slot(i: int):
	return slots[i]


func is_equip_slot(i: int) -> bool:
	return player_layout and i >= EQUIP_START


## Equipment slot index for an equip-slot kind (ItemData.Slot), or -1.
func equip_index(kind: int) -> int:
	return EQUIP_START + kind if player_layout and kind >= 0 else -1


## Can item `id` be placed into slot `i`?
func accepts(i: int, id: StringName) -> bool:
	if i < 0 or i >= slots.size():
		return false
	var d: ItemData = Items.get_item(id)
	if d == null:
		return false
	if not is_equip_slot(i):
		return true
	if d.category != ItemData.Category.CLOTHING or EQUIP_START + d.equip_slot != i:
		return false
	# a one-piece outfit (hazmat suit) covers every clothing slot: nothing is worn with it
	for j in range(EQUIP_START, slots.size()):
		if j == i or slots[j] == null:
			continue
		var other: ItemData = Items.get_item(slots[j].id)
		if d.full_body or (other and other.full_body):
			return false
	return true


## How many of `id` would fit into storage right now.
func space_for(id: StringName, extra := {}) -> int:
	var data: ItemData = Items.get_item(id)
	if data == null:
		return 0
	var n := 0
	for i in storage_size:
		var s = slots[i]
		if s == null:
			n += data.max_stack
		elif s.id == id and _matching_state(s, extra):
			n += data.max_stack - s.qty
	return n


## Per-item state of a slot (everything except id / qty), e.g. {"ammo": 12} for a rifle.
static func extra_of(s) -> Dictionary:
	var e := {}
	if s == null:
		return e
	for k in s:
		if k != "id" and k != "qty":
			e[k] = s[k]
	return e


static func _matching_state(slot: Dictionary, extra: Dictionary) -> bool:
	return slot.id != SmokingSession.PACK or SmokingSession.remaining(slot) == SmokingSession.remaining(extra)


## Adds items, filling existing stacks first, then empty slots (backpack first for resources and clothing,
## hotbar first for tools and weapons). Never touches equipment slots. Returns the amount that did not fit.
## `extra` is per-item state copied into new slots of unstackable items (e.g. the rifle's loaded rounds).
func add_item(id: StringName, qty: int, extra := {}) -> int:
	var data: ItemData = Items.get_item(id)
	if data == null or qty <= 0:
		return qty
	var start := qty
	for i in storage_size:
		var s = slots[i]
		if s != null and s.id == id and s.qty < data.max_stack and _matching_state(s, extra):
			var take: int = min(qty, data.max_stack - s.qty)
			s.qty += take
			qty -= take
			if qty == 0:
				changed.emit()
				return 0
	var order := range(storage_size)
	if player_layout and (not data.is_holdable() or id == SmokingSession.PACK):
		order = range(HOTBAR_SIZE, storage_size) + range(HOTBAR_SIZE)
	for i in order:
		if slots[i] == null:
			var take: int = min(qty, data.max_stack)
			slots[i] = {"id": id, "qty": take}
			if id == SmokingSession.PACK:
				slots[i].cigarettes = SmokingSession.remaining(extra)
			elif data.max_stack == 1:
				slots[i].merge(extra)
				if id == &"shotgun":
					slots[i].ammo = clampi(int(extra.get("ammo", 2)), 0, 2)
			qty -= take
			if qty == 0:
				break
	if qty != start:
		changed.emit()
	return qty


## Removes up to qty from slot i. Returns the amount removed.
func take_from(i: int, qty: int) -> int:
	var s = slots[i]
	if s == null:
		return 0
	var n: int = min(qty, s.qty)
	s.qty -= n
	if s.qty <= 0:
		slots[i] = null
	changed.emit()
	return n


## Remove up to qty of `id` from storage (backpack first, then the belt). Returns the amount removed.
func remove_item(id: StringName, qty: int) -> int:
	var done := 0
	var order := range(storage_size - 1, -1, -1)
	for i in order:
		if done >= qty:
			break
		var s = slots[i]
		if s != null and s.id == id:
			var n: int = min(qty - done, s.qty)
			s.qty -= n
			done += n
			if s.qty <= 0:
				slots[i] = null
	if done > 0:
		changed.emit()
	return done


func count(id: StringName) -> int:
	var n := 0
	for s in slots:
		if s != null and s.id == id:
			n += s.qty
	return n


## Move/merge/swap from one slot to another (drag & drop inside this inventory).
func move(from: int, to: int) -> void:
	transfer(self, from, to)


## Move/merge/swap from slot `from` of inventory `src` into slot `to` of this inventory.
## Equipment slots only accept matching clothing; a swap that would put the wrong item into an
## equipment slot is refused. Returns true if anything moved.
func transfer(src: Inventory, from: int, to: int) -> bool:
	if (src == self and from == to) or src.slots[from] == null:
		return false
	var a = src.slots[from]
	var b = slots[to]
	if not accepts(to, a.id):
		return false
	if b != null and b.id == a.id and _matching_state(a, b):
		var data: ItemData = Items.get_item(a.id)
		var take: int = min(a.qty, data.max_stack - b.qty)
		if take <= 0:
			return false
		b.qty += take
		a.qty -= take
		if a.qty <= 0:
			src.slots[from] = null
	else:
		if b != null and not src.accepts(from, b.id):
			return false
		slots[to] = a
		src.slots[from] = b
	changed.emit()
	if src != self:
		src.changed.emit()
	return true


## Move a whole stack from `src` slot into this inventory wherever it fits. Returns true if anything moved.
func quick_add_from(src: Inventory, from: int) -> bool:
	var s = src.slots[from]
	if s == null:
		return false
	var left := add_item(s.id, s.qty, extra_of(s))
	if left == s.qty:
		return false
	src.slots[from] = null if left == 0 else s.merged({"qty": left}, true)
	src.changed.emit()
	return true


## Equip the clothing in slot i (swapping out anything already worn), or unequip it if i is an
## equipment slot. Returns true on success.
func toggle_equip(i: int) -> bool:
	var s = slots[i]
	if s == null or not player_layout:
		return false
	if is_equip_slot(i):
		for j in range(HOTBAR_SIZE, storage_size) + range(HOTBAR_SIZE):
			if slots[j] == null:
				return transfer(self, i, j)
		return false
	var d: ItemData = Items.get_item(s.id)
	if d.category != ItemData.Category.CLOTHING:
		return false
	var target := equip_index(d.equip_slot)
	var worn: Array[int] = []
	for j in range(EQUIP_START, slots.size()):
		if slots[j] != null and j != target:
			var wd: ItemData = Items.get_item(slots[j].id)
			if d.full_body or (wd and wd.full_body):
				worn.append(j)
	if not worn.is_empty():
		# putting on / over a one-piece outfit: everything else worn goes to the backpack first (if it fits)
		var free: Array[int] = []
		for j in range(HOTBAR_SIZE, storage_size) + range(HOTBAR_SIZE):
			if slots[j] == null and j != i:
				free.append(j)
		if free.size() < worn.size():
			return false
		for k in worn.size():
			slots[free[k]] = slots[worn[k]]
			slots[worn[k]] = null
	return transfer(self, i, target)


## Item ids currently worn.
func equipped() -> Array[StringName]:
	var out: Array[StringName] = []
	if not player_layout:
		return out
	for i in range(EQUIP_START, slots.size()):
		if slots[i] != null:
			out.append(slots[i].id)
	return out


## Split half of a stack into the first empty storage slot.
func split(i: int) -> void:
	var s = slots[i]
	if s == null or s.qty < 2:
		return
	var order := range(HOTBAR_SIZE, storage_size) + range(HOTBAR_SIZE) if player_layout else range(storage_size)
	for j in order:
		if slots[j] == null:
			var half: int = s.qty / 2
			s.qty -= half
			slots[j] = s.merged({"qty": half}, true)
			changed.emit()
			return
