class_name DevDodger
extends Node
## Test only (--dev-dodger=STYLE): your character dodges the AI's car by itself, by
## pressing the movement keys like a person would, and counts how often it gets rammed.
## Run it with --bot-ram-test so the AI keeps ramming instead of getting out.
##   still  - stands there
##   walk   - wanders about, walking
##   strafe - sprints across the car's path, changing direction now and then
##   juke   - wanders, then sprints out of the car's path 0.85 s before it (as it saw the car 0.2 s ago, so ~0.65 s before)
##            arrives (a person's reaction time late), sometimes faking one way first
## --dev-dodger-time=S quits after S seconds of the round and prints the tally.
## Prints "RAMTEST hits H passes P rate R".

const REACT_S := 0.2
const HOME_R := 14.0

var style := "juke"
var run_s := 90.0
var watch := false                 # --dev-dodger-watch: keep looking at the AI's car
var home := Vector3.INF            # --dev-dodger-home=x,z: walk here first, then dodge about it
var main: Node

var _t := 0.0
var _home := Vector3.INF
var _going_home := false
var _dir := Vector2.ZERO
var _dir_t := 0.0
var _sprint := false
var _was_knocked := false
var _hits := 0
var _passes := 0
var _near := false
var _pass_cd := 0.0
var _hist: Array = []          # [t, car pos, car vel]
var _dodge_t := 0.0
var _dodge_dir := Vector2.ZERO
var _fake_t := 0.0
var _rng := RandomNumberGenerator.new()
var _held: Array[String] = []


var seed_n := 7


func _ready() -> void:
	_rng.seed = seed_n


func _physics_process(delta: float) -> void:
	if MatchManager.state != MatchManager.State.ACTIVE or not (main._current is Node3D):
		_release()
		return
	var arena: Node = main._current
	var me: Player = arena.get("local_player")
	if me == null or me.dead:
		_release()
		return
	_t += delta
	if _t > run_s:
		print("RAMTEST style %s hits %d passes %d rate %.2f time %.0f" % [style, _hits, _passes, float(_hits) / maxf(1.0, float(_passes)), _t])
		get_tree().quit()
		return
	if me.in_vehicle:
		_press(["interact"])
		return
	if _home == Vector3.INF:
		_home = home if home != Vector3.INF else me.global_position
		_going_home = home != Vector3.INF
	if _going_home:
		var off := Vector2(_home.x - me.global_position.x, _home.z - me.global_position.z)
		if off.length() < 1.5:
			_going_home = false
		else:
			me.cam.yaw = 0.0
			_sprint = true
			_press(_keys_for(off))
			return
	var car := _bot_car(arena, me)
	# Tally hits and passes.
	if me.knocked and not _was_knocked:
		_hits += 1
		print("RAMHIT t %.1f %s km/h" % [_t, int(car.speed_kmh()) if car else -1])
	_was_knocked = me.knocked
	_pass_cd -= delta
	if car:
		var d := car.global_position.distance_to(me.global_position)
		var fast := car.speed_kmh() > 12.0
		if d < 7.0 and fast:
			_near = true
		elif _near and d > 9.0:
			_near = false
			if _pass_cd <= 0.0:
				_passes += 1
				_pass_cd = 1.5
		_hist.append([_t, car.global_position, car.linear_velocity])
		while _hist.size() > 2 and float(_hist[1][0]) < _t - REACT_S:
			_hist.pop_front()
	if me.knocked:
		_release()
		return
	var want := _choose(delta, me, car)
	if watch and car:
		# Keep looking at the car (as you would), and press the keys relative to that view.
		var to := car.global_position - me.global_position
		var yaw := atan2(-to.x, -to.z)
		me.cam.yaw = yaw
		var f := Vector2(-sin(yaw), -cos(yaw))
		var r := Vector2(cos(yaw), -sin(yaw))
		want = Vector2(want.dot(r), -want.dot(f))
	else:
		me.cam.yaw = 0.0           # face -z: the keys then move along the world axes
	_press(_keys_for(want))


func _keys_for(want: Vector2) -> Array[String]:
	var keys: Array[String] = []
	if want.length() > 0.2:
		var a := atan2(want.x, -want.y)          # 0 = -z (forward), + = toward +x (right)
		var oct := wrapi(roundi(a / (PI / 4.0)), 0, 8)
		var table := [["move_forward"], ["move_forward", "move_right"], ["move_right"], ["move_back", "move_right"],
			["move_back"], ["move_back", "move_left"], ["move_left"], ["move_forward", "move_left"]]
		for k: String in table[oct]:
			keys.append(k)
		if _sprint:
			keys.append("sprint")
	return keys


func _choose(delta: float, me: Player, car: Car) -> Vector2:
	var here := Vector2(me.global_position.x, me.global_position.z)
	var home := Vector2(_home.x, _home.z)
	_dir_t -= delta
	match style:
		"still":
			return Vector2.ZERO
		"strafe":
			_sprint = true
			if car and _dir_t <= 0.0:
				var to := Vector2(car.global_position.x, car.global_position.z) - here
				var across := Vector2(-to.y, to.x).normalized()
				_dir = across * (1.0 if _rng.randf() < 0.5 else -1.0)
				_dir_t = _rng.randf_range(0.6, 1.6)
			return _homeward(_dir, here, home)
	# walk / juke: wander about
	if _dir_t <= 0.0:
		_dir = Vector2.from_angle(_rng.randf() * TAU) if _rng.randf() < 0.8 else Vector2.ZERO
		_dir_t = _rng.randf_range(1.0, 2.5)
	_sprint = false
	if style == "juke" and car:
		var dodge := _juke(delta, here)
		if dodge != Vector2.ZERO:
			_sprint = true
			return dodge
	return _homeward(_dir, here, home)


## Sprint out of the car's path once it's about to arrive (seen REACT_S late).
func _juke(delta: float, here: Vector2) -> Vector2:
	_dodge_t -= delta
	_fake_t -= delta
	if _dodge_t > 0.0:
		if _fake_t > 0.0:
			return -_dodge_dir
		return _dodge_dir
	if _hist.is_empty():
		return Vector2.ZERO
	var s: Array = _hist[0]
	var cp := Vector2((s[1] as Vector3).x, (s[1] as Vector3).z)
	var cv := Vector2((s[2] as Vector3).x, (s[2] as Vector3).z)
	if cv.length() < 4.0:
		return Vector2.ZERO
	var rel := here - cp
	var t := rel.dot(cv) / cv.length_squared()
	var miss := (rel - cv * t).length()
	if t > 0.0 and t < 0.85 and miss < 2.4:
		var side := Vector2(-cv.y, cv.x).normalized()
		_dodge_dir = side if side.dot(rel - cv * t) >= 0.0 else -side
		if miss < 0.4 and _rng.randf() < 0.5:
			_dodge_dir = -_dodge_dir
		_dodge_t = 0.8
		if OS.get_cmdline_user_args().has("--drive-debug"):
			print("DODGE t %.2f tti %.2f miss %.1f car %.1f m/s" % [_t, t, miss, cv.length()])
		_fake_t = 0.22 if _rng.randf() < 0.3 else 0.0
		return -_dodge_dir if _fake_t > 0.0 else _dodge_dir
	return Vector2.ZERO


func _homeward(d: Vector2, here: Vector2, home: Vector2) -> Vector2:
	var off := here - home
	if off.length() > HOME_R:
		return (d.normalized() * 0.3 - off.normalized()).normalized()
	return d


func _bot_car(arena: Node, me: Player) -> Car:
	for c in arena.cars.values():
		var car := c as Car
		if car.driver != 0 and car.driver != me.peer_id:
			return car
	return null


func _press(keys: Array[String]) -> void:
	for k in _held:
		if not keys.has(k):
			Input.action_release(k)
	for k in keys:
		Input.action_press(k)
	_held = keys


func _release() -> void:
	_press([])
