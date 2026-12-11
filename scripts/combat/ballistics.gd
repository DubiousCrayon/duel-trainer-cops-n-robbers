class_name Ballistics
extends RefCounted
## Pure damage/spread math, shared by both players. No scene or network code here,
## so it can be unit-tested and is identical on host and client.


## Damage of ONE bullet (or one shotgun pellet) at a distance.
## Full damage up to the gun's full_range, then stepped drop-off, rounded down.
static func damage_at(w: Dictionary, distance_m: float, headshot: bool, headshot_mult: float = 1.5, min_damage: int = 1) -> int:
	var mult := falloff_mult(w, distance_m)
	if headshot:
		mult *= headshot_mult
	return maxi(min_damage, int(floor(float(w.damage) * mult + 0.0001)))


static func falloff_mult(w: Dictionary, distance_m: float) -> float:
	var full := float(w.full_range)
	if distance_m <= full:
		return 1.0
	var stretch := float(w.get("falloff_stretch", 1.0))
	for step in w.get("falloff_steps", []):
		if distance_m <= full + float(step.extra_m) * stretch:
			return float(step.mult)
	return float(w.get("falloff_beyond", 0.25))


## Cone half-angle in degrees for the next shot.
## stance: "aim", "stand", "crouch", "move", "jump"
## bloom: 0..1, how far sustained fire has pushed spread from min to max.
static func spread_degrees(w: Dictionary, stance: String, bloom: float, raw_to_deg: float, first_person_ads := false) -> float:
	var profile: Dictionary = w.get("spread", {})
	if not profile.has(stance):
		stance = "stand"
	var range_: Array = profile.get(stance, [0, 0])
	if first_person_ads:
		bloom = 0.0
	var raw := lerpf(float(range_[0]), float(range_[1]), clampf(bloom, 0.0, 1.0))
	return raw * raw_to_deg


## Seconds between shots.
static func shot_interval(w: Dictionary) -> float:
	return 60.0 / maxf(1.0, float(w.rpm))


## Where to aim to hit a target moving at constant velocity (ignores bullet drop).
## Returns the aim point; useful for bots and the shooting-range "lead" trainer.
static func lead_point(shooter: Vector3, target: Vector3, target_vel: Vector3, bullet_speed: float) -> Vector3:
	var to_t := target - shooter
	var a := target_vel.dot(target_vel) - bullet_speed * bullet_speed
	var b := 2.0 * to_t.dot(target_vel)
	var c := to_t.dot(to_t)
	var t := 0.0
	if absf(a) < 0.0001:
		t = -c / b if absf(b) > 0.0001 else 0.0
	else:
		var disc := b * b - 4.0 * a * c
		if disc < 0.0:
			return target
		var s := sqrt(disc)
		var t1 := (-b - s) / (2.0 * a)
		var t2 := (-b + s) / (2.0 * a)
		t = t1 if t1 > 0.0 else t2
	return target + target_vel * maxf(t, 0.0)
