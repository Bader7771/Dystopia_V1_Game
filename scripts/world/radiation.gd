class_name Radiation
extends Node
## Radiation in the exclusion zone. Server authoritative: the server measures every player in the "players" group
## against the zones the ExclusionZone registered, reduces it by the worn clothing's rad_protection, and
## accumulates the result into PlayerStats.radiation (synced to the owning peer for its HUD).
##
## Balance (all per second):
##   a zone gives 1.5 (edge), 3 (contaminated) or 5 (hot) rad at its centre, fading out over its outer 35 %;
##   exposure accumulates up to 100 and decays at 1.6 rad/s outside every zone (2.5 when below the threshold);
##   above 30 rad the body takes damage, from 0 up to 1.5 hp/s at 100 rad. A naked player standing in the hottest
##   spot reaches 100 rad in ~20 s and still has more than a minute to walk out; the full suit (95 %) makes the
##   same spot take ~2 minutes just to reach the threshold. Radiation never deals damage in one go.

const MAX_DOSE := 100.0
const THRESHOLD := 30.0
const MAX_DAMAGE := 1.5          ## hp/s at MAX_DOSE
const DECAY := 1.6
const DECAY_LOW := 2.5
const MAX_PROTECTION := 0.95
const TICK := 0.25
const LEVELS := {"edge": 1.5, "contaminated": 3.0, "hot": 5.0}

## {center: Vector3 (y ignored), radius: float, rate: float, name: String}
var zones: Array[Dictionary] = []
var ticks := 0                   ## server ticks run so far (tests wait on it instead of on wall time)
var _t := 0.0


func add_zone(center: Vector3, radius: float, level: String, zone_name := "") -> void:
	zones.append({"center": center, "radius": radius, "rate": LEVELS[level], "name": zone_name})


## Raw rad/s at a world position (the strongest zone counts; zones do not stack).
func rate_at(p: Vector3) -> float:
	var best := 0.0
	for z: Dictionary in zones:
		var d := Vector2(p.x - z.center.x, p.z - z.center.z).length()
		var r: float = z.radius
		if d < r:
			best = maxf(best, z.rate * (1.0 - smoothstep(r * 0.65, r, d)))
	return best


## Share of radiation kept out by the worn pieces (0 .. MAX_PROTECTION).
static func protection(equipped: Array) -> float:
	var p := 0.0
	for id in equipped:
		var it := Items.get_item(id)
		if it:
			p += it.rad_protection
	return minf(p, MAX_PROTECTION)


## Health lost per second at this dose.
static func damage_rate(dose: float) -> float:
	return 0.0 if dose <= THRESHOLD else MAX_DAMAGE * (dose - THRESHOLD) / (MAX_DOSE - THRESHOLD)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	_t += delta
	if _t < TICK:
		return
	var dt := _t
	_t = 0.0
	ticks += 1
	for n in get_tree().get_nodes_in_group("players"):
		var pc := n as PlayerController
		if pc == null:
			continue
		var stats := pc.get_node_or_null("Stats") as PlayerStats
		var inter := pc.get_node_or_null("Interaction") as PlayerInteraction
		if stats == null or stats.dead:
			continue
		var prot := protection(inter.inventory.equipped()) if inter else 0.0
		step(stats, rate_at(pc.global_position), prot, dt)


## One server step for one player (also used directly by the autotest).
static func step(stats: PlayerStats, raw: float, prot: float, dt: float) -> void:
	var rate := raw * (1.0 - prot)
	var dose := stats.radiation
	if rate > 0.0:
		dose += rate * dt
	else:
		dose -= (DECAY if dose > THRESHOLD else DECAY_LOW) * dt
	dose = clampf(dose, 0.0, MAX_DOSE)
	stats.set_radiation(dose, rate, prot, raw > 0.0)
	var hurt := damage_rate(dose) * dt
	if hurt > 0.0:
		stats.radiation_damage(hurt)
