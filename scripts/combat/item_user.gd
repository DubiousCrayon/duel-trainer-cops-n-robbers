class_name ItemUser
extends RefCounted
## Using healing items and steel plates: use time, cancel rules, per-item cooldowns,
## and heal-over-time from injectors. Call tick() every physics frame.

signal use_started(item_id: String, duration: float)
signal use_finished(item_id: String)
signal use_cancelled(item_id: String, reason: String)

var health: HealthState
var items: Dictionary = {}           # consumables.json "items"
var counts: Dictionary = {}          # item_id -> how many you carry
var cooldowns: Dictionary = {}       # item_id -> seconds left
var active_id := ""
var active_left := 0.0
var _hots: Array = []                # [{"per_s": float, "left": float}]


func setup(health_state: HealthState, item_table: Dictionary, carried: Dictionary) -> void:
	health = health_state
	items = item_table
	counts = carried.duplicate()
	cooldowns.clear()
	_hots.clear()
	active_id = ""
	active_left = 0.0


func is_using() -> bool:
	return active_id != ""


## "" if the item can be started now, otherwise a reason to show the player.
func block_reason(id: String, moving: bool, in_vehicle: bool) -> String:
	if not items.has(id):
		return "Unknown item"
	if int(counts.get(id, 0)) <= 0:
		return "None left"
	if is_using():
		return "Busy"
	if float(cooldowns.get(id, 0.0)) > 0.0:
		return "Cooldown"
	var it: Dictionary = items[id]
	if in_vehicle and not bool(it.get("usable_in_vehicle", true)):
		return "Not in a car"
	if moving and not in_vehicle and bool(it.get("cancel_on_move", false)):
		return "Stand still"
	if it.kind == "plate":
		return health.plate_block_reason()
	if health.hp >= health.max_hp:
		return "Health is full"
	return ""


func start(id: String, moving: bool, in_vehicle: bool) -> bool:
	if block_reason(id, moving, in_vehicle) != "":
		return false
	active_id = id
	active_left = float(items[id].use_time)
	use_started.emit(id, active_left)
	return true


func cancel(reason := "cancelled") -> void:
	if not is_using():
		return
	var id := active_id
	active_id = ""
	active_left = 0.0
	use_cancelled.emit(id, reason)


## moving/jumped: what the player did this frame. In a car, "moving" is ignored
## (you can heal while driving).
func tick(delta: float, moving: bool, jumped: bool, in_vehicle: bool) -> void:
	for id in cooldowns.keys():
		cooldowns[id] = maxf(0.0, float(cooldowns[id]) - delta)
	for h in _hots:
		var dt := minf(delta, float(h.left))
		health.heal(float(h.per_s) * dt)
		h.left = float(h.left) - dt
	_hots = _hots.filter(func(h): return float(h.left) > 0.0)

	if not is_using():
		return
	var it: Dictionary = items[active_id]
	if not in_vehicle:
		if moving and bool(it.get("cancel_on_move", false)):
			cancel("moved")
			return
		if jumped and bool(it.get("cancel_on_jump", false)):
			cancel("jumped")
			return
	active_left -= delta
	if active_left <= 0.0:
		_finish()


func _finish() -> void:
	var id := active_id
	var it: Dictionary = items[id]
	active_id = ""
	active_left = 0.0
	match str(it.kind):
		"heal":
			health.heal(float(it.heal))
		"hot":
			_hots.append({"per_s": float(it.heal_per_s), "left": float(it.duration)})
		"plate":
			health.restore_plate(int(it.segments))
	counts[id] = int(counts.get(id, 0)) - 1
	cooldowns[id] = float(it.get("cooldown", 0.0))
	use_finished.emit(id)
