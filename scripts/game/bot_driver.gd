class_name BotDriver
extends RefCounted
## The AI's driving, at every difficulty. It presses the same keys you do in a car:
## W/S (throttle), A/D (steer), space (handbrake) and holds E to get out. Every level
## drives the same cars with the same physics; the "driving" block in data/bots.json
## sets how well (see docs/AI.md, "Driving"):
##
## - Eyes: it sees where you were `perceive_s` ago and judges your movement from a
##   smoothed velocity (`vel_smooth_s`), so a quick juke doesn't fool it but takes it a
##   moment to notice. It trusts that movement only `lead_cap_s` ahead.
## - Hands: its steering follows its intent `steer_lag_s` late with a little wander
##   (`noise_deg`), and it sometimes fumbles a pass (`mistake`: too fast or off line).
## - Aim (ramming you on foot): it works out when it can reach you (time to swing
##   round plus time to drive there), then at that moment how far you could sidestep
##   either way (walls, cars and pumps block a side). Better drivers aim at the middle
##   of that escape gap, lean toward the way you're already moving, slow to a speed at
##   which the car can still follow a dodge (`ram_kmh`) and keep correcting until
##   `commit_s` before impact. Worse drivers aim at you, come in too fast and lock
##   their line early, so a late sidestep beats them.
## - Ramming your car: aims where your car will be (proportional navigation near the
##   end, the missile-guidance law that holds a collision course), full throttle,
##   aiming a little behind your middle so a miss goes behind you.
## - Path: follows the navmesh, looking further ahead the faster it goes, slowing for
##   corners, and picks a clear heading among 16 rays (context steering), so it goes
##   round palms, pumps and rails.
## - After a miss: drives on and loops round (easy), handbrake U-turn (hard), or
##   reverses straight back at you when you're right behind (expert).
## - Getting out: after a hit, after `ram_tries` missed passes, when shot up behind the
##   wheel, when it can't get anywhere, or (easy/normal, `bail_when_watched`) once
##   you're watching it inside 40 m. It swings the car so its door is on the far side
##   from you, slows below the speed where getting out hurts, pops smoke if it has
##   some, and gets out behind the car.
## - Unsticks itself by reversing with the wheel turned the other way.
## - Back on foot, if you get far away it walks back to its car and chases again.

const RAM_RANGE_M := 45.0
const BAIL_KMH_MARGIN := 10.0     # get out this far under the no-damage speed
const SPOTTED_M := 40.0          # you're facing the car this close: stop and fight on foot
const HURT_BAIL := 30.0          # health+armour lost behind the wheel: get out and fight
const MAX_DRIVE_S := 45.0
const STAND_OFF_M := 22.0         # their car: stop this far away and get out
const REENTER_DIST_M := 55.0      # on foot: they're this far, so take the car again
const CAR_NEAR_M := 22.0          # ...if our car is this close
const SLOTS := 16                 # avoidance headings across +-112 degrees
const SLOT_SPAN := deg_to_rad(112.0)
const PERSON_REACT_S := 0.2       # how long it expects you to take to start a dodge

var brain: BotBrain
var state := ""                    # for debug prints
var ram_test := false              # dev: never get out, just keep ramming (--bot-ram-test)

var _path := PackedVector3Array()
var _path_i := 0
var _repath_t := 0.0
var _bail := false
var _passes := 0
var _closing := false
var _drive_t := 0.0
var _stuck_t := 0.0
var _reverse_t := 0.0
var _reverse_steer := 0.0
var _hit_seen := false
var _heal_cd := 0.0
var _unsticks := 0
var _best_dist := INF
var _no_progress_t := 0.0
var _ehp_start := -1.0
var _car_hits := 0
var _hit_cd := 0.0
var _prev_kmh := 0.0
var _turn_t := 0.0
var _smoked := false
# perception of the target
var _hist: Array = []              # [t, pos2, vel2]
var _sv := Vector2.ZERO            # smoothed velocity (intent)
var _sv_init := false
var _lat_sign := 0.0               # which way you were last moving across our path
var _flip_t := 0.0                 # lift off the throttle after you change direction
# hands
var _steer_out := 0.0
var _seed := 0.0
var _hb_t := 0.0                   # handbrake pulse left
# a ram attempt
var _attempt := false
var _locked := false
var _lock_steer := 0.0
var _mistake_deg := 0.0
var _mistake_kmh := 0.0
var _recover := ""
var _recover_t := 0.0
var _recover_turning := false
var _recover_min := 0.0
var _extend_to := 0.0
var _scanned := false
var _planning := false
var _plan_cd := 0.0
var _plan_ctl := Vector2(0, 1)          # steer, throttle
# avoidance
var _danger := PackedFloat32Array()
var _raw_hit := PackedFloat32Array()  # metres to the first hit along each heading (INF clear)
var _danger_t := 0.0
var _crash_dir := Vector2.ZERO
var _crash_t := 0.0
var _dc: Dictionary = {}
var _debug := false
var _overrides := {}
var _dbg_t := 0.0
var _dbg_err := 0.0
var _dbg_want := 0.0


func _init(b: BotBrain) -> void:
	brain = b
	_danger.resize(SLOTS)
	_raw_hit.resize(SLOTS)
	_raw_hit.fill(INF)
	ram_test = "--bot-ram-test" in OS.get_cmdline_user_args()
	_debug = "--drive-debug" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--drive-set="):        # test: override driving settings, k:v,k:v
			for kv in a.trim_prefix("--drive-set=").split(","):
				var p := kv.split(":")
				_overrides[p[0]] = str_to_var(p[1]) if str_to_var(p[1]) != null else p[1]


## A new time behind the wheel.
func reset() -> void:
	_bail = false
	_passes = 0
	_closing = false
	_drive_t = 0.0
	_stuck_t = 0.0
	_reverse_t = 0.0
	_unsticks = 0
	_best_dist = INF
	_no_progress_t = 0.0
	_path = PackedVector3Array()
	_hit_seen = false
	_ehp_start = brain.my_ehp()
	_car_hits = 0
	_hit_cd = 0.0
	_prev_kmh = 0.0
	_turn_t = 0.0
	_smoked = false
	_hist.clear()
	_sv_init = false
	_steer_out = 0.0
	_seed = brain.rng.randf() * 100.0
	_hb_t = 0.0
	_attempt = false
	_locked = false
	_recover = ""
	_recover_t = 0.0
	_flip_t = 0.0
	_lat_sign = 0.0
	_mistake_deg = 0.0
	_mistake_kmh = 0.0
	_danger.fill(0.0)
	_raw_hit.fill(INF)
	_crash_t = 0.0


func _f(key: String, def: float) -> float:
	return float(_dc.get(key, def))


func _b(key: String, def: bool) -> bool:
	return bool(_dc.get(key, def))


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func drive(delta: float, opp: Player) -> void:
	_dc = brain._cfg.get("driving", {})
	if not _overrides.is_empty():
		_dc = _dc.duplicate()
		_dc.merge(_overrides, true)
	var p := brain.player
	var c := p.car
	if _debug:
		_dbg_t -= delta
		if _dbg_t <= 0.0:
			_dbg_t = 0.2
			print("DRV t %.2f %s me %s opp %s v %.1f want %.1f err %.0f move %s hb %s" % [brain._t, state,
				_flat(c.global_position).snappedf(0.1), _flat(opp.global_position).snappedf(0.1), c.linear_velocity.length(),
				_dbg_want, _dbg_err, brain.move.snappedf(0.01), _hb_t > 0.0])
	_drive_t += delta
	var pos := c.global_position
	var fwd := -c.global_transform.basis.z
	var vel := Vector3(c.linear_velocity.x, 0, c.linear_velocity.z)
	var kmh := c.speed_kmh()
	var dist := pos.distance_to(opp.global_position)
	var their_car := brain.car_of(opp.peer_id) if opp.in_vehicle else null
	var their_kmh := their_car.speed_kmh() if their_car else 0.0
	_watch(opp, their_car)
	# Landed a hit on their car: close to it and we just lost a lot of speed.
	_hit_cd -= delta
	if their_car and _hit_cd <= 0.0 and dist < their_car.shape.length * 0.5 + their_car.shape.width * 0.5 + 0.8 \
			and _prev_kmh > 18.0 and kmh < _prev_kmh - 10.0:
		_car_hits += 1
		_hit_cd = 1.5
	_prev_kmh = kmh
	# Heal on the move if hurt (allowed in cars).
	_heal_cd -= delta
	if brain.wants_heal() and not p.items_busy() and _heal_cd <= 0.0:
		_heal_cd = 1.0
		brain.tap("slot_heal")

	# Getting no closer (blocked in, or they keep dodging)?
	if dist < _best_dist - 2.0:
		_best_dist = dist
		_no_progress_t = 0.0
	else:
		_no_progress_t += delta
	if opp.knocked and dist < 30.0:
		_hit_seen = true
	_decide_bail(opp, dist, kmh, their_car, their_kmh)
	if _bail:
		_brake_and_exit(delta, c, fwd, vel, kmh, opp)
		return
	_hb_t -= delta

	# Unstick: pressing on but not moving.
	if _reverse_t > 0.0:
		_reverse_t -= delta
		brain.move = Vector2(_reverse_steer, 1.0)
		state = "unstick"
		return
	if kmh < 4.0 and _drive_t > 1.0 and _recover != "reverse":
		_stuck_t += delta
		if _stuck_t > 0.7 or (_stuck_t > 0.25 and _scanned and _blocked_ahead() < 3.0):
			# Back off with the wheel turned away from where we want to go, so the nose
			# swings toward it; longer each time we get stuck again soon after.
			_stuck_t = 0.0
			_unsticks += 1
			_reverse_t = minf(2.4, 1.0 + 0.5 * _unsticks)
			var want := _angle_to(c, _path_point(0.0, pos, brain.goal_guess()))
			_reverse_steer = -signf(want) if absf(want) > 0.1 else (1.0 if _unsticks % 2 == 0 else -1.0)
			_crash_dir = _flat(fwd)
			_crash_t = 5.0
			_path = PackedVector3Array()
			return
	else:
		_stuck_t = 0.0
		if kmh > 15.0:
			_unsticks = 0
	_crash_t -= delta
	_scanned = false

	# What to do: ram their car, ram them on foot, or drive the route toward them.
	var me := _flat(pos)
	var my_fwd := _flat(fwd).normalized()
	var speed := vel.length()
	var cp := c.model_params()
	var aim := Vector2.INF
	var v_want := float(cp.vmax)
	var mode := "chase"
	var tgt := _target(delta)                     # where it thinks you are now (+ velocity)
	var seen_at := Vector3.INF
	if tgt.size() > 0:
		seen_at = Vector3((tgt[0] as Vector2).x, pos.y, (tgt[0] as Vector2).y)
	var exclude: Array[RID] = [c.get_rid()]
	if their_car and tgt.size() > 0 and dist < RAM_RANGE_M * 1.5 and _clear_run(pos, seen_at, their_car):
		mode = "ram car"
		_attempt = false
		_locked = false
		exclude.append(their_car.get_rid())
		var r := _ram_car(cp, me, my_fwd, speed, tgt)
		aim = Vector2(r.x, r.y)
		v_want = r.z
		state = "ram car (%d hits)" % _car_hits
	elif not opp.in_vehicle and not opp.dead and dist < RAM_RANGE_M and tgt.size() > 0 \
			and _clear_run(pos, seen_at, null) and _wants_ram_person(opp, pos, tgt):
		mode = "ram"
		var r := _ram_person(c, cp, me, my_fwd, speed, tgt)
		aim = Vector2(r.x, r.y)
		v_want = r.z
	else:
		_attempt = false
		_locked = false
		_closing = false
		var goal := brain.goal_guess()
		var pp := _path_point(delta, pos, goal, speed)
		aim = _flat(pp)
		v_want = _route_speed(cp, c)
		state = "chase"
	if not _attempt:
		_mistake_deg = 0.0
		_mistake_kmh = 0.0
	_flip_t -= delta

	# Count passes: we were closing in, now they're behind us and close.
	var to_t := (seen_at if seen_at != Vector3.INF else opp.global_position) - pos
	to_t.y = 0.0
	var ahead := to_t.dot(fwd) > 0.0
	if mode == "ram" and ahead and dist < 15.0:
		_closing = true
	elif _closing and not ahead:
		_closing = false
		_passes += 1
		_attempt = false
		_locked = false
		if not opp.knocked:
			_start_recovery(c, to_t, speed, dist)
	if _recover != "" and _recovery(delta, c, to_t, speed, dist, opp):
		return

	# They're inside our turning circle: we can't turn onto them from here. Open up
	# room (or back into them, or handbrake round) first.
	if mode != "chase" and _recover == "" and dist < 16.0:
		var rr := maxf(float(cp.min_radius), speed / float(cp.max_yaw))
		var la := c.global_transform.affine_inverse() * Vector3(aim.x, pos.y, aim.y)
		var reach_h := c.shape.width * 0.5 + 0.35       # a near miss still knocks you down
		if Vector2(absf(la.x) - rr, la.z).length() < rr - reach_h and absf(atan2(la.x, -la.z)) > deg_to_rad(25.0):
			_start_recovery(c, to_t, speed, dist)
			if _recovery(delta, c, to_t, speed, dist, opp):
				return

	# Steer: avoid what's in the way, then line up with a damped controller.
	var err := DriveMath.angle_right(my_fwd, aim - me)
	if mode != "ram" or dist > 14.0:
		err = _avoid(c, me, my_fwd, err, speed, exclude)
		# Something solid dead ahead: slow to what we can stop from before it.
		_scanned = true
		var block := _blocked_ahead()
		if block < INF:
			# (still rolling enough to steer away from it)
			v_want = minf(v_want, maxf(3.5, sqrt(2.0 * float(cp.brake) * 0.8 * maxf(0.0, block - 2.5)) + 1.0))
	err += deg_to_rad(_f("noise_deg", 1.0)) * DriveMath.wobble(brain._t * 1.1, _seed) + deg_to_rad(_mistake_deg if mode == "ram" else 0.0)
	var yaw_right := -c.angular_velocity.y
	var steer := DriveMath.steer_for(err, yaw_right, speed, cp, _f("steer_k", 3.0), 0.2)
	if mode == "ram car" and dist < 30.0 and absf(err) < deg_to_rad(55.0):
		steer = _pn_blend(cp, me, speed, vel, tgt, steer, err)
	if _locked:
		steer = lerpf(_lock_steer, steer, _f("late_gain", 1.0))
	# Speed: brake for what's ahead, lift when the turn is too sharp to make at speed.
	var throttle := 1.0
	if speed > v_want + 0.5:
		throttle = -1.0 if speed > v_want + 2.5 else 0.0
	elif speed > v_want - 1.5:
		throttle = 0.35
	var hb_deg := _f("handbrake_deg", 80.0)
	var brake_turn := deg_to_rad(_f("brake_turn_deg", 45.0))
	if absf(err) > brake_turn and speed > 14.0 and _hb_t <= 0.0:
		throttle = minf(throttle, -1.0 if speed > 22.0 else 0.2)
	if hb_deg < 180.0 and absf(err) > deg_to_rad(hb_deg) and speed > 8.0 and speed < 28.0 and _hb_t <= -0.5:
		_hb_t = clampf(absf(err) / PI * 0.8, 0.25, 0.6)     # pulse the handbrake into it
	if _flip_t > 0.0 and mode == "ram":
		throttle = minf(throttle, 0.2)
	# Close in, the planner (Expert) has already tried the controls out: use its pick.
	if mode == "ram" and _planning:
		steer = _plan_ctl.x
		throttle = _plan_ctl.y
		_hb_t = minf(_hb_t, 0.0)
	else:
		_planning = false
	# Its hands: the wheel follows a beat late.
	var lag := _f("steer_lag_s", 0.05)
	_steer_out = steer if lag <= 0.0 else _steer_out + (steer - _steer_out) * minf(1.0, delta / lag)
	var hb := _hb_t > 0.0
	if hb:
		_steer_out = signf(err) if absf(err) > 0.2 else _steer_out
		throttle = 0.4
	brain.move = Vector2(clampf(_steer_out, -1.0, 1.0), -throttle)
	if hb:
		brain.hold("jump")
	_dbg_err = rad_to_deg(err)
	_dbg_want = v_want


# ---------------------------------------------------------------- perception

## Every frame: what its eyes take in about you (or your car), only while it has a clear
## line to you. Read back `perceive_s` later.
func _watch(opp: Player, their_car: Car) -> void:
	if not brain._raw:
		return
	var now := brain._t
	if not _hist.is_empty() and now - float(_hist[-1][0]) > 0.3:
		_hist.clear()                    # lost you for a while: start afresh
		_sv_init = false
	var pos := _flat(their_car.global_position if their_car else opp.global_position)
	var v := _flat(their_car.linear_velocity if their_car else opp.velocity)
	_hist.append([now, pos, v])
	while _hist.size() > 2 and float(_hist[1][0]) < now - 1.5:
		_hist.pop_front()


## Where it thinks you are now: [pos, smoothed velocity, raw (delayed) velocity],
## from what it saw `perceive_s` ago carried forward. Empty if it hasn't seen you
## (or not for long enough to have taken it in, or not for over a second).
func _target(delta: float) -> Array:
	var delay := _f("perceive_s", 0.18)
	var want := brain._t - delay
	if _hist.is_empty() or float(_hist[0][0]) > want or float(_hist[-1][0]) < want - 1.0:
		return []
	var s: Array = _hist[0]
	for h: Array in _hist:
		if float(h[0]) <= want:
			s = h
		else:
			break
	var raw_v: Vector2 = s[2]
	var tau := _f("vel_smooth_s", 0.2)
	if not _sv_init:
		_sv = raw_v
		_sv_init = true
	else:
		_sv = _sv.lerp(raw_v, minf(1.0, delta / maxf(tau, 0.01)))
	var age := clampf(brain._t - float(s[0]), 0.0, delay + 0.2)
	var now_pos: Vector2 = (s[1] as Vector2) + _sv * age
	return [now_pos, _sv, raw_v]


# ---------------------------------------------------------------- ramming

## Is a run at you on foot worth it? Better drivers ram whenever the odds are fair;
## worse ones only when you're not watching, standing still or right there.
func _wants_ram_person(opp: Player, car_pos: Vector3, tgt: Array) -> bool:
	if opp.knocked:
		return true
	if _attempt:
		return true                     # already committed to this pass
	var still := (tgt[1] as Vector2).length() < 1.5
	if _b("ram_when_watched", true):
		return true
	return still or not _watching_us(opp, car_pos) or car_pos.distance_to(opp.global_position) < 12.0


## Run at you on foot. Returns Vector3(aim.x, aim.z, speed wanted m/s).
func _ram_person(c: Car, cp: Dictionary, me: Vector2, my_fwd: Vector2, speed: float, tgt: Array) -> Vector3:
	var tp: Vector2 = tgt[0]
	var sv: Vector2 = tgt[1]
	var rv: Vector2 = tgt[2]
	var ram_v := _f("ram_kmh", 40.0) / CarModel.KMH
	if not _attempt:
		_attempt = true
		_locked = false
		# A fumbled pass: comes in too hot or a little off line.
		_mistake_deg = 0.0
		_mistake_kmh = 0.0
		if brain.rng.randf() < _f("mistake", 0.02):
			if brain.rng.randf() < 0.5:
				_mistake_deg = brain.rng.randf_range(4.0, 8.0) * (1.0 if brain.rng.randf() < 0.5 else -1.0)
			else:
				_mistake_kmh = brain.rng.randf_range(15.0, 30.0)
	ram_v += _mistake_kmh / CarModel.KMH
	var turn := DriveMath.turn_reach(cp, maxf(speed, 9.0)) * 0.85
	var lead := _f("lead_cap_s", 1.2)
	var icpt := DriveMath.intercept(me, my_fwd, speed, maxf(ram_v, speed), turn, tp, sv, lead)
	var t_go := icpt.x
	var aim := Vector2(icpt.y, icpt.z)
	# Watch for you changing direction across our path: lift off for a moment.
	var across := Vector2(-my_fwd.y, my_fwd.x)
	var lat := rv.dot(across)
	if absf(lat) > 2.0:
		var sgn := signf(lat)
		if _lat_sign != 0.0 and sgn != _lat_sign and t_go < 1.5 and _b("lift_on_flip", false):
			_flip_t = 0.3
		_lat_sign = sgn
	var phase := "far"
	var d_now := me.distance_to(tp)
	if _b("minimax", false) and t_go < 2.5:
		# Where could you get to by the time we arrive? Aim at the middle of that gap,
		# leaning the way you're already going and toward the open side.
		var dir := (aim - me).normalized()
		var side := Vector2(-dir.y, dir.x)
		var reach := DriveMath.dodge_reach(t_go, PERSON_REACT_S)
		var l_pos := _clip_reach(aim, side, reach)
		var l_neg := _clip_reach(aim, -side, reach)
		var h := c.shape.width * 0.5 + 0.35
		var lean := 0.5 * clampf(sv.dot(side) / 3.0, -1.0, 1.0) + 0.3 * signf(l_pos - l_neg) * minf(1.0, absf(l_pos - l_neg) / 2.0)
		# Never so far off that you'd be missed by just standing still.
		var mid := clampf((l_pos - l_neg) * 0.5 + lean * 0.3 * h, -0.8 * h, 0.8 * h)
		aim += side * mid
		phase = "gap"
	if t_go < _f("neutral_s", 0.7):
		# Close: follow what you actually do (the raw movement it saw).
		aim = tp + rv * minf(t_go, lead)
		phase = "track"
	# Once planning, keep at it even if your dodge pushes the impact time out a little.
	var plan_t := _f("plan_t", 1.3)
	var was := _planning
	_planning = false
	if _b("planner", false) and d_now < 25.0 and (t_go < plan_t or (was and t_go < plan_t + _f("plan_hold", 0.9))):
		_planning = was
		_plan_ram(c, cp, me, my_fwd, tp, rv)
		_planning = true
		phase = "plan"
	if t_go < _f("commit_s", 0.2):
		if not _locked:
			_locked = true
			_lock_steer = _steer_out
		phase = "commit"
	else:
		_locked = false
	# Speed: fast while far, down to the ramming speed by the time we're close.
	var d := me.distance_to(tp)
	var v := float(cp.vmax)
	var room := maxf(0.0, d - 6.0)
	if DriveMath.brake_distance(speed, ram_v, float(cp.brake) * 0.8, 0.15) >= room or d < 18.0:
		v = ram_v
	# ...and slow enough to make the turn onto the aim point at all.
	if _b("plan_turns", true):
		var la := c.global_transform.affine_inverse() * Vector3(aim.x, c.global_position.y, aim.y)
		if la.z < 0.0 or absf(la.x) > 0.5:
			var need_r := (la.x * la.x + la.z * la.z) / (2.0 * maxf(absf(la.x), 0.01))
			v = minf(v, maxf(6.0, need_r * float(cp.max_yaw) * 0.9))
	state = "ram %s t%.1f" % [phase, t_go]
	return Vector3(aim.x, aim.y, v)


## Try the controls out for the next 1.2 s against where you could go (DriveMath.plan_ram),
## up to every frame (plan_hz), sticking with its last pick unless another is plan_stick better.
func _plan_ram(c: Car, cp: Dictionary, me: Vector2, my_fwd: Vector2, tp: Vector2, rv: Vector2) -> void:
	_plan_cd -= brain.get_physics_process_delta_time()
	if _plan_cd > 0.0 and _planning:
		return
	_plan_cd = 1.0 / _f("plan_hz", 60.0)
	const DT := 0.05
	const STEPS := 24
	var vel := _flat(c.linear_velocity)
	var dir := vel.normalized() if vel.length() > 2.0 else my_fwd
	var side := Vector2(-dir.y, dir.x)
	var v0 := rv.limit_length(6.5)
	var paths: Array = []
	var w := PackedFloat32Array()
	var minimax := true
	if absf(v0.dot(side)) > 2.0:
		# You've picked a way to go: expect you to keep going (maybe a late fake back).
		var go := v0.normalized() * 6.13
		paths.append(DriveMath.person_path(tp, v0, go, 0.0, DT, STEPS, _clip_reach(tp, go.normalized(), 8.0)))
		paths.append(DriveMath.person_path(tp, v0, -go, 0.15, DT, STEPS, _clip_reach(tp, -go.normalized(), 8.0)))
		w.append_array([0.75, 0.25])
		minimax = false
	else:
		# Not yet: cover whatever you do (carry on, stop, sprint either way), walls blocking.
		paths.append(DriveMath.person_path(tp, v0, v0, PERSON_REACT_S, DT, STEPS))
		paths.append(DriveMath.person_path(tp, v0, Vector2.ZERO, PERSON_REACT_S, DT, STEPS))
		for sgn: float in [1.0, -1.0]:
			paths.append(DriveMath.person_path(tp, v0, side * 6.13 * sgn, PERSON_REACT_S, DT, STEPS, _clip_reach(tp, side * sgn, 8.0)))
		w.append_array([0.25, 0.25, 0.25, 0.25])
	var yaw := DriveMath.yaw_of(my_fwd)
	var f3 := -c.global_transform.basis.z
	var r3 := c.global_transform.basis.x
	var fwd := c.linear_velocity.dot(f3)
	var lat := c.linear_velocity.dot(r3)
	var yr := c.angular_velocity.y
	var hw := c.shape.width * 0.5 + 0.35
	var hl := c.shape.length * 0.5 + 0.35
	var pick := DriveMath.plan_ram(cp, me, yaw, fwd, lat, yr, paths, w, hw, hl, minimax, DT, STEPS)
	if _planning:
		var cur := DriveMath.rollout(cp, me, yaw, fwd, lat, yr, _plan_ctl.y, _plan_ctl.x, DT, STEPS)
		if DriveMath.ram_value(cur, paths, w, hw, hl, minimax) <= pick.z + _f("plan_stick", 0.0):
			return
	_plan_ctl = Vector2(pick.x, pick.y)


## How far you could sidestep from `at` along `dir` before a wall, car or pump.
func _clip_reach(at: Vector2, dir: Vector2, reach: float) -> float:
	if reach < 0.2:
		return reach
	var space := brain.player.get_world_3d().direct_space_state
	var a := Vector3(at.x, 0.25, at.y)
	var b := a + Vector3(dir.x, 0, dir.y) * (reach + 0.4)
	var q := PhysicsRayQueryParameters3D.create(a, b, 1 | 4)
	q.exclude = [brain.player.car.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return reach
	return maxf(0.0, a.distance_to(hit.position as Vector3) - 0.4)


## Ram their car: where it'll be, a little behind its middle. Full throttle.
func _ram_car(cp: Dictionary, me: Vector2, my_fwd: Vector2, speed: float, tgt: Array) -> Vector3:
	var tp: Vector2 = tgt[0]
	var sv: Vector2 = tgt[1]
	var turn := DriveMath.turn_reach(cp, maxf(speed, 9.0)) * 0.85
	var icpt := DriveMath.intercept(me, my_fwd, speed, float(cp.vmax), turn, tp, sv, _f("lead_cap_s", 1.2) * 1.25)
	var aim := Vector2(icpt.y, icpt.z)
	if sv.length() > 3.0 and _b("minimax", false):
		aim -= sv.normalized() * 0.8                 # behind the middle: a miss goes behind it
	return Vector3(aim.x, aim.y, float(cp.vmax))


## Proportional navigation near the end of a run at a car: turn as fast as the line
## to it turns (times N), blended in as we line up.
func _pn_blend(cp: Dictionary, me: Vector2, speed: float, vel: Vector3, tgt: Array, steer: float, err: float) -> float:
	if tgt.is_empty() or not _b("pn", false):
		return steer
	var r := (tgt[0] as Vector2) - me
	var vr := (tgt[2] as Vector2) - _flat(vel)
	var lam := DriveMath.los_rate(r, vr)
	var reach := DriveMath.turn_reach(cp, speed)
	if reach < 0.1:
		return steer
	var pn := clampf(_f("pn_n", 4.0) * lam / reach, -1.0, 1.0)
	var w := clampf(1.0 - absf(err) / deg_to_rad(55.0), 0.0, 1.0) * 0.7
	return lerpf(steer, pn + steer * 0.3, w)


# ---------------------------------------------------------------- after a miss

func _start_recovery(c: Car, to_t: Vector3, speed: float, dist: float) -> void:
	var style := str(_dc.get("recovery", "loop"))
	var local := c.global_transform.basis.inverse() * to_t
	var behind := local.z > 1.0 and absf(atan2(local.x, -local.z)) > deg_to_rad(110.0)
	_recover_turning = false
	_recover_min = 0.6                  # see each move through for a moment (no dithering)
	if style == "reverse" and speed < 9.0 and dist < 12.0 and behind:
		_recover = "reverse"
		_recover_t = 1.6
	elif _forward_room(c) < 7.0 and speed < 6.0:
		_recover = "back off"           # no room ahead to open up: back away first
		_recover_t = 1.0
	elif style in ["uturn", "reverse"]:
		_recover = "uturn"
		_recover_t = 3.5
		_extend_to = 9.0
	else:
		_recover = "loop"
		_recover_t = 2.5
		_extend_to = 15.0


## Returns true while it's handling the controls itself.
func _recovery(delta: float, c: Car, to_t: Vector3, speed: float, dist: float, opp: Player) -> bool:
	_recover_t -= delta
	_recover_min -= delta
	var local := c.global_transform.basis.inverse() * to_t
	var err := atan2(local.x, -local.z)          # + = they're to our right
	var may_stop := _recover_min <= 0.0
	if _recover_t <= 0.0 or opp.knocked or opp.in_vehicle:
		_recover = ""
		return false
	if _recover in ["loop", "uturn"] and not _recover_turning:
		# Drive on to open up room to turn and line up again (unless a wall's coming).
		if (dist < _extend_to or not may_stop) and _forward_room(c) > 5.0:
			brain.move = Vector2(0.0, -1.0)
			state = "miss: open up"
			return true
		_recover_turning = true
	match _recover:
		"loop":
			# The normal steering brings it round, braking for the turn.
			_recover = ""
			return false
		"uturn":
			# Full lock and handbrake toward you until we're facing you again.
			if absf(err) < deg_to_rad(35.0):
				_recover = ""
				return false
			brain.move = Vector2(signf(err), -0.5)
			if absf(err) > deg_to_rad(70.0) and speed > 6.0:
				brain.hold("jump")
			state = "miss: u-turn"
		"back off":
			# Reverse with the wheel turned so the nose swings toward you.
			brain.move = Vector2(-signf(err), 1.0)
			state = "miss: back off"
		"reverse":
			# You're right behind us and we're slow: back into you.
			if may_stop and (local.z < -1.0 or dist > 14.0):
				_recover = ""
				return false
			# (reversing, steering right swings the tail right)
			brain.move = Vector2(clampf(local.x * 0.6, -1.0, 1.0), 1.0)
			state = "miss: reverse ram"
	return true


## Metres of clear road straight ahead (up to 12).
func _forward_room(c: Car) -> float:
	var space := brain.player.get_world_3d().direct_space_state
	var from := c.global_position + Vector3(0, 0.4, 0)
	var fwd := -c.global_transform.basis.z
	fwd.y = 0.0
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd.normalized() * 12.0, 1 | 4)
	q.exclude = [c.get_rid()]
	var hit := space.intersect_ray(q)
	return 12.0 if hit.is_empty() else from.distance_to(hit.position as Vector3)


# ---------------------------------------------------------------- route

## Steering angle (radians, + = right) to point at a world target.
func _angle_to(c: Car, target: Vector3) -> float:
	var local := c.global_transform.affine_inverse() * target
	return atan2(local.x, -local.z)


## Speed for the route: slow enough to make the next bend (and the one after).
func _route_speed(cp: Dictionary, c: Car) -> float:
	var v := float(cp.vmax) * _f("cruise", 0.9)
	if _path.size() < 2:
		return v
	var a_lat := _f("a_lat", 11.0)
	var inv := c.global_transform.affine_inverse()
	for i in range(_path_i, mini(_path_i + 3, _path.size())):
		var l := inv * _path[i]
		var ahead := -l.z
		var vc := DriveMath.corner_speed(maxf(ahead, 0.5), l.x, a_lat)
		var d := Vector2(l.x, l.z).length()
		# We can brake from here to vc before reaching it?
		var reach_v := sqrt(vc * vc + 2.0 * float(cp.brake) * 0.8 * maxf(0.0, d - 3.0))
		v = minf(v, reach_v)
	return maxf(v, 6.0)


func _path_point(delta: float, pos: Vector3, goal: Vector3, speed := 0.0) -> Vector3:
	var nav: BotNav = brain.arena.nav
	if nav == null:
		return goal
	_repath_t -= delta
	if _path.is_empty() or _repath_t <= 0.0:
		_path = nav.car_path(pos, goal)
		_path_i = 0
		_repath_t = 0.4
	# Look further down the route the faster we go.
	var look := clampf(3.0 + 0.35 * speed * _f("look_mult", 1.0), 4.5, 18.0)
	while _path_i < _path.size() - 1:
		var q := _path[_path_i]
		if Vector2(q.x - pos.x, q.z - pos.z).length() > look:
			break
		_path_i += 1
	if _path.is_empty():
		return goal
	return _path[mini(_path_i, _path.size() - 1)]


## Context steering: of 16 headings across +-112 degrees, the one closest to where it
## wants to go among those with the least in the way. Returns the new heading error.
func _avoid(c: Car, me: Vector2, my_fwd: Vector2, err: float, speed: float, exclude: Array[RID]) -> float:
	_danger_t -= brain.get_physics_process_delta_time()
	var slots := clampi(int(_f("slots", 16)), 3, SLOTS)
	if _danger_t <= 0.0:
		_danger_t = 0.05
		_scan(c, me, my_fwd, speed, exclude, slots)
	var best := err
	var best_score := -INF
	var min_d := 1.0
	for i in slots:
		min_d = minf(min_d, _danger[i])
	for i in slots:
		if _danger[i] > min_d + 0.1:
			continue
		var a := _slot_angle(i, slots)
		var interest := cos(a - err) + (0.15 if absf(a) < 0.15 else 0.0)
		if _crash_t > 0.0:
			var dir := my_fwd.rotated(a)
			interest -= 0.3 * maxf(0.0, dir.dot(_crash_dir)) * (_crash_t / 5.0)
		if interest > best_score:
			best_score = interest
			best = a
	# Nothing in the way of where we want to go: go exactly there.
	var want_i := clampi(roundi((err + SLOT_SPAN) / (2.0 * SLOT_SPAN) * (slots - 1)), 0, slots - 1)
	if absf(err) <= SLOT_SPAN and _danger[want_i] <= min_d + 0.1 and _danger[want_i] < 0.15:
		return err
	return best


## Distance to the nearest thing within 20 degrees of straight ahead (INF if clear).
func _blocked_ahead() -> float:
	var slots := clampi(int(_f("slots", 16)), 3, SLOTS)
	var d := INF
	for i in slots:
		if absf(_slot_angle(i, slots)) < deg_to_rad(20.0) and _raw_hit[i] < INF:
			d = minf(d, _raw_hit[i])
	return d


func _slot_angle(i: int, slots: int) -> float:
	return -SLOT_SPAN + 2.0 * SLOT_SPAN * float(i) / float(slots - 1)


func _scan(c: Car, me: Vector2, my_fwd: Vector2, speed: float, exclude: Array[RID], slots: int) -> void:
	var space := brain.player.get_world_3d().direct_space_state
	var length := clampf(4.0 + speed * _f("look_s", 0.85), 6.0, 30.0)
	var raw := PackedFloat32Array()
	raw.resize(slots)
	var half := c.shape.width * 0.5
	# Sweep a car-wide box along each heading (rays alone slip past light poles).
	var box := BoxShape3D.new()
	box.size = Vector3(c.shape.width + 0.2, 0.5, 0.6)
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = box
	sq.collision_mask = 1 | 4
	sq.exclude = exclude
	for i in slots:
		var a := _slot_angle(i, slots)
		var dir := my_fwd.rotated(a)
		var d3 := Vector3(dir.x, 0, dir.y)
		sq.transform = Transform3D(Basis.looking_at(d3, Vector3.UP), Vector3(me.x, 0.4, me.y))
		sq.motion = d3 * length
		var frac := space.cast_motion(sq)
		_raw_hit[i] = INF
		raw[i] = 0.0
		if frac.size() == 2 and float(frac[1]) < 1.0:
			var hd := float(frac[0]) * length
			raw[i] = 1.0 - hd / length
			_raw_hit[i] = hd
	# Short whiskers off the front corners: what the nose would clip turning hard.
	for sgn: float in [-1.0, 1.0]:
		var corner := Vector3(me.x, 0.25, me.y) + Vector3(my_fwd.x, 0, my_fwd.y) * c.shape.length * 0.45 \
			+ Vector3(-my_fwd.y, 0, my_fwd.x) * half * sgn
		var wd := my_fwd.rotated(deg_to_rad(55.0) * sgn)
		var q := PhysicsRayQueryParameters3D.create(corner, corner + Vector3(wd.x, 0, wd.y) * 2.5, 1 | 4)
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var dv := 1.0 - corner.distance_to(hit.position as Vector3) / 2.5
			for i in slots:
				var a := _slot_angle(i, slots)
				if a * sgn > deg_to_rad(20.0):
					raw[i] = maxf(raw[i], dv)
	for i in slots:
		var v := raw[i]
		if i > 0:
			v = maxf(v, raw[i - 1] * 0.5)
		if i < slots - 1:
			v = maxf(v, raw[i + 1] * 0.5)
		_danger[i] = v


# ---------------------------------------------------------------- getting out

func _decide_bail(opp: Player, dist: float, kmh: float, their_car: Car, their_kmh: float) -> void:
	if _bail or ram_test:
		return
	var p := brain.player
	var tries := int(_f("ram_tries", 3))
	var pos := p.car.global_position
	if _hit_seen:
		_bail = true; state = "bail: rammed"
	elif _b("bail_when_watched", false) and brain._sees and _watching_us(opp, pos) and dist < SPOTTED_M and dist > 12.0 and _drive_t > 1.5:
		_bail = true; state = "bail: spotted"
	elif _ehp_start - brain.my_ehp() > HURT_BAIL and dist < 35.0:
		_bail = true; state = "bail: under fire"
	elif their_car and dist < STAND_OFF_M and (_car_hits >= 2 and their_kmh < 20.0 or _car_hits >= 1 and their_kmh < 6.0):
		_bail = true; state = "bail: rammed their car"
	elif their_car and _car_hits >= tries + 1:
		_bail = true; state = "bail: rammed their car"
	elif _passes >= tries and dist < 35.0:
		_bail = true; state = "bail: missed"
	elif _no_progress_t > 8.0 and dist < 40.0:
		_bail = true; state = "bail: no progress"
	elif _drive_t > MAX_DRIVE_S:
		_bail = true; state = "bail: too long"
	elif not opp.in_vehicle and dist < 6.0 and kmh < 15.0 and _recover == "":
		_bail = true; state = "bail: close"


## Slow down enough to get out unhurt, turning so the driver door ends up on the far
## side from you, then hold E.
func _brake_and_exit(delta: float, c: Car, fwd: Vector3, vel: Vector3, kmh: float, opp: Player) -> void:
	state = state.get_slice(" (", 0) + " (%d km/h)" % int(kmh)
	var safe := float(Data.tables.tuning.vehicle.exit_damage.get("min_speed_kmh", 25.0)) - BAIL_KMH_MARGIN
	var to := opp.global_position - c.global_position
	to.y = 0.0
	to = to.normalized()
	var door_dir := -c.global_transform.basis.x          # the door is on the left
	var door_safe := door_dir.dot(to) < -0.2
	# Heading that puts you square on our right (passenger) side.
	var want := Vector3.UP.cross(to)
	var lw := c.global_transform.basis.inverse() * want
	var turn := clampf(atan2(lw.x, -lw.z) * 2.0, -1.0, 1.0)
	var forward_moving := vel.dot(fwd) > 0.0
	if not forward_moving:
		turn = -turn                                        # reversing steers the other way
	_turn_t += delta
	if not door_safe and kmh > 10.0 and _turn_t < 1.6 and _b("safe_side", true):
		# Still rolling: swing round first (handbrake helps it rotate).
		brain.move = Vector2(turn, 0.0)
		if kmh > 30.0 and absf(turn) > 0.5:
			brain.hold("jump")
		return
	if not _smoked and brain.smoke_cover(opp, c.global_position):
		_smoked = true
	if kmh > safe * 0.5:
		brain.move = Vector2(turn, 1.0 if forward_moving else -1.0)
		if kmh > 40.0:
			brain.hold("jump")
	# Start holding E early enough that the ring fills as the car gets slow; the
	# player code drops us out after the hold, so only hold while we're slow.
	if kmh < safe:
		brain.hold("interact")


## Are you looking roughly toward the car (where you're aiming)?
func _watching_us(opp: Player, pos: Vector3) -> bool:
	var look := Vector3(-sin(opp.aim_yaw), 0, -cos(opp.aim_yaw))
	var to := pos - opp.global_position
	to.y = 0.0
	return look.dot(to.normalized()) > 0.6


## Nothing solid between the car and them, along both sides of the car (low rays).
func _clear_run(a: Vector3, b: Vector3, their_car: Car) -> bool:
	var space := brain.player.get_world_3d().direct_space_state
	var side := (b - a).cross(Vector3.UP).normalized() * 0.9
	for off: Vector3 in [side, Vector3.ZERO, -side]:
		var q := PhysicsRayQueryParameters3D.create(a + off + Vector3(0, 0.25, 0), b + off + Vector3(0, 0.25, 0), 1 | 4)
		var ex: Array[RID] = [brain.player.car.get_rid()]
		if their_car:
			ex.append(their_car.get_rid())
		q.exclude = ex
		if not space.intersect_ray(q).is_empty():
			return false
	return true


## On foot: should we go back to the car? Returns the car to walk to, or null.
static func car_to_take(b: BotBrain, opp: Player) -> Car:
	var p := b.player
	if opp.dead or opp.knocked or b.wants_heal():
		return null
	var d := p.global_position.distance_to(opp.global_position)
	if d < REENTER_DIST_M and not (opp.in_vehicle and d > 30.0):
		return null
	var best: Car = null
	var best_d := CAR_NEAR_M
	for cc in b.arena.cars.values():
		var c: Car = cc
		if c.driver != 0 or c.global_transform.basis.y.y < 0.7:
			continue
		var cd := p.global_position.distance_to(c.door_position())
		if cd < best_d:
			best = c
			best_d = cd
	return best
