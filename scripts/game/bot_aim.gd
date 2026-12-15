class_name BotAim
extends RefCounted
## The AI's hand on the mouse. Built the way shipped shooter bots (Quake III, the
## Counter-Strike bot, Unreal Tournament) and studies of human aiming describe it:
##
## 1. Flick: on spotting you it swings onto you in one quick, smooth movement whose
##    duration follows Fitts' law (bigger and finer swings take longer):
##        T = a + b * log2(distance / target_width + 1)
##    It lands a little short (92-97 %), with a miss that grows with the size of the
##    swing, then makes up to 1-2 small corrections after a 60-120 ms pause.
## 2. Track: follows where it *thinks* you are going. It judges your speed from what it
##    saw a moment ago (track_delay_s), so after you switch strafe direction it keeps
##    leading the old way for a beat and misses, like a person does.
## 3. Drift: its aim wanders slowly around the target (re-picked every 0.25-0.8 s,
##    never per-frame jitter). The wander shrinks the longer it stays on you ("focus")
##    and grows when you move fast, when you just reversed, when it moves, or right
##    after it's been hit.
## 4. Recoil: it gets the same kick as you and pulls down a share of it, a little late.
## 5. It only fires when the crosshair is on your body (BotBrain decides that).

var cfg: Dictionary
var rng: RandomNumberGenerator

var mode := ""                      # "" | flick | wait | track
var on_target_t := 0.0              # seconds spent tracking (focus)
var spread_deg := 0.0               # current wander size, for the head-or-chest choice
var _flick_t := 0.0
var _flick_T := 0.0
var _off0 := Vector2.ZERO           # view minus target (yaw, pitch) at the start of a swing, radians
var _off1 := Vector2.ZERO           # ...where the swing ends
var _corrections := 0
var _wait := 0.0
var _wander := Vector2.ZERO
var _wander_goal := Vector2.ZERO
var _wander_t := 0.0
var _prev_want := Vector2.INF
var _recoil_hist: Array = []        # [t, Vector2]
var _t := 0.0
var reversal_t := 99.0              # seconds since the target switched direction
var hit_t := 99.0                   # seconds since we took damage


func _init(c: Dictionary, r: RandomNumberGenerator) -> void:
	cfg = c
	rng = r


func f(key: String, def: float) -> float:
	return float(cfg.get(key, def))


func reset() -> void:
	mode = ""
	on_target_t = 0.0
	_prev_want = Vector2.INF
	_wander = Vector2.ZERO
	_wander_goal = Vector2.ZERO


## A new target to swing onto. view/want: (yaw, pitch) radians. width_rad: the
## target's angular width.
func acquire(view: Vector2, want: Vector2, width_rad: float) -> void:
	on_target_t = 0.0
	_corrections = int(f("corrections", 2))
	_start_flick(_wrap(view - want), width_rad, f("flick_noise", 0.06))


func _start_flick(off: Vector2, width_rad: float, noise: float) -> void:
	var d := off.length()
	# A big swing only has to land near the target (its precision scales with its
	# size, about 8 %); the corrections after it home in.
	var w := maxf(maxf(width_rad, d * 0.08), deg_to_rad(0.3))
	_flick_T = f("fitts_a", 0.1) + f("fitts_b", 0.13) * log(d / w + 1.0) / log(2.0)
	_flick_T *= rng.randf_range(0.9, 1.1)
	_flick_t = 0.0
	_off0 = off
	var undershoot := rng.randf_range(0.92, 0.97)
	var sd := noise * d + deg_to_rad(0.15)
	_off1 = off * (1.0 - undershoot) + Vector2(rng.randfn(0.0, sd), rng.randfn(0.0, sd * 0.6))
	mode = "flick"


## One physics frame of aiming. view: the camera's (yaw, pitch) now, recoil: its kick
## (PlayerCamera.recoil), want: where the crosshair should go (target plus lead), all
## radians. width_rad: the target's angular width. ctx: target_ang_speed (deg/s),
## self_moving (bool). Returns the new (yaw, pitch) for the camera.
func update(delta: float, view: Vector2, recoil: Vector2, want: Vector2, width_rad: float, ctx: Dictionary) -> Vector2:
	_t += delta
	reversal_t += delta
	hit_t += delta
	_recoil_hist.append([_t, recoil])
	while _recoil_hist.size() > 2 and float(_recoil_hist[1][0]) < _t - 0.5:
		_recoil_hist.pop_front()
	# Recoil: pull down a share of the kick it felt recoil_delay_s ago.
	var rc := f("recoil_comp", 0.7) * _recoil_at(_t - f("recoil_delay_s", 0.1))
	var aim_want := want - rc
	if _prev_want == Vector2.INF:
		_prev_want = aim_want
	var ff := _wrap(aim_want - _prev_want) / maxf(delta, 0.001)   # target's angular speed
	_prev_want = aim_want
	if mode == "":
		acquire(view, aim_want, width_rad)
	match mode:
		"flick":
			_flick_t += delta
			var s := clampf(_flick_t / maxf(_flick_T, 0.01), 0.0, 1.0)
			var mj := s * s * s * (10.0 - 15.0 * s + 6.0 * s * s)     # minimum-jerk profile
			var off := _off0.lerp(_off1, mj)
			view = _step_view(view, aim_want + off, delta)
			if s >= 1.0:
				if _off1.length() > width_rad * 0.3 and _corrections > 0:
					_corrections -= 1
					mode = "wait"
					_wait = rng.randf_range(0.06, 0.12)
				else:
					mode = "track"
					_wander = _off1
		"wait":
			# Hand still: the view stays put while it sees where it landed.
			_wait -= delta
			if _wait <= 0.0:
				_start_flick(_wrap(view - aim_want), width_rad, f("flick_noise", 0.06) * 0.5)
		"track":
			on_target_t += delta
			_update_wander(delta, ctx)
			# Follow the target's motion (feed-forward) and close any gap smoothly.
			var goal := aim_want + _wander
			var err := _wrap(view - goal)
			var rate := f("track_rate", 12.0)
			var step := ff * delta - err * clampf(rate * delta, 0.0, 1.0)
			view = _step_view(view, view + step, delta)
	return view


func _update_wander(delta: float, ctx: Dictionary) -> void:
	var s0 := f("spread0_deg", 3.0)
	var smin := f("spread_min_deg", 0.6)
	var spread := maxf(smin, s0 * pow(f("focus_decay", 0.45), on_target_t))
	var mult := 1.0
	mult += clampf(float(ctx.get("target_ang_speed", 0.0)) / 30.0, 0.0, 1.0) * 0.8
	if bool(ctx.get("self_moving", false)):
		mult += 0.3
	if hit_t < 0.35:
		mult += 0.6
	if reversal_t < 0.3:
		mult += 0.5
	spread_deg = spread * mult
	_wander_t -= delta
	if _wander_t <= 0.0:
		_wander_t = rng.randf_range(0.25, 0.8)
		var sd := deg_to_rad(spread_deg) * 0.6
		_wander_goal = Vector2(rng.randfn(0.0, sd), rng.randfn(0.0, sd * 0.6))
	_wander = _wander.lerp(_wander_goal, clampf(delta * 3.0, 0.0, 1.0))


## Move the view toward goal, no faster than a hand can turn a mouse.
func _step_view(view: Vector2, goal: Vector2, delta: float) -> Vector2:
	var d := _wrap(goal - view)
	var cap := deg_to_rad(f("turn_deg_s", 600.0)) * delta
	if d.length() > cap:
		d = d.normalized() * cap
	return Vector2(wrapf(view.x + d.x, -PI, PI), clampf(view.y + d.y, deg_to_rad(-70.0), deg_to_rad(60.0)))


func _recoil_at(t: float) -> Vector2:
	var r := Vector2.ZERO
	for e in _recoil_hist:
		if float(e[0]) <= t:
			r = e[1]
		else:
			break
	return r


## The target switched strafe direction: aim gets worse for a moment and focus drops.
func on_reversal() -> void:
	reversal_t = 0.0
	on_target_t *= 0.5


func on_hit() -> void:
	hit_t = 0.0


static func _wrap(v: Vector2) -> Vector2:
	return Vector2(wrapf(v.x, -PI, PI), v.y)


## (yaw, pitch) in radians for a direction, matching PlayerCamera.
static func angles(dir: Vector3) -> Vector2:
	dir = dir.normalized()
	return Vector2(atan2(-dir.x, -dir.z), asin(clampf(dir.y, -1.0, 1.0)))
