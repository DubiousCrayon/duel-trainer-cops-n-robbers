class_name Blast
## The maths of a frag or flash going off (numbers in data/grenades.json). Kept apart from
## grenades.gd so it can be tested without a match.


## Frag damage at distance d: full within inner_m, falling to min_damage at radius_m.
static func frag_damage(g: Dictionary, d: float) -> int:
	var r := float(g.radius_m)
	if d > r:
		return 0
	var inner := float(g.get("inner_m", 1.5))
	var k := clampf((d - inner) / maxf(0.01, r - inner), 0.0, 1.0)
	return int(round(lerpf(float(g.damage), float(g.get("min_damage", 0)), k)))


## Seconds a flash blinds someone d metres away with a clear line to it. facing: dot of
## where they look with the direction to the flash (1 = straight at it, -1 = away).
static func flash_blind(g: Dictionary, d: float, facing: float) -> float:
	var r := float(g.radius_m)
	if d > r:
		return 0.0
	var near := 1.0 - d / r
	var face_k := lerpf(float(g.get("behind_mult", 0.2)), 1.0, clampf(facing + 0.2, 0.0, 1.0))
	var blind := minf(float(g.blind_s) * near * 1.3 * face_k, float(g.blind_s))
	return blind if blind >= float(g.get("min_blind_s", 0.6)) else 0.0


## Seconds of ringing ears d metres from a flash (walls don't stop the sound).
static func flash_deafen(g: Dictionary, d: float) -> float:
	var r := float(g.radius_m)
	if d > r:
		return 0.0
	return float(g.get("deafen_s", 3.0)) * clampf((1.0 - d / r) * 1.4, 0.0, 1.0)
