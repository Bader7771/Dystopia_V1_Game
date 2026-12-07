class_name CraftingQueue
extends Node
## The player's crafting queue (node "Crafting" on the player). Ingredients are taken from the inventory when a
## job is queued (so they cannot be spent twice), refunded if it is cancelled, and the output goes into the
## inventory when each craft finishes (dropped at the player's feet if there is no room). Crafting keeps going
## while the inventory is closed; it pauses with the game menu.

signal queue_changed
signal crafted(id: StringName, qty: int)

const MAX_JOBS := 8

class Job:
	var recipe: Recipe
	var count := 1        ## crafts still to do in this job
	var progress := 0.0   ## seconds into the current craft

var jobs: Array[Job] = []
var recipes: Array[Recipe] = Recipe.all()

@onready var interaction: PlayerInteraction = get_parent().get_node("Interaction")


func inventory() -> Inventory:
	return interaction.inventory


func recipe_for(id: StringName) -> Recipe:
	for r in recipes:
		if r.output == id:
			return r
	return null


func can_craft(r: Recipe, count := 1) -> bool:
	return count > 0 and r.max_crafts(inventory()) >= count and jobs.size() < MAX_JOBS


## Queue `count` crafts of `r`. Returns false (and takes nothing) if the materials are missing.
func enqueue(r: Recipe, count := 1) -> bool:
	if not can_craft(r, count):
		return false
	for id in r.cost:
		inventory().remove_item(id, int(r.cost[id]) * count)
	var j := Job.new()
	j.recipe = r
	j.count = count
	jobs.append(j)
	Sfx.play("cloth", -6.0, 0.1)
	queue_changed.emit()
	return true


## Cancel job i and give back the materials of the crafts not yet made.
func cancel(i: int) -> void:
	if i < 0 or i >= jobs.size():
		return
	var j := jobs[i]
	jobs.remove_at(i)
	for id in j.recipe.cost:
		_deliver(id, int(j.recipe.cost[id]) * j.count)
	queue_changed.emit()


## 0..1 progress of the craft at the head of the queue.
func current_progress() -> float:
	if jobs.is_empty():
		return 0.0
	return clampf(jobs[0].progress / jobs[0].recipe.time, 0.0, 1.0)


func time_left() -> float:
	var t := 0.0
	for k in jobs.size():
		var j := jobs[k]
		t += j.recipe.time * j.count - (j.progress if k == 0 else 0.0)
	return t


func _process(delta: float) -> void:
	if jobs.is_empty() or Game.state == Game.State.PAUSED or Game.state == Game.State.DEAD or Game.state == Game.State.RESPAWN:
		return
	var j := jobs[0]
	j.progress += delta
	if j.progress >= j.recipe.time:
		j.progress = 0.0
		j.count -= 1
		_deliver(j.recipe.output, j.recipe.amount)
		crafted.emit(j.recipe.output, j.recipe.amount)
		Sfx.play("pickup_wood", -6.0)
		if j.count <= 0:
			jobs.remove_at(0)
		queue_changed.emit()


func _deliver(id: StringName, qty: int) -> void:
	var got := interaction.give(id, qty)
	if got < qty:
		var pk := ResourcePickup.create(id, qty - got)
		get_tree().current_scene.add_child(pk)
		var p := get_parent() as Node3D
		pk.global_position = p.global_position + p.global_basis * Vector3(0, 1.0, -0.6)
