class_name DriveMath
extends RefCounted
## Pure maths for the AI's driving (no scene, no autoloads, so the tests can use it).
## Positions and velocities are flat: Vector2(x, z) of the 3D world. Angles and turn
## rates are "+ = to the right" (the same sign as the steering input).


## Heading of a flat direction, measured like the car's yaw (0 = -z, + = to the left).
static func yaw_of(d: Vector2) -> float:
	return atan2(-d.x, -d.y)


## How far `to` is to the right of `fwd` (radians, -PI..PI).
static func angle_right(fwd: Vector2, to: Vector2) -> float:
	return wrapf(yaw_of(fwd) - yaw_of(to), -PI, PI)


## How fast the line of sight from us to the target turns (rad/s, + = to the right).
## r = target - us, v_rel = target velocity - our velocity. Proportional navigation
## steers at N times this rate: it keeps the bearing steady, which is a collision course.
static func los_rate(r: Vector2, v_rel: Vector2) -> float:
	var d2 := r.length_squared()
	if d2 < 0.01:
		return 0.0
	return (r.x * v_rel.y - r.y * v_rel.x) / d2


## The fastest a car can turn at `speed` (rad/s): v / min radius, up to its yaw-rate cap.
static func turn_reach(p: Dictionary, speed: float) -> float:
	return minf(absf(speed) / float(p.min_radius), float(p.max_yaw))


## Steering input (-1..1, + = right) to turn the heading by `err` radians: ask for a turn
## rate k * (the error we'd still have after `damp` seconds of the turn we're already
## making), so it lines up without swinging past.
## yaw_right: the car's current turn rate, + = right (= -angular_velocity.y).
static func steer_for(err: float, yaw_right: float, speed: float, p: Dictionary, k := 3.0, damp := 0.2) -> float:
	var reach := turn_reach(p, speed)
	if reach < 0.05:
		return clampf(err * 2.0, -1.0, 1.0)
	return clampf(k * (err - yaw_right * damp) / reach, -1.0, 1.0)


## Metres to slow from v to v_to at `decel` m/s² (plus `react` seconds before the brakes bite).
static func brake_distance(v: float, v_to: float, decel: float, react := 0.0) -> float:
	if v <= v_to:
		return 0.0
	return (v * v - v_to * v_to) / (2.0 * decel) + v * react


## Fastest speed through the arc that reaches a point `ahead` metres forward and `side`
## metres across: v = sqrt(a_lat * r), r = (ahead² + side²) / (2 |side|).
static func corner_speed(ahead: float, side: float, a_lat: float) -> float:
	if absf(side) < 0.05:
		return INF
	var r := (ahead * ahead + side * side) / (2.0 * absf(side))
	return sqrt(a_lat * r)


## How far sideways someone on foot can get in `t` seconds if they start dodging after
## `react` seconds: ~0.2 s to reach a sprint (accel ~30 m/s²), then sprint speed.
static func dodge_reach(t: float, react: float, sprint := 6.13, accel := 30.0) -> float:
	var tau := maxf(0.0, t - react)
	var t_full := sprint / accel
	if tau < t_full:
		return 0.5 * accel * tau * tau
	return 0.5 * accel * t_full * t_full + sprint * (tau - t_full)


## Seconds until a car can reach a moving target: time to swing round to face where the
## target will be, plus time to drive there (speeding up toward `v_plan`). Repeated a few
## times because the meeting point moves as the time grows. The target's motion is only
## trusted `lead_cap` seconds ahead (after that it could be anywhere).
## Returns Vector3(t, aim.x, aim.y): the time and where to aim.
static func intercept(pos: Vector2, fwd: Vector2, speed: float, v_plan: float, turn_rate: float,
		tp: Vector2, tv: Vector2, lead_cap: float) -> Vector3:
	var t := pos.distance_to(tp) / maxf(maxf(speed, v_plan * 0.6), 4.0)
	var aim := tp
	for i in 4:
		aim = tp + tv * minf(t, lead_cap)
		var to := aim - pos
		var d := to.length()
		var ang := absf(angle_right(fwd, to)) if d > 0.1 else 0.0
		# Swinging round costs time (the arc gets it little closer).
		var t_turn := ang / maxf(turn_rate, 0.3)
		var v_avg := maxf(maxf(speed, (speed + v_plan) * 0.5), 3.0)
		var nt := t_turn + d / v_avg
		if absf(nt - t) < 0.02:
			t = nt
			break
		t = nt
	aim = tp + tv * minf(t, lead_cap)
	return Vector3(t, aim.x, aim.y)


## Smooth noise in -1..1 that wanders about once a second (value noise, two octaves).
static func wobble(t: float, seed_f: float) -> float:
	return 0.7 * _vnoise(t + seed_f * 17.3) + 0.3 * _vnoise(t * 2.7 + seed_f * 5.1)


static func _vnoise(x: float) -> float:
	var i := floorf(x)
	var f := x - i
	var a := _hash(i)
	var b := _hash(i + 1.0)
	var s := f * f * (3.0 - 2.0 * f)
	return lerpf(a, b, s)


static func _hash(n: float) -> float:
	var h := sin(n * 127.1 + 311.7) * 43758.5453
	return (h - floorf(h)) * 2.0 - 1.0
