class_name CarModel
extends RefCounted
## Arcade driving model, in the car's own frame (no engine, no Godot nodes, so it can be
## unit-tested). Calibrated on the rental from the clips (docs/measurements/cars.md):
## - speed rises roughly exponentially to top speed (0-100 km/h ~6.2 s, top ~115 km/h)
## - brakes at ~9.5 m/s2 (about 55 m from top speed)
## - the back slides out: sideways velocity is only partly gripped away, less so at speed,
##   so hard turns become drifts that lose ~25% speed.
##
## step() takes and returns {"fwd": m/s, "lat": m/s (+ = to the car's right), "yaw_rate": rad/s}.

const KMH := 3.6


## Physics numbers for one car from its ratings (Data.vehicle_physics) + tuning.vehicle.
static func params(phys: Dictionary, tuning_vehicle: Dictionary) -> Dictionary:
	var vmax := float(phys.top_speed_kmh) / KMH
	var t100 := float(phys.zero_to_100_s)
	# v(t) = vmax (1 - e^(-t/tau))  ->  tau from the 0-100 time
	var frac := minf(0.97, (100.0 / KMH) / vmax)
	var tau := -t100 / log(1.0 - frac)
	var h: Dictionary = tuning_vehicle.get("handling", {})
	var grip := float(phys.steer_grip)
	return {
		"vmax": vmax,
		"tau": tau,
		"reverse_max": float(h.get("reverse_max_kmh", 25.0)) / KMH,
		"brake": float(h.get("brake_decel_m_s2", 9.5)),
		"coast": float(h.get("coast_decel_m_s2", 1.5)),
		"parked": float(h.get("parked_decel_m_s2", 7.0)),
		"min_radius": float(h.get("min_turn_radius_m", 5.5)),
		"max_yaw": deg_to_rad(float(h.get("max_yaw_rate_deg_s", 95.0))) * lerpf(0.85, 1.1, grip),
		"yaw_response": float(h.get("yaw_response_per_s", 7.0)),
		"grip_low": float(h.get("lateral_grip_low_speed", 9.0)) * grip,
		"grip_high": float(h.get("lateral_grip_top_speed", 2.6)) * grip,
		"grip_speed": float(h.get("grip_fade_speed_kmh", 110.0)) / KMH,
		"handbrake_grip": float(h.get("handbrake_grip_mult", 0.25)),
		"slide_keep": float(h.get("slide_momentum_kept", 0.0)),
		"slide_drag": float(h.get("slide_drag_per_s", 1.2)),
		"grip": grip,
	}


## One physics step. throttle/steer in -1..1 (steer + = right). driven: someone is in it.
static func step(p: Dictionary, s: Dictionary, throttle: float, steer: float, handbrake: bool,
		driven: bool, grounded: bool, dt: float) -> Dictionary:
	var fwd := float(s.fwd)
	var lat := float(s.lat)
	var yaw_rate := float(s.yaw_rate)
	if not grounded:
		return {"fwd": fwd, "lat": lat, "yaw_rate": yaw_rate * (1.0 - minf(1.0, dt))}
	if not driven:
		throttle = 0.0
		steer = 0.0

	# Engine / brakes
	if handbrake:
		fwd = move_toward(fwd, 0.0, float(p.brake) * 0.45 * dt)
	elif throttle > 0.05:
		if fwd < -0.5:
			fwd = move_toward(fwd, 0.0, float(p.brake) * dt)
		else:
			fwd += (float(p.vmax) - fwd) / float(p.tau) * throttle * dt
	elif throttle < -0.05:
		if fwd > 0.5:
			fwd = move_toward(fwd, 0.0, float(p.brake) * dt)
		else:
			fwd += (-float(p.reverse_max) - fwd) / 1.2 * -throttle * dt
	else:
		fwd = move_toward(fwd, 0.0, float(p.coast if driven else p.parked) * dt)

	# Steering: the yaw rate you can get grows with speed, up to a cap.
	var speed := absf(fwd)
	var reach := minf(speed / float(p.min_radius), float(p.max_yaw))
	var target := -steer * reach * signf(fwd) if speed > 0.1 else 0.0
	yaw_rate = lerpf(yaw_rate, target, clampf(float(p.yaw_response) * dt, 0.0, 1.0))

	# Sideways grip: strong when slow, weak at speed (drifts grow with speed).
	var g := lerpf(float(p.grip_low), float(p.grip_high), clampf(speed / float(p.grip_speed), 0.0, 1.0))
	if handbrake:
		g *= float(p.handbrake_grip)
	if not driven:
		g = maxf(g, float(p.grip_low))
	var new_lat := lat * exp(-g * dt)
	var removed := absf(lat - new_lat)
	if speed > 0.5:
		# Tyres scrubbing sideways cost forward speed; part of the slide can carry on forward.
		var drag := minf(speed, float(p.slide_drag) * absf(lat) * dt)
		fwd += signf(fwd) * (removed * float(p.slide_keep) - drag)
	lat = new_lat
	return {"fwd": fwd, "lat": lat, "yaw_rate": yaw_rate}


## Engine revs from road speed (0..1 of top speed) through `gears` gears:
## x = revs 0..1 (pitch), y = gear index. One gear just follows the speed.
static func engine_rev(speed_frac: float, gears: int) -> Vector2:
	var f := clampf(speed_frac, 0.0, 1.0)
	if gears <= 1:
		return Vector2(f, 0)
	# Lower gears are shorter: gear k ends at (k+1)/gears of top speed, squared a little.
	var g := 0
	var lo := 0.0
	var hi := 0.0
	for k in gears:
		hi = pow(float(k + 1) / gears, 1.25)
		if f <= hi or k == gears - 1:
			g = k
			break
		lo = hi
	var p := clampf((f - lo) / maxf(0.001, hi - lo), 0.0, 1.0)
	# First gear revs from idle; higher gears drop back to ~55% revs after a shift.
	var start := 0.0 if g == 0 else 0.55
	return Vector2(lerpf(start, 1.0, p) * lerpf(0.82, 1.0, f), g)


## Engine loudness between the idling hum (amount 0) and the driving level (amount 1),
## mixed as loudness so it swells smoothly instead of jumping at the end.
static func engine_volume_db(idle_db: float, drive_db: float, amount: float) -> float:
	return linear_to_db(lerpf(db_to_linear(idle_db), db_to_linear(drive_db), engine_mix(amount)))


## How far the engine is from idle toward driving (0..1), eased at both ends.
static func engine_mix(amount: float) -> float:
	var t := clampf(amount, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
