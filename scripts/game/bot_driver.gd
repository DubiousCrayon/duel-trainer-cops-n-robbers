class_name BotDriver
extends RefCounted
## The expert AI's driving. It presses the same keys you do in a car: W/S (throttle),
## A/D (steer), space (handbrake) and holds E to get out.
##
## - Chase: follows the navmesh path toward you (or where it last saw or heard you),
##   looking a few metres ahead so it cuts corners like a driver, not a walker.
## - Ram: only when you're not looking its way (or it's already on top of you): with a
##   clear run at you on foot, it drives straight at where you'll be
##   (leading you by your speed) at full throttle, handbraking into tight turns.
## - Bail out: after a hit, when you're close, after 2 missed passes, when it's been
##   shot up behind the wheel (30 health+armour), or when
##   stuck, it brakes below the speed where getting out hurts (25 km/h, from
##   tuning.vehicle.exit_damage) and holds E, so it lands unhurt and fights on foot.
##   Also when it's got no closer for 8 s with you in range.
## - You in a car: it rams your car (T-bone, aiming where your car will be), again and
##   again; it gets out once it's landed 2 hits and your car is slowed, or yours stops.
## - Getting out: it swings the car so its door (driver side) faces away from you and
##   gets out behind the car (cover), popping smoke first if it has some and you're
##   watching.
## - Unsticks itself by reversing with the wheel turned the other way.
## - Back on foot, if you get far away it walks back to its car and chases again.

const LOOKAHEAD_M := 7.0
const RAM_RANGE_M := 32.0
const BAIL_KMH_MARGIN := 10.0     # get out this far under the no-damage speed
const PASSES_BEFORE_BAIL := 2
const SPOTTED_M := 40.0          # you're facing the car this close: stop and fight on foot
const HURT_BAIL := 30.0          # health+armour lost behind the wheel: get out and fight
const MAX_DRIVE_S := 40.0
const STAND_OFF_M := 22.0         # their car: stop this far away and get out
const REENTER_DIST_M := 55.0      # on foot: they're this far, so take the car again
const CAR_NEAR_M := 22.0          # ...if our car is this close

var brain: BotBrain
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
var _extend_t := 0.0
var _best_dist := INF
var _no_progress_t := 0.0
var _ehp_start := -1.0
var _car_hits := 0
var _hit_cd := 0.0
var _prev_kmh := 0.0
var _turn_t := 0.0
var _smoked := false
var state := ""                    # for debug prints


func _init(b: BotBrain) -> void:
	brain = b


## A new time behind the wheel.
func reset() -> void:
	_bail = false
	_passes = 0
	_closing = false
	_drive_t = 0.0
	_stuck_t = 0.0
	_reverse_t = 0.0
	_unsticks = 0
	_extend_t = 0.0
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


func drive(delta: float, opp: Player) -> void:
	var p := brain.player
	var c := p.car
	_drive_t += delta
	var pos := c.global_position
	var fwd := -c.global_transform.basis.z
	var vel := Vector3(c.linear_velocity.x, 0, c.linear_velocity.z)
	var kmh := c.speed_kmh()
	var dist := pos.distance_to(opp.global_position)
	var known := brain.knows_where()
	var their_car := brain.car_of(opp.peer_id) if opp.in_vehicle else null
	var their_kmh := their_car.speed_kmh() if their_car else 0.0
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
	# Decide whether it's time to get out.
	if opp.knocked and dist < 30.0:
		_hit_seen = true
	if not _bail:
		if _hit_seen:
			_bail = true; state = "bail: rammed"
		elif brain._sees and _watching_us(opp, pos) and dist < SPOTTED_M and dist > 12.0 and _drive_t > 1.5:
			_bail = true; state = "bail: spotted"
		elif _ehp_start - brain.my_ehp() > HURT_BAIL and dist < 35.0:
			_bail = true; state = "bail: under fire"
		elif their_car and dist < STAND_OFF_M and (_car_hits >= 2 and their_kmh < 20.0 or _car_hits >= 1 and their_kmh < 6.0):
			_bail = true; state = "bail: rammed their car"
		elif their_car and _car_hits >= 4:
			_bail = true; state = "bail: rammed their car"
		elif _passes >= PASSES_BEFORE_BAIL and dist < 35.0:
			_bail = true; state = "bail: missed"
		elif _no_progress_t > 8.0 and dist < 40.0:
			_bail = true; state = "bail: no progress"
		elif _drive_t > MAX_DRIVE_S:
			_bail = true; state = "bail: too long"
		elif not opp.in_vehicle and dist < 6.0 and kmh < 15.0:
			_bail = true; state = "bail: close"
	if _bail:
		_brake_and_exit(delta, c, fwd, vel, kmh, opp)
		return

	# Unstick: pressing on but not moving.
	if _reverse_t > 0.0:
		_reverse_t -= delta
		brain.move = Vector2(_reverse_steer, 1.0)
		return
	if kmh < 4.0 and _drive_t > 1.0:
		_stuck_t += delta
		if _stuck_t > 0.8:
			# Back off with the wheel turned away from where we want to go, so the nose
			# swings toward it; longer each time we get stuck again soon after.
			_stuck_t = 0.0
			_unsticks += 1
			_reverse_t = minf(2.4, 1.0 + 0.5 * _unsticks)
			var want := _steer_to(c, _path_point(0.0, pos, brain.goal_guess()))
			_reverse_steer = -signf(want) if absf(want) > 0.1 else (1.0 if _unsticks % 2 == 0 else -1.0)
			_path = PackedVector3Array()
			return
	else:
		_stuck_t = 0.0
		if kmh > 15.0:
			_unsticks = 0

	# Where to go: straight at them when the run is clear, else along the path.
	var target: Vector3
	var ramming := false
	if their_car and known and dist < RAM_RANGE_M * 1.5 and _clear_run(pos, their_car.global_position):
		# T-bone their car: aim at where it'll be (cars are hard to dodge).
		var lead := clampf(dist / maxf(10.0, vel.length()), 0.0, 1.5)
		var cv := Vector3(their_car.linear_velocity.x, 0, their_car.linear_velocity.z)
		target = their_car.global_position + cv * lead
		ramming = true
		state = "ram car (%d hits)" % _car_hits
	elif known and not opp.in_vehicle and not opp.dead and dist < RAM_RANGE_M and _clear_run(pos, opp.global_position) \
			and (not _watching_us(opp, pos) or dist < 12.0 or opp.knocked):
		var lead := clampf(dist / maxf(8.0, vel.length()), 0.0, 1.2)
		var ov := Vector3(opp.velocity.x, 0, opp.velocity.z)
		target = opp.global_position + ov * lead
		ramming = true
		state = "ram"
	else:
		var goal := brain.goal_guess()
		target = _path_point(delta, pos, goal)
		state = "chase"
	# Count passes: we were closing in, now they're behind us and close.
	var to_t := opp.global_position - pos
	to_t.y = 0.0
	var ahead := to_t.dot(fwd) > 0.0
	if ramming and ahead and dist < 15.0:
		_closing = true
	elif _closing and not ahead:
		_closing = false
		_passes += 1

	var throttle := 1.0
	var steer := _steer_to(c, target)
	var ang := absf(steer)
	# Missed and they're beside or behind us, inside our turning circle: drive on
	# straight to open up room, then come round for another run.
	if _extend_t > 0.0:
		_extend_t -= delta
		brain.move = Vector2(0.0, -1.0)
		return
	if ramming and ang > 1.3 and dist < 12.0 and kmh > 12.0 and not their_car:
		_extend_t = 1.1
		brain.move = Vector2(0.0, -1.0)
		return
	# Ram target right behind and close while slow: reverse into it.
	var local := c.global_transform.affine_inverse() * target
	if ramming and local.z > 0.0 and absf(local.x) < local.z * 0.5 and dist < 8.0 and kmh < 20.0:
		brain.move = Vector2(-signf(local.x) * 0.5, 1.0)
		return
	if ang > 0.9 and kmh > 45.0:
		throttle = 0.3
	brain.move = Vector2(clampf(steer * 2.2, -1.0, 1.0), -throttle)
	if ang > 0.75 and kmh > 30.0:
		brain.hold("jump")      # handbrake into the turn


## Steering angle (radians, + = right) to point at a world target.
func _steer_to(c: Car, target: Vector3) -> float:
	var local := c.global_transform.affine_inverse() * target
	return atan2(local.x, -local.z)


## Slow down enough to get out unhurt, turning so the driver door ends up on the far
## side from you (we get out into the car's cover), then hold E.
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
	if not door_safe and kmh > 10.0 and _turn_t < 1.6:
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


## Nothing solid between the car and them, along both sides of the car (low rays).
## Are you looking roughly toward the car (where you're aiming)?
func _watching_us(opp: Player, pos: Vector3) -> bool:
	var look := Vector3(-sin(opp.aim_yaw), 0, -cos(opp.aim_yaw))
	var to := pos - opp.global_position
	to.y = 0.0
	return look.dot(to.normalized()) > 0.6


func _clear_run(a: Vector3, b: Vector3) -> bool:
	var space := brain.player.get_world_3d().direct_space_state
	var side := (b - a).cross(Vector3.UP).normalized() * 1.0    # half the widest car
	for off: Vector3 in [side, -side]:
		var q := PhysicsRayQueryParameters3D.create(a + off + Vector3(0, 0.6, 0), b + off + Vector3(0, 0.6, 0), 1)
		if not space.intersect_ray(q).is_empty():
			return false
	return true


func _path_point(delta: float, pos: Vector3, goal: Vector3) -> Vector3:
	var nav: BotNav = brain.arena.nav
	if nav == null:
		return goal
	_repath_t -= delta
	if _path.is_empty() or _repath_t <= 0.0:
		_path = nav.car_path(pos, goal)
		_path_i = 0
		_repath_t = 0.6
	# First path point at least LOOKAHEAD_M away.
	while _path_i < _path.size() - 1:
		var q := _path[_path_i]
		if Vector2(q.x - pos.x, q.z - pos.z).length() > LOOKAHEAD_M:
			break
		_path_i += 1
	if _path.is_empty():
		return goal
	return _path[mini(_path_i, _path.size() - 1)]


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
