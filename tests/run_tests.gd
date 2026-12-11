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
	eq(h.plate_block_reason(), "Vest is broken", "broken vest can't be plated (unverified rule)")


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
	eq(u.block_reason("plate", true, false), "Vest is broken", "plate blocked on broken vest")
	h.setup(data.tables.armor, "heavy")
	h.apply_damage(30)
	check(u.start("plate", true, false), "plate while moving")
	_run(u, 1.4, true, true, false)
	eq(h.armor, 95, "plate +1 segment, jumping doesn't cancel")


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
