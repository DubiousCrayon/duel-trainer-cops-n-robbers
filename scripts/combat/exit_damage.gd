class_name ExitDamage
extends RefCounted
## Damage for bailing out of a moving car, by the car's actual speed.
## Measured on the rental: 87 km/h -> 42, 116 km/h -> 73, which fits
## damage = k * kmh^2 (k ~ 0.0055). So any car above ~135 km/h is lethal
## without armor, and slow exits (below min_speed_kmh) do nothing.


static func damage(speed_kmh: float, cfg: Dictionary) -> int:
	if speed_kmh <= float(cfg.get("min_speed_kmh", 25.0)):
		return 0
	return int(round(float(cfg.get("k_per_kmh2", 0.0055)) * speed_kmh * speed_kmh))
