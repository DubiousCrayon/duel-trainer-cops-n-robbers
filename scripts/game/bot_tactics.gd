class_name BotTactics
extends RefCounted
## Where to stand and where to throw. Position picking follows Killzone's tactical
## position scoring (sample spots around the AI, throw out bad ones, score the rest
## on a few weighted terms); peeking follows how good players use corners.
##
## Fighting spot score (each term 0..1, weights from Killzone's 20/40/20 scale):
##   cover  40  hidden from you standing, but a short side-step gives a shot ("peekable")
##          20  hidden only
##   fire   40  a shot at you from the peek spot / 20 a shot from the open
##   range  20  near the distance its gun likes
##   travel -20 far to walk
##   path   -15 the walk there is in your view
##   angle  +10 a new angle on you (don't re-peek the same corner)
##   stay   +8  the spot it already has (stops dithering)
## It all uses what the AI believes about you (last seen spot), never where you are.

var brain: BotBrain


func _init(b: BotBrain) -> void:
	brain = b


func _nav() -> BotNav:
	return brain.arena.nav


## Is a person standing (or crouched) at spot hidden from an eye at threat?
func hidden(threat_eye: Vector3, spot: Vector3, height: float) -> bool:
	var space := brain.player.get_world_3d().direct_space_state
	return not brain.clear_view(threat_eye, spot + Vector3(0, height, 0), space)


## A side-step from cover that gives a shot at the threat: [peek spot, side] or [].
func peek_from(spot: Vector3, threat: Vector3) -> Array:
	var space := brain.player.get_world_3d().direct_space_state
	var to := threat - spot
	to.y = 0.0
	if to.length() < 1.0:
		return []
	var side := Vector3(-to.z, 0, to.x).normalized()
	var out := []
	for s: float in [1.0, -1.0]:
		for step: float in [0.9, 1.6]:
			var cand := spot + side * s * step
			var nav := _nav()
			if nav:
				var snapped := nav.closest(cand)
				if Vector2(snapped.x - cand.x, snapped.z - cand.z).length() > 0.4:
					continue
				cand = snapped
			if brain.clear_view(cand + Vector3(0, 1.55, 0), threat, space):
				out.append([cand, s])
				break
	if out.is_empty():
		return []
	return out[brain.rng.randi() % out.size()]


## Best spot to fight from. threat: where it thinks you are (eye height).
## Returns {pos, peek (Vector3 or INF), side, score}.
func fight_spot(threat: Vector3, pref_range: float, current: Vector3, last_peek: Vector3, under_fire := false) -> Dictionary:
	var me := brain.player.global_position
	var nav := _nav()
	var best := {"pos": Vector3.INF, "peek": Vector3.INF, "side": 0.0, "score": -INF}
	var cands: Array[Vector3] = []
	if current != Vector3.INF:
		cands.append(current)
	cands.append(me)
	for r: float in ([1.5, 3.0, 4.5] if under_fire else [3.0, 6.0, 10.0, 14.0]):
		var n := 10
		for k in n:
			var a := TAU * (float(k) + brain.rng.randf() * 0.5) / float(n)
			var c := me + Vector3(cos(a), 0, sin(a)) * r
			if nav:
				c = nav.closest(c)
			if c.y > 0.6 or c.distance_to(me) > r + 2.0:
				continue
			cands.append(c)
	var tflat := Vector3(threat.x, 0, threat.z)
	var car_spots := _car_spots(threat, me, 6.0 if under_fire else 18.0)
	cands.append_array(car_spots)
	for c in cands:
		var d := Vector3(c.x, 0, c.z).distance_to(tflat)
		if d < 4.0 or brain.in_gas(c):
			continue
		var score := 0.0
		var peek := Vector3.INF
		var side := 0.0
		var covered := hidden(threat, c, 1.4)
		if covered:
			var pk := peek_from(c, threat)
			if not pk.is_empty():
				score += 40.0 + 40.0
				peek = pk[0]
				side = pk[1]
			else:
				score += 20.0
		elif hidden(threat, c, 0.9):
			score += 15.0 + 30.0      # crouch for cover, stand up to shoot
			peek = c
		else:
			score += 20.0             # open, with a shot (we checked the threat isn't hidden)
		score += 20.0 * clampf(1.0 - absf(d - pref_range) / maxf(pref_range, 1.0), 0.0, 1.0)
		var travel := c.distance_to(me)
		if under_fire and travel > 4.5:
			continue                   # mid-trade: only cover a step or two away
		score -= (45.0 if under_fire else 20.0) * clampf(travel / (5.0 if under_fire else 14.0), 0.0, 1.0)
		if travel > 2.0:
			score -= 15.0 * _path_exposure(me, c, threat)
		if last_peek != Vector3.INF and c.distance_to(last_peek) > 3.0:
			score += 10.0
		if current != Vector3.INF and c.distance_to(current) < 0.8:
			score += 8.0
		if car_spots.has(c) and (covered or peek != Vector3.INF):
			score += float(brain.cfg_f("car_cover_bonus", 0.0))   # a car is solid, wide cover
		score += brain.rng.randf() * float(brain.cfg_f("position_noise", 4.0))
		if score > float(best.score):
			best = {"pos": c, "peek": peek, "side": side, "score": score}
	return best


## Spots tucked behind parked cars (the side away from the threat): middle, and by
## the nose and the tail for peeking round. Only cars within `reach` of us.
func _car_spots(threat: Vector3, me: Vector3, reach: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if brain.cfg_f("car_cover_bonus", 0.0) <= 0.0:
		return out
	for cc in brain.arena.cars.values():
		var car: Car = cc
		if car.driver != 0 or car.global_transform.basis.y.y < 0.7 or car.global_position.distance_to(me) > reach:
			continue
		var b := car.global_transform.basis
		var side := b.x if b.x.dot(car.global_position - threat) > 0.0 else -b.x
		side.y = 0.0
		var along := Vector3(b.z.x, 0, b.z.z).normalized()
		for k: float in [0.0, -1.0, 1.0]:
			var spot := car.global_position + side.normalized() * (car.shape.width * 0.5 + 0.6) + along * k * car.shape.length * 0.38
			spot.y = me.y
			out.append(spot)
	return out


## Share of the walk from a to b that the threat can see (3 samples).
func _path_exposure(a: Vector3, b: Vector3, threat: Vector3) -> float:
	var space := brain.player.get_world_3d().direct_space_state
	var seen := 0
	for t: float in [0.33, 0.66, 1.0]:
		var p := a.lerp(b, t) + Vector3(0, 1.3, 0)
		if brain.clear_view(threat, p, space):
			seen += 1
	return float(seen) / 3.0


## Somewhere to hide and heal: hidden from the threat even standing if possible,
## close, not toward them, not through their line of fire.
func retreat_spot(threat: Vector3, opp_pos: Vector3) -> Vector3:
	var me := brain.player.global_position
	var nav := _nav()
	var away := me - opp_pos
	away.y = 0.0
	away = away.normalized()
	var best := Vector3.INF
	var best_cost := INF
	for r: float in [2.5, 5.0, 8.0, 12.0, 16.0]:
		for k in 14:
			var a := TAU * float(k) / 14.0
			var cand := me + Vector3(cos(a), 0, sin(a)) * r
			if nav:
				cand = nav.closest(cand)
			if cand.distance_to(me) > r + 2.0 or absf(cand.y - me.y) > 1.5 or brain.in_gas(cand):
				continue
			var crouch_only := false
			if not hidden(threat, cand, 1.5):
				if not hidden(threat, cand, 0.9):
					continue
				crouch_only = true
			var dir := cand - me
			dir.y = 0.0
			var cost := dir.length() - dir.normalized().dot(away) * 3.0
			cost += _path_exposure(me, cand, threat) * 6.0
			if crouch_only:
				cost += 3.0
			if cand.distance_to(opp_pos) < me.distance_to(opp_pos) * 0.75:
				cost += 12.0
			if cost < best_cost:
				best_cost = cost
				best = cand
		if best != Vector3.INF and r >= 5.0:
			break
	return best


## Pitch (radians) to throw a grenade so it lands near target, or NAN.
## Uses the same throw as the player (Player._throw_velocity) and the grenade's
## real flight (Grenades.predict). Lowest arc that lands within tolerance.
func throw_pitch(yaw: float, target: Vector3, tolerance: float) -> float:
	var pl := brain.player
	var space := pl.get_world_3d().direct_space_state
	var t: Dictionary = Data.tables.grenades.throw
	var origin := pl._throw_origin()
	var best := NAN
	var best_err := INF
	var pitch := deg_to_rad(-30.0)
	while pitch < deg_to_rad(55.0):
		var dir := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
		var right := dir.cross(Vector3.UP).normalized()
		dir = dir.rotated(right, deg_to_rad(float(t.get("upward_angle_deg", 12.0))))
		var vel := dir * float(t.speed_m_s) + Vector3(pl.velocity.x, 0, pl.velocity.z)
		var pts: PackedVector3Array = brain.arena.grenades.predict(space, origin, vel, 4.0, [pl.get_rid()])
		var land := pts[pts.size() - 1]
		var err := Vector2(land.x - target.x, land.z - target.z).length()
		if err < best_err:
			best_err = err
			best = pitch
		if err < tolerance * 0.5:
			break
		pitch += deg_to_rad(2.5)
	return best if best_err <= tolerance else NAN
