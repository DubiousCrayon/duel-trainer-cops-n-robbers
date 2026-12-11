class_name ExitDamage
extends RefCounted
## Damage for bailing out of a moving car.
## Below safe_speed_fraction of that car's top speed: no damage.
## At or above lethal_speed_fraction: enough to kill (health + full armor).
## In between: rises along a curve (curve_exponent > 1 = gentle at first, steep near the top).


static func damage(speed_kmh: float, top_speed_kmh: float, cfg: Dictionary, lethal_amount: int) -> int:
	if top_speed_kmh <= 0.0:
		return 0
	var frac := speed_kmh / top_speed_kmh
	var safe := float(cfg.get("safe_speed_fraction", 0.3))
	var lethal := float(cfg.get("lethal_speed_fraction", 0.85))
	if frac <= safe:
		return 0
	if frac >= lethal:
		return lethal_amount
	var t := (frac - safe) / (lethal - safe)
	return int(round(pow(t, float(cfg.get("curve_exponent", 1.6))) * lethal_amount))
