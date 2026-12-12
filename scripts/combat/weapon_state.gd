class_name WeaponState
extends RefCounted
## One gun in a player's hands: magazine, reserve, fire timing, reload, bloom and
## the recoil pattern. Pure logic (no nodes) so it is unit-testable.
##
## Recoil (measured on the PDW90): a FIXED pattern. Vertical kick eases from
## vertical_deg on the first shot to vertical_end_deg by the end of the mag;
## horizontal is a small steady drift plus a repeatable wobble.

var stats: Dictionary
var mag := 0
var reserve := 0
var infinite_reserve := false

var reload_left := 0.0
var reload_total := 0.0
var draw_left := 0.0
var bloom := 0.0                 # 0..1
var shots_in_spray := 0
var _cooldown := 0.0
var _since_shot := 99.0
var _auto_reload_wait := -1.0
var _trigger_was_down := false


func setup(weapon_stats: Dictionary, spare_mags: int, infinite := false) -> void:
	stats = weapon_stats
	mag = int(stats.mag)
	reserve = int(stats.mag) * spare_mags
	infinite_reserve = infinite
	reload_left = 0.0
	draw_left = 0.0
	bloom = 0.0
	shots_in_spray = 0
	_cooldown = 0.0


func is_reloading() -> bool:
	return reload_left > 0.0


func reload_progress() -> float:
	return 1.0 - reload_left / reload_total if reload_total > 0.0 and is_reloading() else 0.0


func on_draw() -> void:
	draw_left = float(stats.get("draw_time", 0.35))
	cancel_reload()


func cancel_reload() -> void:
	reload_left = 0.0
	_auto_reload_wait = -1.0


func start_reload() -> bool:
	if is_reloading() or mag >= int(stats.mag) or (reserve <= 0 and not infinite_reserve):
		return false
	# Assumption: "fast reload" is reloading with rounds still in the mag.
	reload_total = float(stats.get("fast_reload_time", stats.reload_time)) if mag > 0 else float(stats.reload_time)
	reload_left = reload_total
	return true


## Call every physics frame. trigger_down: fire button held this frame.
## Returns the number of shots fired this frame (usually 0 or 1).
func tick(delta: float, trigger_down: bool) -> int:
	# Keep the remainder between shots so the fire rate is exact at any frame rate
	# (857 rpm = 70 ms, which isn't a whole number of 60 fps frames). Can't bank shots while idle.
	_cooldown -= delta
	if not trigger_down:
		_cooldown = maxf(_cooldown, 0.0)
	draw_left = maxf(0.0, draw_left - delta)
	_since_shot += delta
	bloom = maxf(0.0, bloom - float(stats.get("bloom_recovery_per_s", 1.5)) * delta)
	if _since_shot > 0.35:
		shots_in_spray = 0

	if is_reloading():
		reload_left -= delta
		if reload_left <= 0.0:
			_finish_reload()
		_trigger_was_down = trigger_down
		return 0

	if mag <= 0 and _auto_reload_wait < 0.0 and bool(stats.get("auto_reload_on_empty", true)):
		_auto_reload_wait = float(stats.get("auto_reload_delay_s", 0.2))
	if _auto_reload_wait >= 0.0:
		_auto_reload_wait -= delta
		if _auto_reload_wait < 0.0:
			start_reload()

	var semi := str(stats.get("fire_mode", "auto")) == "semi"
	var wants := trigger_down and (not semi or not _trigger_was_down)
	_trigger_was_down = trigger_down
	var fired := 0
	while wants and _cooldown <= 0.0 and draw_left <= 0.0 and mag > 0:
		mag -= 1
		_cooldown += Ballistics.shot_interval(stats)
		_since_shot = 0.0
		shots_in_spray += 1
		bloom = minf(1.0, bloom + float(stats.get("bloom_per_shot", 0.2)))
		fired += 1
		if semi:
			break
	return fired


func _finish_reload() -> void:
	reload_left = 0.0
	var need := int(stats.mag) - mag
	var take := need if infinite_reserve else mini(need, reserve)
	mag += take
	if not infinite_reserve:
		reserve -= take


## Camera kick for the shot just fired, in degrees: Vector2(yaw, pitch_up).
func recoil_kick() -> Vector2:
	var r: Dictionary = stats.get("recoil", {})
	var n := maxi(1, shots_in_spray)
	var frac := clampf(float(n - 1) / maxf(1.0, float(stats.mag) - 1.0), 0.0, 1.0)
	var v := lerpf(float(r.get("vertical_deg", 0.5)), float(r.get("vertical_end_deg", r.get("vertical_deg", 0.5))), frac)
	var h := float(r.get("horizontal_deg", 0.0)) + float(r.get("horizontal_jitter_deg", 0.05)) * _wobble(n)
	return Vector2(h, v)


## Repeatable pseudo-random -1..1 per shot index (the "fixed pattern").
static func _wobble(i: int) -> float:
	var x := sin(float(i) * 12.9898) * 43758.5453
	return (x - floor(x)) * 2.0 - 1.0
