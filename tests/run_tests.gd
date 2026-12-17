extends SceneTree
## Headless unit tests for the rules that must be exact.
## Run:  godot --headless --path . -s tests/run_tests.gd

var _fails := 0
var _count := 0
var data


func _init() -> void:
	data = load("res://scripts/autoload/data.gd").new()
	_test_data()
	_test_damage_falloff()
	_test_armor()
	_test_items()
	_test_exit_damage()
	_test_match_rules()
	_test_loadout()
	_test_weapon_state()
	_test_hit_test()
	_test_car_model()
	_test_bushes()
	_test_car_shape()
	_test_sound_cues()
	_test_gun_models()
	_test_audio_files()
	_test_bots()
	_test_kits()
	_test_match_stats()
	_test_vest_colours()
	_test_grenades()
	data.free()
	print("\n%d checks, %d failed" % [_count, _fails])
	quit(1 if _fails > 0 else 0)


func check(cond: bool, what: String) -> void:
	_count += 1
	if not cond:
		_fails += 1
		print("FAIL: " + what)


func eq(a, b, what: String) -> void:
	check(a == b, "%s (got %s, expected %s)" % [what, str(a), str(b)])


func _test_data() -> void:
	eq(data.weapon_ids().size(), 17, "17 guns loaded")
	eq(data.weapon_ids("secondary").size(), 3, "3 pistols")
	eq(data.vehicle_ids().size(), 8, "8 cars incl. rental")
	var w: Dictionary = data.weapon("kl545", 3)
	eq(int(w.mag), 45, "KL-545 Mk3 mag")
	eq(int(w.full_range), 50, "KL-545 Mk3 full range")
	eq(data.weapon("lm249", 1).mk, 2, "LM 249 falls back to Mk2 (only tier)")
	eq(float(data.weapon("kl545", 1).falloff_stretch), 1.0, "Mk1 no falloff stretch")
	check(float(data.weapon("kl545", 2).falloff_stretch) > 1.0, "Mk2 stretches falloff")
	var phys: Dictionary = data.vehicle_physics("fukurou_tensa")
	check(absf(data.vehicle_physics("fukurou_spark").top_speed_kmh - 115.5) < 0.01, "rental 27 -> ~115 km/h (measured)")
	check(phys.top_speed_kmh > 115.5, "Tensa a bit faster than the rental")
	eq(data.fingerprint().length(), 8, "fingerprint")


func _test_damage_falloff() -> void:
	var drm: Dictionary = data.weapon("drm14", 1)
	eq(Ballistics.damage_at(drm, 10, false), 34, "DRM-14 body at 10 m")
	eq(Ballistics.damage_at(drm, 10, true), 51, "DRM-14 headshot = floor(34*1.5)")
	eq(Ballistics.damage_at(drm, 95, false), 34, "DRM-14 full damage at exactly 95 m")
	eq(Ballistics.damage_at(drm, 100, false), 25, "DRM-14 first step: floor(34*0.75)")
	var sg: Dictionary = data.weapon("harris500", 1)
	eq(Ballistics.damage_at(sg, 5, false), 9, "shotgun pellet close")
	eq(Ballistics.damage_at(sg, 50, false), 1, "shotgun pellet at 50 m = 1 (matches game)")
	var mk1: Dictionary = data.weapon("kl545", 1)
	var mk2: Dictionary = data.weapon("kl545", 2)
	check(Ballistics.damage_at(mk2, 72, false) > Ballistics.damage_at(mk1, 72, false), "Mk2 hits harder at mid range")
	var aim_spread := Ballistics.spread_degrees(drm, "aim", 0.0, 0.573)
	var jump_spread := Ballistics.spread_degrees(drm, "jump", 0.0, 0.573)
	check(aim_spread < jump_spread / 20.0, "aiming far tighter than jumping")
	eq(Ballistics.spread_degrees(drm, "stand", 1.0, 0.573, true), Ballistics.spread_degrees(drm, "stand", 0.0, 0.573, true), "first-person ADS ignores bloom")
	var lead := Ballistics.lead_point(Vector3.ZERO, Vector3(0, 0, -100), Vector3(10, 0, 0), 400.0)
	check(lead.x > 2.0 and lead.x < 3.0, "lead ~2.5 m ahead of a 10 m/s target at 100 m (400 m/s)")


func _test_armor() -> void:
	var h := HealthState.new()
	h.setup(data.tables.armor, "heavy")
	eq(h.armor, 100, "heavy vest 100")
	h.apply_damage(30)
	eq([h.hp, h.armor], [100, 70], "armor soaks first")
	h.apply_damage(80)
	eq([h.hp, h.armor], [90, 0], "overflow goes to health")
	h.setup(data.tables.armor, "heavy")
	var total := 0
	while not h.is_dead():
		h.apply_damage(1)
		total += 1
	eq(total, 200, "100 health + 100 armor to kill")
	h.setup(data.tables.armor, "heavy")
	h.apply_damage(20, true)
	eq([h.hp, h.armor], [80, 100], "gas ignores armor")
	h.setup(data.tables.armor, "bastion")
	h.apply_damage(40)
	eq(h.armor, 95, "bastion takes 25% less (40 -> 30)")
	h.setup(data.tables.armor, "medium")
	eq(h.plate_block_reason(), "Armor is full", "no plate on full vest")
	h.apply_damage(30)
	check(h.restore_plate(1), "plate restores")
	eq(h.armor, 45, "one segment = +25")
	h.apply_damage(200)
	h.setup(data.tables.armor, "light")
	h.apply_damage(25)
	eq(h.plate_block_reason(), "", "a broken vest can be plated")
	check(h.restore_plate(1) and h.armor == 25, "plating a broken vest gives +25")


func _test_items() -> void:
	var h := HealthState.new()
	h.setup(data.tables.armor, "heavy")
	var u := ItemUser.new()
	u.setup(h, data.tables.consumables.items, {"afak": 1, "painkillers": 2, "injector_legendary": 1, "plate": 2})
	eq(u.block_reason("afak", false, false), "Health is full", "can't heal at full")
	h.apply_damage(150)
	eq(h.hp, 50, "setup 50 hp")
	eq(u.block_reason("afak", true, false), "Stand still", "AFAK needs standing still")
	eq(u.block_reason("afak", true, true), "", "AFAK fine in a moving car")
	check(u.start("afak", false, false), "AFAK starts")
	_run(u, 2.0, false, true, false)
	eq(u.is_using(), false, "jump cancels AFAK")
	eq(h.hp, 50, "cancelled AFAK heals nothing")
	check(u.start("painkillers", true, false), "painkillers while moving")
	_run(u, 1.9, true, false, false)
	eq(h.hp, 75, "painkillers +25 after 1.8 s")
	eq(u.block_reason("painkillers", false, false), "Cooldown", "painkiller cooldown")
	_run(u, 3.1, false, false, false)
	eq(u.block_reason("painkillers", false, false), "", "cooldown over")
	check(u.start("injector_legendary", true, false), "injector starts")
	_run(u, 0.9 + 1.0, true, false, false)
	check(h.hp >= 90 and h.hp <= 92, "legendary injector ~16/s (hp %d)" % h.hp)
	_run(u, 5.0, true, false, false)
	eq(h.hp, 100, "injector caps at max")
	eq(u.block_reason("plate", true, false), "", "plate works on a broken vest")
	h.setup(data.tables.armor, "heavy")
	h.apply_damage(30)
	check(u.start("plate", true, false), "plate while moving")
	_run(u, 1.45, true, true, false)
	eq(h.armor, 70, "first plate also holsters the gun (1.3 + 0.2 s)")
	_run(u, 0.1, true, true, false)
	eq(h.armor, 95, "plate +1 segment, jumping doesn't cancel")
	check(u.is_busy() and not u.is_using(), "plates chain: waiting the gap")
	_run(u, 0.3 + 1.15, false, false, false)
	eq(h.armor, 95, "chained plate has no holster time but still 1.3 s")
	_run(u, 0.2, false, false, false)
	eq(h.armor, 100, "second plate fills the vest (capped)")
	eq(u.is_busy(), false, "chain stops when the vest is full")
	eq(int(u.counts.plate), 0, "two plates used")
	h.apply_damage(60)
	u.counts.plate = 3
	check(u.start("plate", false, false), "plate again")
	_run(u, 1.6, false, false, false)
	u.cancel("fired")
	eq(u.is_busy(), false, "cancel stops the chain")
	eq(h.armor, 65, "only one plate landed before the cancel")


func _run(u: ItemUser, seconds: float, moving: bool, jump_first: bool, in_vehicle: bool) -> void:
	var dt := 1.0 / 60.0
	var t := 0.0
	var first := true
	while t < seconds:
		u.tick(dt, moving, jump_first and first, in_vehicle)
		first = false
		t += dt


func _test_exit_damage() -> void:
	var cfg: Dictionary = data.tables.tuning.vehicle.exit_damage
	eq(ExitDamage.damage(10, cfg), 0, "slow bail = no damage")
	eq(ExitDamage.damage(87, cfg), 42, "87 km/h = 42 (measured)")
	eq(ExitDamage.damage(116, cfg), 74, "116 km/h ~ 73 (measured)")
	check(ExitDamage.damage(150, cfg) >= 100, "fast cars at full speed are lethal without armor")


func _test_match_rules() -> void:
	var r := MatchRules.new()
	r.setup({"mode": "rounds", "rounds_to_win": 2}, [1, 2])
	var e: Dictionary = r.on_kill(1, 2)
	check(e.round_over and not e.match_over and e.winner == 1, "round 1 to P1")
	e = r.on_kill(2, 2)
	check(e.winner == 1, "self-kill scores for opponent")
	check(e.match_over, "P1 wins 2-0")
	r.setup({"mode": "kills", "kills_to_win": 3}, [1, 2])
	r.on_kill(1, 2)
	r.on_kill(2, 1)
	e = r.on_kill(1, 2)
	check(not e.round_over and not e.match_over, "kills mode continues")
	e = r.on_kill(1, 2)
	check(e.match_over and e.winner == 1, "P1 reaches 3 kills")
	r.setup({"mode": "kills"}, [1, 2])
	r.on_kill(1, 2)
	r.on_kill(2, 1)
	e = r.on_time_up()
	check(e.match_over and e.winner == 0, "time up with tie = draw")
	# You (robber) against three AIs (cop): a round ends when a whole side is down.
	var sides := {1: "robber", 11: "cop", 12: "cop", 13: "cop"}
	r.setup({"mode": "rounds", "rounds_to_win": 2}, [1, 11, 12, 13], sides)
	e = r.on_kill(1, 11)
	check(not e.round_over, "1 of 3 AIs down: round goes on")
	r.on_kill(1, 12)
	e = r.on_kill(1, 13)
	check(e.round_over and e.winner_side == "robber" and e.winner == 1, "all 3 AIs down: your round")
	r.new_round()
	e = r.on_kill(12, 1)
	check(e.round_over and e.winner_side == "cop", "you down: their round")
	eq([r.side_score("robber"), r.side_score("cop")], [1, 1], "side scores 1-1")
	eq([int(r.scores[11].rounds), int(r.scores[13].rounds)], [1, 1], "every AI on the side gets the round")
	r.new_round()
	e = r.on_kill(1, 1)
	check(e.round_over and e.winner_side == "cop" and e.match_over, "self-kill gives the round to the other side")
	r.setup({"mode": "kills", "kills_to_win": 3}, [1, 11, 12], {1: "cop", 11: "robber", 12: "robber"})
	r.on_kill(11, 1)
	r.on_kill(12, 1)
	e = r.on_kill(1, 11)
	check(not e.match_over, "kills mode: 2 vs 1")
	e = r.on_kill(11, 1)
	check(e.match_over and e.winner_side == "robber", "team kills add up to the goal")


func _test_loadout() -> void:
	var bad := {"primary": "laser", "primary_mk": 3, "secondary": "kl545", "vest": "heavy", "vehicle": "royal_j",
		"items": {"painkillers": 50, "plate": 50}, "grenades": {"smoke": 9, "gas": 9}}
	var l := Loadout.sanitize(bad, data, {"max_heal_items": 4, "max_plates": 2, "max_grenades": 3})
	eq(l.primary, "kl545", "unknown gun replaced with default")
	eq(l.secondary, "dp9", "rifle not allowed as secondary")
	eq(int(l.items.painkillers), 4, "heal items capped")
	eq(int(l.items.plate), 2, "plates capped")
	eq(int(l.grenades.smoke) + int(l.grenades.get("gas", 0)), 3, "grenades capped")
	var lm := Loadout.sanitize({"primary": "lm249", "primary_mk": 1}, data, {})
	eq(int(lm.primary_mk), 2, "LM 249 forced to Mk2")
	# Utility: 4 slots, any mix of healing, plates and grenades.
	var many := Loadout.sanitize({"items": {"painkillers": 2, "afak": 1, "plate": 3, "injector_epic": 1},
		"grenades": {"smoke": 1, "gas": 1}}, data, {})
	eq(many.slots.size(), 4, "4 utility slots")
	eq(many.items.size() + many.grenades.size(), 4, "only 4 different utility items kept")
	var mixed := Loadout.sanitize({"items": {"plate": 2}, "grenades": {"smoke": 1, "gas": 2},
		"slots": ["gas", "", "plate", "smoke"]}, data, {})
	eq(mixed.slots, ["gas", "", "plate", "smoke"], "slot order and gaps kept")
	eq([int(mixed.grenades.gas), int(mixed.grenades.smoke)], [2, 1], "two grenade slots")
	var nades := Loadout.sanitize({"grenades": {"smoke": 2, "gas": 2}, "slots": ["smoke", "gas"]}, data, {"max_grenades": 3})
	eq(int(nades.grenades.smoke) + int(nades.grenades.get("gas", 0)), 3, "grenade total still capped across slots")
	var junk := Loadout.sanitize({"items": {"plate": 1}, "slots": ["laser", "plate", "plate", 5]}, data, {})
	eq(junk.slots, ["", "plate", "", ""], "unknown or repeated slot entries dropped")
	for side in ["cop", "robber"]:
		for k: Dictionary in data.kits(side):
			var kl: Dictionary = k.get("items", {}).duplicate()
			kl.merge(k.get("grenades", {}))
			check(kl.size() <= 4, "kit %s fits in 4 utility slots" % k.id)


func _test_weapon_state() -> void:
	var w := WeaponState.new()
	w.setup(data.weapon("pdw90", 1), 2)
	eq([w.mag, w.reserve], [50, 100], "PDW90 mag 50 + 2 spare")
	var dt := 1.0 / 60.0
	var shots := 0
	var t := 0.0
	while t < 1.0:
		shots += w.tick(dt, true)
		t += dt
	check(shots >= 14 and shots <= 15, "857 rpm = 14-15 shots in 1 s at 60 fps (got %d)" % shots)
	var k1 := w.recoil_kick()
	check(k1.y > 0.9 and k1.y < 1.2, "SMG kick ~1 deg (2x the clip measurement, raised in play-testing)")
	var total := 0.0
	var no_side := true
	var w2 := WeaponState.new()
	w2.setup(data.weapon("pdw90", 1), 2)
	while w2.mag > 0:
		if w2.tick(dt, true) > 0:
			var k := w2.recoil_kick()
			total += k.y
			no_side = no_side and absf(k.x) < 0.0001
	check(total > 38.0 and total < 48.0, "SMG climbs ~43 deg over the mag (got %.1f)" % total)
	check(no_side, "no horizontal recoil")
	while w.mag > 0:
		w.tick(dt, true)
	eq(w.is_reloading(), false, "auto-reload waits a moment")
	var waited := 0
	while not w.is_reloading() and waited < 60:
		w.tick(dt, false)
		waited += 1
	check(waited >= 10 and waited <= 14, "auto-reload starts ~0.2 s after empty (%d frames)" % waited)
	t = dt
	while w.is_reloading():
		w.tick(dt, false)
		t += dt
	check(absf(t - 2.6) < 0.05, "PDW90 reload 2.6 s (measured) got %.2f" % t)
	eq(w.mag, 50, "mag refilled")
	var semi := WeaponState.new()
	semi.setup(data.weapon("drm14", 1), 1)
	var s1 := 0
	for i in 60:
		s1 += semi.tick(dt, true)
	eq(s1, 1, "semi-auto fires once per click")
	semi.on_draw()
	eq(semi.tick(dt, false) + semi.tick(dt, true), 0, "can't fire during draw time")
	var a := WeaponState._wobble(7)
	eq(a, WeaponState._wobble(7), "recoil wobble pattern is fixed")


func _test_hit_test() -> void:
	var feet := Vector3(0, 0, -10)
	var body := HitTest.segment_vs_player(Vector3(0, 1.0, 0), Vector3(0, 1.0, -20), feet, 1.85)
	check(not body.is_empty() and not body.head, "body hit at chest height")
	check(absf(body.point.z - (-10 + 0.32)) < 0.02, "hit on the front of the body")
	var head := HitTest.segment_vs_player(Vector3(0, 1.7, 0), Vector3(0, 1.7, -20), feet, 1.85)
	check(not head.is_empty() and head.head, "headshot at 1.7 m")
	var over := HitTest.segment_vs_player(Vector3(0, 2.2, 0), Vector3(0, 2.2, -20), feet, 1.85)
	check(over.is_empty(), "miss over the head")
	var crouch := HitTest.segment_vs_player(Vector3(0, 1.6, 0), Vector3(0, 1.6, -20), feet, 1.25)
	check(crouch.is_empty(), "shot at standing chest height misses a crouched player")
	var side := HitTest.segment_vs_player(Vector3(0.5, 1.0, 0), Vector3(0.5, 1.0, -20), feet, 1.85)
	check(side.is_empty(), "0.5 m to the side misses")


## Drive the pure car model, turning its velocity as the car yaws (what physics does for the real car).
func _drive(p: Dictionary, s: Dictionary, seconds: float, throttle: float, steer: float, handbrake := false, driven := true) -> Dictionary:
	var dt := 1.0 / 60.0
	var out := {"t": 0.0, "dist": 0.0, "heading": 0.0, "max_slip": 0.0, "min_speed": INF, "t100": -1.0}
	var t := 0.0
	while t < seconds - 0.0001:
		s = CarModel.step(p, s, throttle, steer, handbrake, driven, true, dt)
		var a := float(s.yaw_rate) * dt
		var f := float(s.fwd)
		var l := float(s.lat)
		s.fwd = f * cos(a) - l * sin(a)
		s.lat = l * cos(a) + f * sin(a)
		out.heading += a
		var sp := Vector2(float(s.fwd), float(s.lat)).length()
		out.dist += sp * dt
		out.min_speed = minf(out.min_speed, sp)
		if sp > 1.0:
			out.max_slip = maxf(out.max_slip, absf(rad_to_deg(atan2(float(s.lat), absf(float(s.fwd))))))
		if out.t100 < 0.0 and sp * 3.6 >= 100.0:
			out.t100 = t + dt
		t += dt
	out.state = s
	out.speed_kmh = Vector2(float(s.fwd), float(s.lat)).length() * 3.6
	return out


func _test_car_model() -> void:
	var p := CarModel.params(data.vehicle_physics("fukurou_spark"), data.tables.tuning.vehicle)
	var r := _drive(p, {"fwd": 0.0, "lat": 0.0, "yaw_rate": 0.0}, 25.0, 1.0, 0.0)
	check(absf(float(r.t100) - 6.2) < 0.35, "rental 0-100 km/h ~6.2 s (got %.2f)" % r.t100)
	check(absf(float(r.speed_kmh) - 115.5) < 3.0, "rental top speed ~115 km/h (got %.1f)" % r.speed_kmh)
	var b := _drive(p, {"fwd": 115.0 / 3.6, "lat": 0.0, "yaw_rate": 0.0}, 5.0, -1.0, 0.0)
	check(b.dist > 48.0 and b.dist < 62.0, "brakes from top speed in ~55 m (got %.1f)" % b.dist)
	check(float(b.state.fwd) <= 0.0, "braked to a stop then reverses")
	var d := _drive(p, {"fwd": 95.0 / 3.6, "lat": 0.0, "yaw_rate": 0.0}, 1.0, 1.0, 1.0)
	var loss := 1.0 - float(d.min_speed) * 3.6 / 95.0
	check(loss > 0.15 and loss < 0.4, "full-lock turn at 95 km/h loses 25-35%% speed (got %d%%)" % int(loss * 100))
	check(d.max_slip > 15.0 and d.max_slip < 80.0, "hard turn slides 20-60 deg (got %.0f)" % d.max_slip)
	check(rad_to_deg(-float(d.heading)) > 60.0, "turns right >60 deg in 1 s at speed (got %.0f)" % rad_to_deg(-float(d.heading)))
	var hb := _drive(p, {"fwd": 70.0 / 3.6, "lat": 0.0, "yaw_rate": 0.0}, 0.8, 0.5, 1.0, true)
	check(hb.max_slip > d.max_slip * 0.8, "handbrake slides at least as much (%.0f)" % hb.max_slip)
	var slow := _drive(p, {"fwd": 20.0 / 3.6, "lat": 0.0, "yaw_rate": 0.0}, 2.0, 0.3, -1.0)
	var radius: float = slow.dist / maxf(0.01, absf(float(slow.heading)))
	check(radius > 4.5 and radius < 9.0, "slow full-lock turn radius ~5-8 m (got %.1f)" % radius)
	check(slow.max_slip < 15.0, "slow turns grip (slip %.0f)" % slow.max_slip)
	var parked := _drive(p, {"fwd": 5.0, "lat": 0.0, "yaw_rate": 0.0}, 1.0, 0.0, 0.0, false, false)
	check(absf(float(parked.state.fwd)) < 0.01, "empty car stops within ~0.8 s")
	var fast := CarModel.params(data.vehicle_physics("longhorn_wild"), data.tables.tuning.vehicle)
	check(float(fast.vmax) > float(p.vmax) * 1.4, "fast cars are much faster than the rental")


func _test_bushes() -> void:
	var bushes: Array[AABB] = [AABB(Vector3(-1.5, 0, -1), Vector3(3, 1.3, 2))]
	var inside := Vector3(0, 0.8, 0)
	var outside := Vector3(10, 1.5, 0)
	check(WorldKit.bushes_hide(bushes, outside, inside), "someone in a bush is hidden from outside")
	check(not WorldKit.bushes_hide(bushes, inside, outside), "from inside a bush you see out")
	check(WorldKit.bushes_hide(bushes, Vector3(-10, 1.0, 0), Vector3(10, 1.0, 0)), "a bush between two people hides the nameplate")
	check(not WorldKit.bushes_hide(bushes, Vector3(-10, 2.0, 0), Vector3(10, 2.0, 0)), "you can see over a bush")


func _test_car_shape() -> void:
	var head := CarShape.SEAT + Vector3(0, 1.0 - 0.17, 0)
	eq(CarShape.bullet_hit_local(Vector3(0, 1.2, -10), head).is_empty(), true, "shoot the driver through the windscreen")
	eq(CarShape.bullet_hit_local(Vector3(-10, head.y, head.z), head).is_empty(), true, "shoot the driver through the side window")
	eq(CarShape.bullet_hit_local(Vector3(0, 1.1, 10), Vector3(0, 1.1, 0)).is_empty(), true, "shoot through the rear hatch glass")
	eq(str(CarShape.bullet_hit_local(Vector3(-10, 1.37, 0.2), Vector3(0, 1.37, 0.2)).get("part", "")), "roof", "above the side window is solid")
	eq(str(CarShape.bullet_hit_local(Vector3(-10, 0.6, 0), Vector3(0, 0.6, 0)).get("part", "")), "body", "doors stop bullets")
	eq(str(CarShape.bullet_hit_local(Vector3(-10, 1.1, 1.5), Vector3(10, 1.1, 1.5)).get("part", "")), "pillar", "thick rear pillar stops bullets")
	eq(str(CarShape.bullet_hit_local(Vector3(-10, 1.1, 0.56), Vector3(10, 1.1, 0.56)).get("part", "")), "pillar", "door pillar stops bullets")
	eq(CarShape.bullet_hit_local(Vector3(-10, 0.15, 0), Vector3(10, 0.15, 0)).is_empty(), true, "shoot under the car")
	eq(str(CarShape.bullet_hit_local(Vector3(-10, 0.2, 1.3), Vector3(10, 0.2, 1.3)).get("part", "")), "wheel", "wheels stop bullets")
	# Every model: the driver can be shot through the windscreen and the side window, the
	# doors and roof stop bullets, the seat is inside and the door spot is outside.
	for vid: String in CarShape.PROFILES:
		var sh := CarShape.of(vid)
		var h := sh.seat + Vector3(0, 0.83, 0)
		check(h.y > sh.belt + 0.08 and h.y < sh.roof_y - 0.05, "%s: driver's head is between window line and roof" % vid)
		check(sh.hit_local(Vector3(sh.seat.x, h.y + 0.1, -20), h).is_empty(), "%s: shoot the driver through the windscreen" % vid)
		check(sh.hit_local(Vector3(-20, h.y, h.z), h).is_empty(), "%s: shoot the driver through the side window" % vid)
		eq(str(sh.hit_local(Vector3(-20, (sh.belt + sh.clearance) * 0.5, h.z), Vector3(0, (sh.belt + sh.clearance) * 0.5, h.z)).get("part", "")), "body", "%s: doors stop bullets" % vid)
		eq(str(sh.hit_local(Vector3(0, 20, h.z + 0.2), Vector3(0, 0, h.z + 0.2)).get("part", "")), "roof", "%s: roof over the driver" % vid)
		check(absf(sh.seat.x) < sh.width * 0.5 - 0.2 and absf(sh.seat.z) < sh.length * 0.5, "%s: seat inside the car" % vid)
		check(absf(sh.door.x) > sh.width * 0.5 + 0.3, "%s: door spot outside the body" % vid)
		check(sh.windshield_base_z < sh.roof_front_z and sh.roof_front_z < sh.roof_back_z and sh.b_pillar_z < sh.c_pillar_z, "%s: glass in order" % vid)
	check(CarShape.of("longhorn_van").hit_local(Vector3(0, 1.5, 20), Vector3(0, 1.5, 0)).size() > 0, "van: solid back doors")
	check(CarShape.of("longhorn_titan").height > CarShape.of("buletti_soltempra").height + 0.6, "pickup stands far taller than the supercar")
	# Engine revs climb through each gear and drop at a shift.
	var r1 := CarModel.engine_rev(0.13, 5)
	var r2 := CarModel.engine_rev(0.14, 5)
	check(r2.y == r1.y + 1.0 and r2.x < r1.x, "engine revs drop when it shifts up")
	check(GameAudio.stream("car/engine_buletti_soltempra_idle") != null, "the supercar has its own idle recording")
	check(CarModel.engine_mix(0.0) == 0.0 and CarModel.engine_mix(1.0) == 1.0, "idle-to-driving crossfade spans 0..1")
	check(absf(CarModel.engine_volume_db(-30.0, -15.0, 0.0) + 30.0) < 0.01, "standing still: only the idle hum")
	check(absf(CarModel.engine_volume_db(-30.0, -15.0, 1.0) + 15.0) < 0.01, "moving: full engine volume")
	var vol_prev := -100.0
	var vol_ok := true
	for i in 11:
		var v := CarModel.engine_volume_db(-30.0, -15.0, i / 10.0)
		vol_ok = vol_ok and v >= vol_prev
		vol_prev = v
	check(vol_ok, "engine swells steadily from hum to full")
	check(CarModel.engine_rev(1.0, 5).x > 0.95 and int(CarModel.engine_rev(1.0, 5).y) == 4, "top speed: top gear, near the redline")


func _test_sound_cues() -> void:
	var ear := Vector3.ZERO
	# Camera yaw 0 looks down -Z.
	check(absf(SoundCues.screen_angle(0.0, ear, Vector3(0, 0, -10))) < 0.01, "sound ahead -> top of ring")
	check(absf(SoundCues.screen_angle(0.0, ear, Vector3(10, 0, 0)) - PI * 0.5) < 0.01, "sound to the right -> right")
	check(absf(SoundCues.screen_angle(0.0, ear, Vector3(-10, 0, 0)) + PI * 0.5) < 0.01, "sound to the left -> left")
	check(absf(absf(SoundCues.screen_angle(0.0, ear, Vector3(0, 0, 10))) - PI) < 0.01, "sound behind -> bottom")
	check(absf(SoundCues.screen_angle(PI * 0.5, ear, Vector3(-10, 0, 0))) < 0.01, "turned left, sound on the left is ahead")
	eq(SoundCues.strength(ear, Vector3(0, 0, 20), 14.0), 0.0, "out of earshot")
	check(absf(SoundCues.strength(ear, Vector3(0, 0, 7), 14.0) - 0.5) < 0.001, "half way = half strength")


func _test_gun_models() -> void:
	for id in data.weapon_ids():
		var st: Dictionary = data.weapon(id, 1)
		check(GunModel.available(st), "%s has a model file" % id)
		var g := GunModel.new(st)
		var target := GunModel.drawn_length(st)
		check(absf((g.butt.position.z - g.muzzle.position.z) - target) < 0.02, "%s is %.2f m long" % [id, target])
		check(g.muzzle.position.z < -0.03, "%s muzzle is in front of the grip" % id)
		check(g.butt.position.z > 0.0, "%s stock end is behind the grip" % id)
		eq(g.foregrip != null, st["class"] != "pistol", "%s two-handed unless a pistol" % id)
		if g.foregrip:
			check(g.foregrip.position.z < 0.0 and g.foregrip.position.z > g.muzzle.position.z, "%s foregrip between grip and muzzle" % id)
		g.free()


func _test_audio_files() -> void:
	for id in data.weapon_ids():
		var st: Dictionary = data.weapon(id, 1)
		var near := "guns/%s_near" % st.get("sound", "")
		var far := "guns/%s_far" % st.get("sound_far", st.get("sound", ""))
		check(GameAudio.stream(near) != null, "%s has a gunshot (%s)" % [id, near])
		check(GameAudio.stream(far) != null, "%s has a distant gunshot (%s)" % [id, far])
	for k in ["reload/rifle", "reload/pistol", "reload/shotgun", "fx/hit_marker", "fx/hit_head", "fx/kill",
			"fx/impact_concrete", "fx/impact_metal", "fx/impact_body", "fx/tyre_squeal_loop",
			"car/engine_loop", "car/door_open", "car/door_close", "car/crash",
			"fx/frag_explode", "fx/flash_bang", "fx/ear_ring", "fx/nade_bounce", "fx/nade_pin", "fx/nade_hiss"]:
		check(GameAudio.stream(k) != null, "sound %s exists" % k)
	for vid in data.vehicle_ids():
		check(GameAudio.stream("car/engine_" + str(vid)) != null, "%s has its own engine sound" % vid)
		check(CarShape.PROFILES.has(vid), "%s has its own body shape" % vid)
	for i in range(1, GameAudio.STEP_SOUNDS + 1):
		check(GameAudio.stream("steps/step_%d" % i) != null, "footstep %d exists" % i)



func _test_bots() -> void:
	var bots: Dictionary = data.tables.get("bots", {})
	var keys := ["reaction_s", "track_delay_s", "fitts_a", "fitts_b", "flick_noise", "turn_deg_s",
		"spread0_deg", "spread_min_deg", "focus_decay", "track_rate", "recoil_comp", "head_ratio",
		"lead", "skill", "aggression", "tactics", "grenades", "strafe", "heal_below", "hearing"]
	var order := ["easy", "normal", "hard", "expert"]
	for d in order:
		var c: Dictionary = bots.get("difficulties", {}).get(d, {})
		check(not c.is_empty(), "bot difficulty %s exists" % d)
		for k in keys:
			check(c.has(k), "bot %s has %s" % [d, k])
		check(float(c.get("reaction_s", 0)) >= 0.12, "bot %s still takes a moment to react (>= 0.12 s)" % d)
	for i in range(1, order.size()):
		var lo: Dictionary = bots.difficulties[order[i - 1]]
		var hi: Dictionary = bots.difficulties[order[i]]
		check(float(lo.reaction_s) > float(hi.reaction_s), "%s reacts slower than %s" % [order[i - 1], order[i]])
		check(float(lo.spread_min_deg) > float(hi.spread_min_deg), "%s aims looser than %s" % [order[i - 1], order[i]])
		check(float(lo.fitts_b) > float(hi.fitts_b), "%s flicks slower than %s" % [order[i - 1], order[i]])
	# Every level drives; better drivers see you sooner, aim further ahead, slow down
	# more for the final run at you and keep correcting later.
	for d in order:
		var dc: Dictionary = bots.difficulties[d].get("driving", {})
		check(bool(bots.difficulties[d].drives) and not dc.is_empty(), "bot %s drives" % d)
	for i in range(1, order.size()):
		var lo: Dictionary = bots.difficulties[order[i - 1]].driving
		var hi: Dictionary = bots.difficulties[order[i]].driving
		check(float(lo.perceive_s) > float(hi.perceive_s), "%s sees your moves later at the wheel" % order[i - 1])
		check(float(lo.lead_cap_s) < float(hi.lead_cap_s), "%s predicts less far ahead" % order[i - 1])
		check(float(lo.ram_kmh) > float(hi.ram_kmh), "%s rams faster (can't follow a dodge)" % order[i - 1])
		check(float(lo.commit_s) > float(hi.commit_s), "%s locks its line earlier" % order[i - 1])
		check(float(lo.noise_deg) > float(hi.noise_deg), "%s steers sloppier" % order[i - 1])
		check(float(lo.mistake) > float(hi.mistake), "%s fumbles more passes" % order[i - 1])
		check(int(lo.ram_tries) <= int(hi.ram_tries), "%s gives up ramming sooner" % order[i - 1])

	# Driving maths.
	check(absf(DriveMath.angle_right(Vector2(0, -1), Vector2(1, 0)) - PI / 2) < 0.001, "angle_right: +x is to the right of -z")
	check(DriveMath.los_rate(Vector2(0, -10), Vector2(1, 0)) > 0.0, "line of sight turns right when the target crosses to the right")
	check(absf(DriveMath.los_rate(Vector2(0, -10), Vector2(0, 3))) < 0.001, "no line-of-sight turn for a target coming straight at us")
	var cpm := {"min_radius": 5.5, "max_yaw": deg_to_rad(95.0)}
	check(absf(DriveMath.turn_reach(cpm, 5.5) - 1.0) < 0.001 and absf(DriveMath.turn_reach(cpm, 30.0) - deg_to_rad(95.0)) < 0.001, "turn reach: v/r, capped")
	check(DriveMath.steer_for(0.5, 0.0, 15.0, cpm) > 0.0 and DriveMath.steer_for(-0.5, 0.0, 15.0, cpm) < 0.0, "steers toward the error")
	check(DriveMath.steer_for(0.1, 1.5, 15.0, cpm) < DriveMath.steer_for(0.1, 0.0, 15.0, cpm), "already turning: steers less (no overshoot)")
	check(absf(DriveMath.brake_distance(20.0, 0.0, 10.0) - 20.0) < 0.001, "brake distance v^2/2a")
	check(DriveMath.corner_speed(10.0, 0.0, 10.0) == INF and DriveMath.corner_speed(5.0, 5.0, 10.0) < 8.0, "corner speed: straight is unlimited, tight bend is slow")
	check(DriveMath.dodge_reach(0.2, 0.2) == 0.0 and absf(DriveMath.dodge_reach(1.2, 0.2) - (0.5 * 30 * pow(6.13 / 30, 2) + 6.13 * (1.0 - 6.13 / 30))) < 0.01, "dodge reach: nothing before reacting, then sprint")
	var ic := DriveMath.intercept(Vector2.ZERO, Vector2(0, -1), 10.0, 10.0, 1.6, Vector2(0, -20), Vector2(5, 0), 1.5)
	check(ic.y > 1.0 and absf(ic.z + 20.0) < 0.01 and ic.x > 1.5, "intercept leads a crossing target")
	var ic0 := DriveMath.intercept(Vector2.ZERO, Vector2(0, -1), 10.0, 10.0, 1.6, Vector2(0, -20), Vector2(5, 0), 0.0)
	check(absf(ic0.y) < 0.001, "no lead when it doesn't trust your movement")
	var behind := DriveMath.intercept(Vector2.ZERO, Vector2(0, -1), 10.0, 10.0, 1.6, Vector2(0, 20), Vector2.ZERO, 1.0)
	check(behind.x > DriveMath.intercept(Vector2.ZERO, Vector2(0, -1), 10.0, 10.0, 1.6, Vector2(0, -20), Vector2.ZERO, 1.0).x + 1.0, "turning round costs time")
	var wmax := 0.0
	for k in 200:
		wmax = maxf(wmax, absf(DriveMath.wobble(k * 0.05, 3.0)))
	check(wmax <= 1.0 and wmax > 0.2, "steering wander stays in -1..1")
	# Ram planner: tries fixed controls with the real car physics.
	var rp := CarModel.params({"top_speed_kmh": 115.0, "zero_to_100_s": 9.0, "steer_grip": 0.5}, {})
	var still := [DriveMath.person_path(Vector2(0, -12), Vector2.ZERO, Vector2.ZERO, 0.2, 0.05, 24)]
	var one := PackedFloat32Array([1.0])
	var ahead := DriveMath.plan_ram(rp, Vector2.ZERO, 0.0, 10.0, 0.0, 0.0, still, one, 1.25, 2.55, false, 0.05, 24)
	check(absf(ahead.x) <= 0.31 and ahead.z <= 0.0, "planner: straight at someone standing ahead, and hits")
	var right := [DriveMath.person_path(Vector2(4, -12), Vector2.ZERO, Vector2.ZERO, 0.2, 0.05, 24)]
	var pr := DriveMath.plan_ram(rp, Vector2.ZERO, 0.0, 10.0, 0.0, 0.0, right, one, 1.25, 2.55, false, 0.05, 24)
	check(pr.x > 0.0 and pr.z <= 0.0, "planner: steers right to hit someone ahead and to the right")
	var runner := [DriveMath.person_path(Vector2(0, -10), Vector2(6, 0), Vector2(6, 0), 0.0, 0.05, 24)]
	var prun := DriveMath.plan_ram(rp, Vector2.ZERO, 0.0, 10.0, 0.0, 0.0, runner, one, 1.25, 2.55, false, 0.05, 24)
	check(prun.x > 0.0, "planner: leads someone sprinting to the right")
	var walled := DriveMath.person_path(Vector2(0, -10), Vector2.ZERO, Vector2(-6, 0), 0.0, 0.05, 24, 1.0)
	check(walled[23].distance_to(Vector2(0, -10)) <= 1.001, "a wall stops the escape")
	check(DriveMath.box_miss(Vector2.ZERO, 0.0, Vector2(1.0, -2.0), 1.25, 2.55) <= 0.0 and DriveMath.box_miss(Vector2.ZERO, 0.0, Vector2(2.0, 0.0), 1.25, 2.55) > 0.0, "ram box: inside hits, beside misses")
	for cls in ["rifle", "lmg", "smg", "shotgun", "pistol", "sniper"]:
		check(bots.get("preferred_range_m", {}).has(cls), "bot knows its range with a %s" % cls)
	_test_bot_aim(bots.difficulties.hard)


## The AI's flick: takes time (not a snap), lands near the target, then settles on it.
func _test_bot_aim(cfg: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var view := Vector2.ZERO
	var aim := BotAim.new(cfg, rng)
	var want := Vector2(deg_to_rad(60.0), 0.0)     # target 60 degrees to the right
	var width := atan(0.5 / 20.0)                  # a body at 20 m
	var dt := 1.0 / 60.0
	var t := 0.0
	var first_close := -1.0
	while t < 2.0:
		view = aim.update(dt, view, Vector2.ZERO, want, width, {})
		t += dt
		var err := rad_to_deg((view - want).length())
		if first_close < 0.0 and err < 3.0:
			first_close = t
	var final_err := rad_to_deg((view - want).length())
	check(first_close > 0.1, "bot flick takes time, not a snap (%.2f s)" % first_close)
	check(first_close > 0.0 and first_close < 0.8, "bot flick lands near the target quickly (%.2f s)" % first_close)
	check(final_err < float(cfg.spread0_deg) * 2.0, "bot aim settles on the target (%.2f deg)" % final_err)
	check(aim.mode == "track", "bot aim ends up tracking")


## Every pre-round kit uses real guns, vests, cars and items and fits the default limits
## (so the host never has to trim it).
func _test_kits() -> void:
	var limits: Dictionary = data.match_settings_defaults()
	for side in ["cop", "robber"]:
		var kits: Array = data.kits(side)
		check(kits.size() == 5, "%s has 5 kits" % side)
		for k: Dictionary in kits:
			check(["common", "rare", "legendary"].has(str(k.get("rarity", ""))), "kit %s rarity" % k.id)
			var lo: Dictionary = data.kit_loadout(k)
			check(data.weapon_ids("primary").has(lo.primary), "kit %s primary exists" % k.id)
			check(data.weapon_tiers(lo.primary).has(int(lo.primary_mk)), "kit %s primary Mk exists" % k.id)
			check(data.weapon_ids("secondary").has(lo.secondary), "kit %s secondary exists" % k.id)
			check(data.vest_ids().has(lo.vest), "kit %s vest exists" % k.id)
			check(data.vehicle_ids().has(lo.vehicle), "kit %s car exists" % k.id)
			var clean := Loadout.sanitize(lo, data, limits)
			for bucket in ["items", "grenades"]:
				var want: Dictionary = lo[bucket]
				var got: Dictionary = clean[bucket]
				var same := want.size() == got.size()
				for id in want:
					same = same and int(got.get(id, -1)) == int(want[id])
				check(same, "kit %s %s within limits" % [k.id, bucket])


func _test_match_stats() -> void:
	var st := MatchStats.new()
	st.begin({1: {"name": "A", "side": "cop"}, 2: {"name": "B", "side": "robber"}}, 100.0)
	st.round_started(105.0)
	st.shot(1, 1)
	st.shot(1, 8)                       # a shotgun shot: 8 pellets
	st.hit(1, true)
	st.hit(1, false)
	st.damage(1, 2, 30, "RC 5.56", true, 24.6)
	st.damage(1, 2, 0, "RC 5.56", false, 24.6)   # nothing lost: not counted
	st.item_used(2, "heal")
	st.item_used(2, "plate")
	st.item_used(2, "plate")
	st.grenade(2)
	st.kill(1, 2, 1, 117.0)
	st.round_over(1, 1, 117.5)
	var a: Dictionary = st.players[1]
	var b: Dictionary = st.players[2]
	check(a.shots == 9 and a.hits == 2 and a.headshots == 1, "stats: shots / hits / headshots")
	check(a.damage_dealt == 30 and b.damage_taken == 30, "stats: damage both ways")
	check(a.kills == 1 and b.deaths == 1 and a.rounds_won == 1, "stats: kill, death, round")
	check(is_equal_approx(float(a.longest_kill_m), 24.6), "stats: longest kill from the killing hit")
	check(b.heals_used == 1 and b.plates_used == 2 and b.grenades == 1, "stats: items and grenades")
	var e: Dictionary = st.events[0]
	check(e.weapon == "RC 5.56" and e.headshot and is_equal_approx(float(e.t), 12.0), "stats: kill event details")
	var r: Dictionary = st.rounds[0]
	check(r.winner == 1 and is_equal_approx(float(r.duration_s), 12.5) and r.how.victim == 2, "stats: round entry")
	# Self-kill: a death, no kill, no longest-kill.
	st.round_started(120.0)
	st.kill(2, 2, 2, 121.0)
	check(b.deaths == 2 and b.kills == 0 and st.events[1].weapon == "Self / world", "stats: self-kill")
	var d := st.to_dict(130.0)
	check(is_equal_approx(float(d.duration_s), 30.0) and is_equal_approx(float(d.fight_s), 12.5), "stats: match and fight time")


func _test_vest_colours() -> void:
	# Tile colour follows the plates: 1-2 green, 3 purple, 4 gold, Bastion red.
	eq(UI.vest_rarity("light"), "common", "light vest is green")
	eq(UI.vest_rarity("medium"), "common", "2-plate vest is green")
	eq(UI.vest_rarity("assault"), "rare", "3-plate vest is purple")
	eq(UI.vest_rarity("heavy"), "legendary", "heavy vest is gold")
	eq(UI.vest_rarity("bastion"), "mythic", "Bastion is red")
	check(UI.RARITY.has("mythic"), "red mythic tile colour exists")
	eq(UI.vest_rarity("none"), "none", "no vest is grey")


func _test_grenades() -> void:
	var g: Dictionary = data.tables.grenades.grenades
	for id in ["smoke", "gas", "frag", "flash"]:
		check(g.has(id), "%s grenade exists" % id)
		check(float(g[id].get("sound_m", 0)) > 0.0, "%s grenade is heard" % id)
	var f: Dictionary = g.frag
	eq(Blast.frag_damage(f, 0.5), int(f.damage), "frag: full damage close in")
	eq(Blast.frag_damage(f, float(f.radius_m)), int(f.min_damage), "frag: least damage at the edge")
	eq(Blast.frag_damage(f, float(f.radius_m) + 0.5), 0, "frag: nothing past its radius")
	var mid := Blast.frag_damage(f, (float(f.inner_m) + float(f.radius_m)) * 0.5)
	check(mid < int(f.damage) and mid > int(f.min_damage), "frag: falls off in between (%d)" % mid)
	var fl: Dictionary = g.flash
	check(Blast.flash_blind(fl, 3.0, 1.0) > Blast.flash_blind(fl, 3.0, -1.0), "flash: looking at it is worse than looking away")
	check(Blast.flash_blind(fl, 3.0, 1.0) > Blast.flash_blind(fl, 12.0, 1.0), "flash: closer is worse")
	check(Blast.flash_blind(fl, 2.0, 1.0) >= 3.0, "flash: close and looking at it blinds for seconds")
	eq(Blast.flash_blind(fl, float(fl.radius_m) + 1.0, 1.0), 0.0, "flash: nothing past its radius")
	eq(Blast.flash_blind(fl, 18.0, -1.0), 0.0, "flash: far and looking away does nothing")
	# Sound indicators for every new noise have icons.
	var kinds: Dictionary = data.tables.sounds.kinds
	for k in ["gunshot", "grenade", "explosion", "crash", "tyres"]:
		check(kinds.has(k), "sound kind %s has an icon" % k)
	var cues := SoundCues.new()
	cues._cfg = data.tables.sounds
	check(cues.gun_radius("rifle") > cues.gun_radius("pistol"), "rifles are heard further than pistols")
	cues.emit("gunshot", Vector3(10, 0, 0), 100.0, "gun:7", 1.0, 7)
	eq(cues.heard(Vector3.ZERO, [], 7).size(), 0, "you don't see your own gunshot")
	eq(cues.heard(Vector3.ZERO, [], 3).size(), 1, "the other player sees it")
	cues.free()
