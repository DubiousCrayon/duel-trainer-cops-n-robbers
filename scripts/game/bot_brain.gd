class_name BotBrain
extends Node
## The AI opponent's brain. It runs on the host and "plays" its Player the way a
## person does: it holds buttons (move, sprint, aim, fire, crouch, jump), taps them
## (reload, heal, plates, grenades) and turns the view. The player code then applies
## exactly the same rules as for you: movement speeds, recoil, spread, reloads, item
## use times, grenade arcs.
##
## Built from how shipped shooter bots and studies of human play work (see
## docs/AI.md). Fair by design: it never knows anything a person in its shoes
## wouldn't.
## - Eyes: a clear line only (walls, car bodies, bushes and smoke block it), about a
##   200 degree view. Seeing you is not reacting to you: it notices you after its
##   reaction time (longer at the edge of its view, shorter where it expected you).
##   It judges your movement from what it saw a moment ago (track_delay_s).
## - Ears: gunshots and footsteps (by how you move) put a fuzzy blob on its search map.
## - Hands (BotAim): a Fitts'-law flick onto you, small corrections, then tracking with
##   a slow drift that tightens the longer it stays on you; it pulls down recoil.
## - Head: every 0.25 s it scores its options (utility AI) and sticks with a choice for a
##   moment (no dithering):
##     fight   - who wins the trade? It compares time-to-kill both ways (health+armour,
##               gun damage, fire rate, range). Ahead: it fights; behind: it backs off.
##               It fights from cover when it can: hide, pre-aim, side-step out, shoot,
##               step back; a different corner next time.
##     push    - you're reloading, healing, plating, knocked down or nearly dead.
##     retreat - losing the trade or hurt: to cover (smoke if there's none), then heal.
##     heal    - out of sight long enough: reload, plates, heals.
##     search  - lost you: holds the angle where you vanished for a moment, then hunts
##               the likeliest spots on its search map (BotSearch). Gas to flush you
##               out of a spot it's sure you're hiding in.
## - Every level drives ("driving" in data/bots.json): chases you in its car, rams you, gets out slow enough to
##   take no damage and fights on foot (BotDriver).

var player: Player
var arena: Node
var difficulty := "normal"
var move := Vector2.ZERO           # like the movement keys: x right, y back (camera frame)
var rng := RandomNumberGenerator.new()

var _held := {}
var _tap_frame := {}
var _cfg: Dictionary
var _t := 0.0
var aim: BotAim
var search: BotSearch
var tactics: BotTactics
var _driver: BotDriver
var _was_in_car := false

# ---- perception
var _raw := false                  # clear line to you this frame
var _raw_t := 0.0                  # ...for this long without a break
var _raw_lost := 99.0
var _sees := false                 # noticed you, and you're (just about) still in view
var _notice_need := 0.3
var _seen_t := 0.0                 # since it noticed you
var _unseen_t := 99.0              # since it lost you
var _known := false
var _last_known := Vector3.ZERO
var _last_vel := Vector3.ZERO
var _heard_t := 99.0
var _heard_at := Vector3.ZERO
var _hear_cd := 0.0
var _snaps: Array = []             # [t, pos, vel, reloading, busy, knocked, ehp_frac, crouch]
var _rev_vel := Vector3.ZERO
var _rev_t := 0.0
var _my_ehp_last := -1.0
var _hurt_t := 99.0                # since it last took damage
var _dmg_in_peek := 0.0
var _their_ehp := 1.0              # its estimate of your health share
var _expect := Vector3.INF          # where it's pre-aiming (you appearing there = quick reaction)

# ---- decisions
var _state := "search"
var _state_t := 0.0
var _decide_t := 0.0
var _scores := {}

# ---- fight position and peeking
var _spot := {}
var _spot_t := 0.0
var _phase := ""                   # go | hide | peek | open
var _phase_t := 0.0
var _last_peek := Vector3.INF
var _shoot_window := 1.0

# ---- fire
var _click_wait := 0.0
var _last_mag := -1

# ---- movement
var _path := PackedVector3Array()
var _path_i := 0
var _path_goal := Vector3.INF
var _repath_t := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _crouch := false
var _crouch_t := 0.0
var _stuck_t := 0.0
var _wander := Vector3.INF
var _cover := Vector3.INF
var _cover_t := 0.0
var _dodge_t := 0.0
var _dodge_dir := Vector3.ZERO
var _heal_wait := 0.0
var _search_goal := Vector3.INF
var _search_t := 0.0
var _glance_t := 0.0
var _search_stuck := 0

# ---- grenades
var _nade := {}                    # {kind, target, t, step}
var _nade_cd := 0.0
var _smoke_cd := 0.0
var _smoke_exit := Vector3.INF     # throw smoke here right after getting out of the car
var _still_t := 0.0                # how long you've stood still in its view (gas bait)

var _debug := _debug_every() > 0.0


static func _debug_every() -> float:
	for a in OS.get_cmdline_user_args():
		if a == "--bot-debug":
			return 1.0
		if a.begins_with("--bot-debug="):
			return float(a.trim_prefix("--bot-debug="))
	return 0.0

var _debug_t := 0.0


func _ready() -> void:
	rng.randomize()
	_driver = BotDriver.new(self)
	search = BotSearch.new(self)
	tactics = BotTactics.new(self)
	# Decide before the player reads its buttons this physics frame.
	process_physics_priority = -10


## Held buttons (Player asks).
func pressed(action: String) -> bool:
	return bool(_held.get(action, false))


func just_pressed(action: String) -> bool:
	return int(_tap_frame.get(action, -1)) == Engine.get_physics_frames()


func _hold(action: String) -> void:
	_held[action] = true


func _tap_jump() -> void:
	_tap_frame["jump"] = Engine.get_physics_frames()


func _press(action: String) -> void:
	player.press([action])


## A tactic switch: its own key in bots.json, else on from that tactics level up.
func _flag(key: String, from_level: int) -> bool:
	if _cfg.has(key):
		return bool(_cfg[key])
	return int(_cfg.get("tactics", 1)) >= from_level


func cfg_f(key: String, def: float) -> float:
	return float(_cfg.get(key, def))


## Who it's fighting: the enemy it's already on while they're up, else the nearest one
## still up (you, when it's you against several AIs).
var _target_id := 0


func _opponent() -> Player:
	var cur: Player = arena.players.get(_target_id)
	if cur and not cur.dead and Net.side_of(cur.peer_id) != Net.side_of(player.peer_id):
		return cur
	var best: Player = null
	var best_d := INF
	for id in Net.enemies_of(player.peer_id):
		var p: Player = arena.players.get(id)
		if p == null:
			continue
		var d := p.global_position.distance_to(player.global_position) + (1000.0 if p.dead else 0.0)
		if d < best_d:
			best = p
			best_d = d
	if best == null:
		for p in arena.players.values():
			if p != player:
				best = p
	if best and not best.dead:
		_target_id = best.peer_id
	return best


func _physics_process(delta: float) -> void:
	_held.clear()
	move = Vector2.ZERO
	if player == null or arena == null or player.cam == null:
		return
	_cfg = Data.tables.get("bots", {}).get("difficulties", {}).get(difficulty, {})
	if _cfg.is_empty():
		return
	if aim == null:
		aim = BotAim.new(_cfg, rng)
	aim.cfg = _cfg
	var opp := _opponent()
	if player.dead or not MatchManager.is_fighting() or opp == null:
		_new_life()
		return
	_t += delta
	if player.car:
		if bool(_cfg.get("drives", false)):
			if not _was_in_car:
				_was_in_car = true
				_driver.reset()
			_perceive(delta, opp)
			_driver.drive(delta, opp)
			_debug_print(delta, "drive " + _driver.state)
		else:
			_in_car(delta, opp)
		return
	if _was_in_car:
		_was_in_car = false
		_path = PackedVector3Array()
		if _smoke_exit != Vector3.INF and _has_nade("smoke"):
			_start_throw("smoke", _smoke_exit)
			_smoke_cd = 6.0
		_smoke_exit = Vector3.INF
	if player.knocked:
		return
	_perceive(delta, opp)
	_decide(delta, opp)
	if bool(_cfg.get("drives", false)) and _nade.is_empty() and _go_to_car(delta, opp):
		_debug_print(delta, "to car")
		return
	_act(delta, opp)
	_debug_print(delta, _state + ("/" + _phase if _state == "fight" else ""))


## Dead, between rounds: forget everything about the last life.
func _new_life() -> void:
	_sees = false
	_raw = false
	_raw_t = 0.0
	_seen_t = 0.0
	_unseen_t = 99.0
	_known = false
	_state = "search"
	_state_t = 0.0
	_path = PackedVector3Array()
	_cover = Vector3.INF
	_spot = {}
	_phase = ""
	_nade = {}
	_smoke_exit = Vector3.INF
	_still_t = 0.0
	_snaps.clear()
	_my_ehp_last = -1.0
	_their_ehp = 1.0
	_expect = Vector3.INF
	_search_goal = Vector3.INF
	_last_mag = -1
	if aim:
		aim.reset()
	if search.built and not search.pos.is_empty():
		search.p.fill(1.0 / float(search.p.size()))


func _debug_print(delta: float, what: String) -> void:
	if not _debug:
		return
	_debug_t -= delta
	if _debug_t <= 0.0:
		_debug_t = _debug_every()
		var w := player.current_weapon()
		var hs: HealthState = arena.combat.health.get(player.peer_id)
		print("BOT %s t %.2f pos %s sees %s raw %s state %s mag %s hp %s/%s adv %.2f aim %s %.1f scores %s" % [difficulty, _t,
			player.global_position.snappedf(0.1), _sees, _raw, what,
			w.mag if w else -1, hs.hp if hs else -1, hs.armor if hs else -1, _advantage(_opponent()) if _known else 0.0,
			aim.mode, aim.spread_deg, _scores])


## Expert: you're far away and our car is near, so walk to it and get in.
func _go_to_car(delta: float, opp: Player) -> bool:
	if _sees or _state in ["retreat", "heal"] or player.items_busy():
		return false
	var c := BotDriver.car_to_take(self, opp)
	if c == null:
		return false
	if player.nearest_enterable_car() == c:
		_press("interact")
		return true
	_walk_to(delta, c.door_position(), true)
	return true


# ---------------------------------------------------------------- for BotDriver

func hold(action: String) -> void:
	_hold(action)


func tap(action: String) -> void:
	_press(action)


func knows_where() -> bool:
	return _known


## Where to drive: where it last saw or heard you, else its best guess.
func goal_guess() -> Vector3:
	if _known and _unseen_t < 6.0:
		return _last_known
	var best: Array = search.best_spot(player.global_position)
	if best[0] != Vector3.INF and float(best[1]) > 0.01:
		return best[0]
	if _wander == Vector3.INF or player.global_position.distance_to(_wander) < 8.0:
		_wander = arena.nav.random_point() if arena.nav else player.global_position
	return _wander


func my_ehp() -> float:
	return _ehp(player.peer_id)


## Hurt enough to heal while driving.
func wants_heal() -> bool:
	var hs: HealthState = arena.combat.health.get(player.peer_id)
	return hs != null and _health_frac(player.peer_id) < 0.7 and hs.hp < hs.max_hp and not player.heal_ids().is_empty()


# ---------------------------------------------------------------- senses

func _eye() -> Vector3:
	return player.global_position + Vector3(0, player.current_height() - 0.15, 0)


func _body_point(p: Player, head: bool) -> Vector3:
	var h := p.current_height()
	return p.global_position + Vector3(0, h - 0.13 if head else h * 0.68, 0)


## A clear line for eyes or bullets: no wall, no car body, no bush, no smoke.
## `through` is a car to ignore (the one you're sitting in: we look at the car itself).
func clear_line(a: Vector3, b: Vector3, opp: Player, through: Car = null) -> bool:
	var space := player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = [player.get_rid(), opp.get_rid()]
	if not space.intersect_ray(q).is_empty():
		return false
	return _soft_clear(a, b, through)


## The car someone is driving, or null.
func car_of(peer_id: int) -> Car:
	for c in arena.cars.values():
		if (c as Car).driver == peer_id:
			return c
	return null


## Same, between two points in the world (no people in the way).
func clear_view(a: Vector3, b: Vector3, space: PhysicsDirectSpaceState3D) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = [player.get_rid()]
	if not space.intersect_ray(q).is_empty():
		return false
	return _soft_clear(a, b)


func _soft_clear(a: Vector3, b: Vector3, through: Car = null) -> bool:
	for c in arena.cars.values():
		if c == through or (player.in_vehicle and (c as Car).driver == player.peer_id):
			continue                 # the car you're in / our own car around our eyes
		if not (c as Car).bullet_hit(a, b).is_empty():
			return false
	if a.distance_to(b) > 2.5 and arena.world.hides_nameplate(a, b):
		return false
	if arena.grenades.blocks_view(a, b):
		return false
	return true


func in_gas(at: Vector3) -> bool:
	for c in arena.grenades.clouds:
		if str(c.kind) == "gas" and Vector2(at.x - c.center.x, at.z - c.center.z).length() < float(c.radius) * 1.1:
			return true
	return false


func _gas_center(at: Vector3) -> Vector3:
	for c in arena.grenades.clouds:
		if str(c.kind) == "gas" and Vector2(at.x - c.center.x, at.z - c.center.z).length() < float(c.radius) * 1.1:
			return c.center
	# A live frag it has had time to notice (a reaction time after it was thrown).
	var f: Vector3 = arena.grenades.live_frag_near(at, player.peer_id, cfg_f("reaction_s", 0.3))
	if f != Vector3.INF:
		return f
	return Vector3.INF


## What it saw `ago` seconds back (the newest snapshot that old).
func _snap(ago: float) -> Array:
	var want := _t - ago
	var out: Array = _snaps[0] if not _snaps.is_empty() else []
	for s: Array in _snaps:
		if float(s[0]) <= want:
			out = s
		else:
			break
	return out


func _perceive(delta: float, opp: Player) -> void:
	var eye := _eye()
	var to := opp.global_position - player.global_position
	var dist := to.length()
	var view := player.cam.forward_flat()
	var flat := Vector3(to.x, 0, to.z).normalized()
	# Its view cone (view_deg wide) and how close it simply feels you (feel_m). A car
	# is big and loud: it's noticed from any direction.
	var their_car := car_of(opp.peer_id) if opp.in_vehicle else null
	var in_view := dist < cfg_f("feel_m", 8.0) or player.in_vehicle or their_car != null \
		or view.dot(flat) > cos(deg_to_rad(cfg_f("view_deg", 280.0) * 0.5))
	var raw := false
	# Flashed: blind until the picture comes back.
	if in_view and not opp.dead and not player.is_blind():
		if their_car:
			# You're in a car: seeing the car (roof, nose, tail) is seeing you.
			var cb := their_car.global_transform.basis
			for off: Vector3 in [Vector3(0, 1.2, 0), cb.z * -1.8 + Vector3(0, 0.8, 0), cb.z * 1.8 + Vector3(0, 0.8, 0)]:
				if clear_line(eye, their_car.global_position + off, opp, their_car):
					raw = true
					break
		else:
			raw = clear_line(eye, _body_point(opp, false), opp) or clear_line(eye, _body_point(opp, true), opp)
	_raw = raw
	# What its eyes take in this frame (only used once its reaction time has passed).
	_snaps.append([_t, opp.global_position, opp.velocity, opp.reloading, opp.items_busy(), opp.knocked,
		_health_frac(opp.peer_id), opp.crouching, raw])
	while _snaps.size() > 2 and float(_snaps[1][0]) < _t - 1.5:
		_snaps.pop_front()
	if raw:
		if _raw_t == 0.0:
			_notice_need = _notice_time(opp, view, flat)
		_raw_t += delta
		_raw_lost = 0.0
	else:
		_raw_t = 0.0
		_raw_lost += delta
	# Notice / lose.
	if not _sees:
		if raw and _raw_t >= _notice_need:
			_sees = true
			_seen_t = 0.0
			if _unseen_t > 0.6:
				aim.reset()          # a fresh swing onto you
	elif _raw_lost > 0.3:
		_sees = false
		_unseen_t = 0.0
		_expect = _last_known
		search.seen_at(_last_known, _last_vel)
	if _sees:
		_seen_t += delta
		_known = true
		var td := cfg_f("track_delay_s", 0.15)
		var s := _snap(td)
		if not s.is_empty():
			var v: Vector3 = s[2]
			_last_known = (s[1] as Vector3) + Vector3(v.x, 0, v.z) * td
			_last_vel = v
		var r := _snap(cfg_f("reaction_s", 0.3))
		if not r.is_empty() and bool(r[8]):
			_their_ehp = float(r[6])
		_reversal_check(delta)
	else:
		_unseen_t += delta
		if _unseen_t > 3.0:
			# Out of sight for a while: assume you've been patching up.
			_their_ehp = minf(1.0, _their_ehp + delta * 0.08)
		search.tick(delta, eye, view)
	# Took damage?
	var ehp := _ehp(player.peer_id)
	if _my_ehp_last >= 0.0 and ehp < _my_ehp_last - 0.5:
		_hurt_t = 0.0
		_dmg_in_peek += _my_ehp_last - ehp
		aim.on_hit()
	else:
		_hurt_t += delta
	_my_ehp_last = ehp
	_hear(delta, opp, dist, raw)
	_aggro(delta, opp, dist, raw)


func _notice_time(opp: Player, view: Vector3, flat: Vector3) -> float:
	var t := cfg_f("reaction_s", 0.3)
	# Far out at the side of its view it takes a little longer to notice you.
	var ang := rad_to_deg(acos(clampf(view.dot(flat), -1.0, 1.0)))
	t *= 1.0 + clampf((ang - 45.0) / 90.0, 0.0, 1.0) * 0.3
	# Where it was already looking for you: quicker.
	if _expect != Vector3.INF and opp.global_position.distance_to(_expect) < 4.0 and ang < 25.0:
		t *= 0.75
	# Lost you a moment ago and you're back: it was ready.
	if _unseen_t < 0.8:
		t *= 0.6
	return t * rng.randf_range(0.85, 1.2)


## You switched strafe direction (as it perceives you): its aim gets worse for a moment.
func _reversal_check(delta: float) -> void:
	_rev_t -= delta
	if _rev_t > 0.0:
		return
	_rev_t = 0.2
	var v := Vector3(_last_vel.x, 0, _last_vel.z)
	if v.length() > 1.5 and _rev_vel.length() > 1.5 and v.normalized().dot(_rev_vel.normalized()) < -0.3:
		aim.on_reversal()
	_rev_vel = v


## Aggro radius: inside aggro_m it knows roughly where you are, even through walls
## (refreshed twice a second, a couple of metres off).
var _aggro_t := 0.0


func _aggro(delta: float, opp: Player, dist: float, seen: bool) -> void:
	_aggro_t -= delta
	if seen or opp.dead or _aggro_t > 0.0 or dist > cfg_f("aggro_m", 0.0):
		return
	_aggro_t = 0.5
	_known = true
	var fuzz := 2.0
	var at := opp.global_position + Vector3(rng.randf_range(-fuzz, fuzz), 0, rng.randf_range(-fuzz, fuzz))
	_last_known = at
	_heard_at = at
	_heard_t = 0.0
	if _unseen_t > 0.5:
		_unseen_t = minf(_unseen_t, 1.0)    # keeps it in chase mode
	search.heard_at(at, 3.0, 0.8)


## Ears: gunshots carry far, footsteps by how you move (scaled by "hearing").
func _hear(delta: float, opp: Player, dist: float, seen: bool) -> void:
	_heard_t += delta
	_hear_cd -= delta
	if seen or opp.dead:
		return
	var hearing := cfg_f("hearing", 1.0)
	var radius := 0.0
	var trust := 0.5
	if opp._flash.visible:
		radius = 120.0
		trust = 0.8
	elif opp.moving and not opp.airborne and not opp.in_vehicle:
		var fs: Dictionary = Data.tables.get("sounds", {}).get("sources", {}).get("footsteps", {})
		radius = float(fs.get("walk_m", 14.0))
		if opp.sprinting:
			radius = float(fs.get("sprint_m", 24.0))
		elif opp.crouching:
			radius = float(fs.get("crouch_m", 5.0))
	elif opp.in_vehicle:
		radius = 45.0
		trust = 0.7
	if radius <= 0.0 or dist > radius * hearing:
		return
	_known = true
	_heard_t = 0.0
	var fuzz := dist * 0.08
	_heard_at = opp.global_position + Vector3(rng.randf_range(-fuzz, fuzz), 0, rng.randf_range(-fuzz, fuzz))
	_last_known = _heard_at
	if _hear_cd <= 0.0:
		_hear_cd = 0.4
		search.heard_at(_heard_at, maxf(2.0, dist * 0.12), trust)


# ---------------------------------------------------------------- judging the fight

func _health_frac(id: int) -> float:
	var hs: HealthState = arena.combat.health.get(id)
	if hs == null:
		return 1.0
	return float(hs.hp + hs.armor) / maxf(1.0, float(hs.max_hp + hs.armor_max))


## Health plus what the armour soaks.
func _ehp(id: int) -> float:
	var hs: HealthState = arena.combat.health.get(id)
	if hs == null:
		return 100.0
	return float(hs.hp) + float(hs.armor) / maxf(0.2, hs.armor_damage_mult)


func _max_ehp(id: int) -> float:
	var hs: HealthState = arena.combat.health.get(id)
	if hs == null:
		return 100.0
	return float(hs.max_hp) + float(hs.armor_max) / maxf(0.2, hs.armor_damage_mult)


## Damage per second a gun puts out at a range, with a hit chance.
func _dps(w: WeaponState, dist: float, skill: float) -> float:
	if w == null:
		return 1.0
	var st := w.stats
	var dmg := float(st.get("damage", 20)) * float(st.get("pellets", 1))
	if st.has("full_range"):
		dmg *= Ballistics.falloff_mult(st, dist)
	var rps := float(st.get("rpm", 300.0)) / 60.0
	var cls := _weapon_class(w)
	var hit := skill * clampf(1.3 - dist / 45.0, 0.25, 1.0)
	if cls == "shotgun":
		hit = skill * clampf(1.25 - dist / 14.0, 0.05, 1.0)
	elif cls == "pistol" or cls == "smg":
		hit = skill * clampf(1.25 - dist / 35.0, 0.2, 1.0)
	if w.mag <= 0:
		return dmg * rps * hit * 0.4
	return dmg * rps * hit


## Who wins the trade: (their time to kill me) / (my time to kill them). Above 1: me.
func _advantage(opp: Player) -> float:
	var dist := player.global_position.distance_to(_last_known)
	var mine := _dps(player.current_weapon(), dist, cfg_f("skill", 0.5))
	var theirs := _dps(opp.current_weapon(), dist, 0.5)
	var my_ttk := (_their_ehp * _max_ehp(opp.peer_id)) / maxf(mine, 1.0)
	var their_ttk := _ehp(player.peer_id) / maxf(theirs, 1.0)
	return their_ttk / maxf(my_ttk, 0.01)


static func _logistic(x: float, center: float, k: float) -> float:
	return 1.0 / (1.0 + exp(-k * (x - center)))


func _needs_heal() -> bool:
	var hs: HealthState = arena.combat.health.get(player.peer_id)
	if hs == null:
		return false
	var can_plate := player.plate_id() != "" and hs.plate_block_reason() == ""
	var can_heal := hs.hp < hs.max_hp and not player.heal_ids().is_empty()
	return can_plate or can_heal


## What its eyes told it you were doing (reaction time ago): reloading, using an item, down.
func _they_are_open() -> bool:
	var r := _snap(cfg_f("reaction_s", 0.3))
	if r.is_empty() or not bool(r[8]):
		return false
	return bool(r[3]) or bool(r[4]) or bool(r[5])


# ---------------------------------------------------------------- deciding (utility)

func _decide(delta: float, opp: Player) -> void:
	_state_t += delta
	_decide_t -= delta
	if _decide_t > 0.0:
		return
	_decide_t = 0.25
	var aggr := cfg_f("aggression", 0.5)
	var level := int(_cfg.get("tactics", 1))
	var mine := _health_frac(player.peer_id)
	var dist := player.global_position.distance_to(_last_known)
	var hold_s := 0.5 + 1.0 * (1.0 - aggr)
	var adv := _advantage(opp) if _known else 1.0
	var s := {}
	# Fight: when it's seen you, or only just lost you (hold the angle).
	if _sees or (_known and _unseen_t < hold_s):
		s.fight = 0.35 + 0.6 * _logistic(adv, lerpf(1.3, 0.75, aggr), 5.0)
		if not _sees:
			s.fight *= 0.8
	# Push: you're open, or nearly dead and it has the edge.
	if _known and _unseen_t < 6.0 and bool(_cfg.get("push_when_weak", true)):
		var open := _they_are_open() if _sees else false
		var weak := _their_ehp < 0.35 and adv > 0.9
		if (open or weak) and dist < 40.0:
			s.push = 0.75 + 0.25 * aggr
	# Chase: lost you a moment ago, so it goes straight after you before searching.
	if _known and not _sees and _unseen_t >= hold_s and _unseen_t < cfg_f("chase_s", 8.0) and not s.has("push"):
		s.push = 0.55 + 0.2 * clampf(adv - 1.0, 0.0, 1.0)
	# Retreat: losing the trade, or hurt with healing to use.
	if _sees or _unseen_t < 1.5:
		var behind := 1.0 - _logistic(adv, lerpf(1.0, 0.6, aggr), 6.0)
		var hurt := clampf((cfg_f("heal_below", 0.45) + 0.15 - mine) / 0.4, 0.0, 1.0) if _needs_heal() else 0.0
		if level == 0:
			behind = 0.0               # easy: only runs when hurt
		# Losing the trade only matters once it's taken damage (at full health it closes to
		# its gun's range instead).
		var r := maxf(behind * 0.95 * clampf((0.95 - mine) / 0.35, 0.0, 1.0), hurt)
		var w := player.current_weapon()
		if w and w.mag <= 0 and w.reserve > 0 and dist > 8.0 and _sees:
			r = maxf(r, 0.7)            # empty: reload behind something
		if r > 0.05:
			s.retreat = r
	# Heal: needs it, and it's been out of sight long enough.
	if _needs_heal() and not (_sees and dist < 25.0):
		var need := clampf((0.97 - mine) / 0.5, 0.0, 1.0)
		var safe := clampf((_unseen_t - 0.6) / 1.5, 0.0, 1.0) if not _sees else 0.2
		if _state == "retreat" and _cover != Vector3.INF and player.global_position.distance_to(_cover) < 1.2:
			safe = 1.0
		s.heal = need * safe * 0.95
	# Search: lost you.
	if not _sees:
		s.search = 0.4
	# Stick with the current choice a bit (and fully during short commitments).
	if s.has(_state):
		s[_state] = float(s[_state]) * 1.2
		if _state == "heal" and player.items_busy() and not (_sees and dist < 18.0) and _hurt_t > 0.5:
			s[_state] = 10.0
		if _state == "retreat" and _state_t < 0.8:
			s[_state] = float(s[_state]) + 0.3
	var best := "search"
	var bs := -1.0
	for k: String in s:
		if float(s[k]) > bs:
			bs = float(s[k])
			best = k
	_scores = s
	if best != _state:
		_state = best
		_state_t = 0.0
		_cover = Vector3.INF
		if best != "fight":
			_phase = ""
		if best == "heal" and player.items_busy() == false:
			_heal_wait = 0.0


# ---------------------------------------------------------------- doing

func _act(delta: float, opp: Player) -> void:
	_nade_cd -= delta
	_smoke_cd -= delta
	_dodge_cars(delta, opp)
	var w := player.current_weapon()
	if player.equipped == "" and not player.items_busy() and _nade.is_empty():
		_press("weapon_primary")
	_manage_weapons(opp)
	_maybe_gas_seen(delta, opp)
	_maybe_flash()
	if not _nade.is_empty():
		_throwing(delta)
		return
	match _state:
		"fight":
			_fight(delta, opp, false)
		"push":
			_fight(delta, opp, true)
		"retreat":
			_retreat(delta, opp)
		"heal":
			_heal(delta, opp)
		_:
			_search(delta, opp)
	# Out of gas clouds, whatever it's doing.
	var gc := _gas_center(player.global_position)
	if gc != Vector3.INF and _dodge_t <= 0.0:
		var away := player.global_position - gc
		away.y = 0.0
		if away.length() < 0.2:
			away = Vector3(1, 0, 0)
		_steer(away.normalized(), not _sees)


## Pistol when the main gun runs dry mid-fight; reload when it's quiet.
func _manage_weapons(_opp: Player) -> void:
	var w := player.current_weapon()
	if w == null or player.items_busy() or not _nade.is_empty():
		return
	var prim: WeaponState = player.weapons.get("primary")
	var sec: WeaponState = player.weapons.get("secondary")
	if player.equipped == "primary" and w.mag <= 0:
		var close := player.global_position.distance_to(_last_known) < 22.0
		if sec and sec.mag > 0 and _sees and close and bool(_cfg.get("swap_to_pistol", false)):
			_press("weapon_secondary")
			return
		if w.reserve <= 0 and not w.infinite_reserve and sec:
			_press("weapon_secondary")
			return
	if player.equipped == "secondary" and prim and (prim.mag > 0 or prim.reserve > 0) and not _sees and _unseen_t > 0.8:
		_press("weapon_primary")
		return
	# Top up the magazine when nobody's around (not mid-fight with rounds left).
	var mag_max := int(w.stats.get("mag", 30))
	if not w.is_reloading() and w.mag < mag_max:
		var quiet := not _sees and _unseen_t > cfg_f("reload_safe_s", 1.5)
		if w.mag <= 0 or (quiet and w.mag <= int(mag_max * 0.6)) or (quiet and _unseen_t > 4.0):
			_press("reload")


# ---------------------------------------------------------------- fight / push

func _fight(delta: float, opp: Player, push: bool) -> void:
	var w := player.current_weapon()
	var me := player.global_position
	var dist := me.distance_to(_last_known)
	var cls := _weapon_class(w)
	var pref := float(Data.tables.bots.get("preferred_range_m", {}).get(cls, 18.0))
	var level := 1 if _flag("use_cover", 1) else 0
	_phase_t += delta
	if _sees:
		_aim_and_shoot(delta, opp, w, dist, cls)
		_crouch_t -= delta
		if _crouch_t <= 0.0:
			_crouch_t = rng.randf_range(0.6, 2.0)
			_crouch = dist > 10.0 and rng.randf() < cfg_f("crouch_chance", 0.0)
		if _crouch and _phase != "peek":
			_hold("crouch")
	else:
		# Close: pre-aim where you were last seen, sights up. Far: sprint after you.
		if dist < 22.0 or not push:
			_pre_aim(delta, _last_known)
			if cls != "shotgun":
				_hold("aim")
		_maybe_gas(opp)
	if _dodge_t > 0.0:
		return
	var to := _last_known - me
	to.y = 0.0
	var side := Vector3(-to.z, 0, to.x).normalized()
	if push:
		# Rush them (sprint while they can't see it), strafing when in view.
		_strafe_tick(delta, dist)
		var goal := _last_known
		_walk_to(delta, goal, not _sees and dist > 6.0, side * _strafe * (0.6 if _sees else 0.0))
		return
	if level >= 1:
		_spot_t -= delta
		if _spot.is_empty() or _spot_t <= 0.0:
			_spot_t = rng.randf_range(0.8, 1.4)
			var threat := _last_known + Vector3(0, 1.6, 0)
			var cur: Vector3 = _spot.get("pos", Vector3.INF)
			var pick := tactics.fight_spot(threat, pref, cur, _last_peek, _sees and _raw)
			if pick.pos != Vector3.INF and (cur == Vector3.INF or (pick.pos as Vector3).distance_to(cur) > 0.8):
				_spot = pick
				_phase = "go"
				_phase_t = 0.0
			elif pick.pos != Vector3.INF:
				_spot.peek = pick.peek
	if _spot.is_empty() or level == 0:
		_duel_move(delta, dist, pref, cls, side, to)
		return
	var spot: Vector3 = _spot.pos
	var peek: Vector3 = _spot.peek
	var at_spot := Vector2(spot.x - me.x, spot.z - me.z).length() < 0.7
	match _phase:
		"go":
			if at_spot:
				_phase = "hide" if peek != Vector3.INF and peek.distance_to(spot) > 0.3 else "open"
				_phase_t = 0.0
				_shoot_window = rng.randf_range(0.7, 1.5) * (1.0 + cfg_f("aggression", 0.5))
				_hide_for = rng.randf_range(0.25, 0.9) * (1.6 - cfg_f("aggression", 0.5))
			else:
				_walk_to(delta, spot, not _sees and spot.distance_to(me) > 6.0, side * _strafe * 0.3 if _sees else Vector3.ZERO)
				if _sees:
					_strafe_tick(delta, dist)
		"hide":
			# Behind cover: reload, wait a moment (not the same rhythm every time), then peek.
			if not at_spot:
				_walk_to(delta, spot, false)
			if _phase_t >= _hide_for and not (w and w.is_reloading()):
				_phase = "peek"
				_phase_t = 0.0
				_dmg_in_peek = 0.0
		"peek":
			_walk_to(delta, peek, false)
			var exposed_long := _sees and _seen_t > _shoot_window
			var hurt_bad := _dmg_in_peek > 30.0 and _their_ehp > 0.3
			var dry := w != null and w.mag <= 0
			var nothing := _phase_t > 1.6 and not _sees
			if exposed_long or hurt_bad or dry or nothing:
				_last_peek = peek
				_phase = "hide"
				_phase_t = 0.0
				_hide_for = rng.randf_range(0.3, 1.1) * (1.6 - cfg_f("aggression", 0.5))
				_shoot_window = rng.randf_range(0.6, 1.5) * (1.0 + cfg_f("aggression", 0.5))
				_spot_t = minf(_spot_t, 0.3)    # maybe a new corner next time
		_:
			# "open": no cover here, duel from this spot.
			_duel_move(delta, dist, pref, cls, side, to)


var _hide_for := 0.5


## Fighting in the open: keep the gun's range and strafe unpredictably (a-d-a-d with
## uneven timing, sometimes the same way twice).
func _duel_move(delta: float, dist: float, pref: float, cls: String, side: Vector3, to: Vector3) -> void:
	_strafe_tick(delta, dist)
	var fwd := to.normalized()
	var radial := 0.0
	if not _sees or dist > pref * 1.3:
		_walk_to(delta, _last_known, not _sees and dist > 12.0, side * _strafe * 0.5)
		return
	if dist < pref * 0.6 and cls != "shotgun":
		radial = -0.7
	elif dist > pref * 1.1:
		radial = 0.4
	_steer(fwd * radial + side * _strafe, false)


func _strafe_tick(delta: float, dist: float) -> void:
	_strafe_t -= delta
	if _strafe_t > 0.0:
		return
	var quick := clampf(1.0 - dist / 40.0, 0.0, 1.0)
	_strafe_t = rng.randf_range(0.25, 0.7) * lerpf(1.0, 0.6, quick) * lerpf(1.2, 0.8, cfg_f("strafe", 0.5))
	if rng.randf() > cfg_f("strafe", 0.5):
		_strafe = 0.0
	elif rng.randf() < 0.3 and _strafe != 0.0:
		pass                            # same way again
	else:
		_strafe = -signf(_strafe) if _strafe != 0.0 else (-1.0 if rng.randf() < 0.5 else 1.0)
	if _strafe != 0.0 and rng.randf() < cfg_f("jump_chance", 0.0) and dist < 15.0:
		_tap_jump()


# ---------------------------------------------------------------- aiming and shooting

func _weapon_class(w: WeaponState) -> String:
	if w == null:
		return "rifle"
	if str(w.stats.get("id", "")) == "sr_reaper":
		return "sniper"
	return str(w.stats.get("class", "rifle"))


func _aim_and_shoot(delta: float, opp: Player, w: WeaponState, dist: float, cls: String) -> void:
	var cam_pos := player.cam.camera.global_position
	var h := opp.current_height()
	var base := _last_known
	# Head or chest: the head only once its aim is steady enough for the small target.
	var head_deg := rad_to_deg(atan(0.11 / maxf(dist, 1.0))) * 2.0
	var head := aim.mode == "track" and aim.spread_deg < head_deg * cfg_f("head_ratio", 0.0)
	var target := base + Vector3(0, h - 0.13 if head else h * 0.68, 0)
	# Lead by the bullet's flight time (from the motion it perceived).
	var speed := float(w.stats.get("bullet_speed", 600.0)) if w else 600.0
	var flight := cam_pos.distance_to(target) / maxf(50.0, speed)
	target += Vector3(_last_vel.x, 0, _last_vel.z) * flight * cfg_f("lead", 0.8)
	var dir := target - cam_pos
	var want := BotAim.angles(dir)
	var width := atan(0.5 / maxf(dist, 1.0))
	var perp := (_last_vel - dir.normalized() * _last_vel.dot(dir.normalized())).length()
	var ctx := {"target_ang_speed": rad_to_deg(perp / maxf(dist, 1.0)), "self_moving": player.moving}
	var v := aim.update(delta, Vector2(player.cam.yaw, player.cam.pitch), player.cam.recoil, want, width, ctx)
	player.cam.yaw = v.x
	player.cam.pitch = v.y
	var ads := (cls != "shotgun" or dist > 6.0) and dist > cfg_f("ads_min_m", 0.0)
	if ads:
		_hold("aim")
	_expect = Vector3.INF
	if w == null or w.is_reloading() or player.items_busy() or not _raw:
		return
	# Fire only with the crosshair on the body (or head) as it sees it.
	var fwd := -player.cam.camera.global_transform.basis.z
	var off := fwd.angle_to(dir.normalized())
	var half := 0.11 if head else 0.26
	var tol := maxf(atan(half / maxf(dist, 1.0)), deg_to_rad(0.3)) * cfg_f("fire_tol_mult", 1.0)
	if cls == "shotgun":
		tol = maxf(tol, deg_to_rad(2.0))
		if dist > float(_cfg.get("shotgun_max_m", 16.0)):
			return
	_click_wait -= delta
	if off > tol:
		return
	if str(w.stats.get("fire_mode", "auto")) == "semi":
		# Tap, let go, tap again at a human clicking pace.
		if _click_wait <= 0.0:
			_hold("fire")
			_click_wait = maxf(60.0 / maxf(1.0, float(w.stats.get("rpm", 300.0))), cfg_f("click_s", 0.14) * rng.randf_range(0.9, 1.25))
		return
	_hold("fire")


func _pre_aim(delta: float, point: Vector3) -> void:
	var cam_pos := player.cam.camera.global_position
	var target := point + Vector3(0, 1.55, 0)
	if cam_pos.distance_to(target) < 1.0:
		return
	var want := BotAim.angles(target - cam_pos)
	var view := Vector2(player.cam.yaw, player.cam.pitch)
	var d := BotAim._wrap(want - view)
	var cap := deg_to_rad(cfg_f("turn_deg_s", 500.0)) * 0.6 * delta
	var step := d * clampf(delta * 8.0, 0.0, 1.0)
	if step.length() > cap:
		step = step.normalized() * cap
	player.cam.yaw = wrapf(view.x + step.x, -PI, PI)
	player.cam.pitch = clampf(view.y + step.y, deg_to_rad(-60.0), deg_to_rad(50.0))
	_expect = point


func _look_toward(delta: float, point: Vector3) -> void:
	var cam_pos := player.cam.camera.global_position
	var dir := point - cam_pos
	if dir.length() < 0.5:
		return
	var want := BotAim.angles(dir)
	want.y = clampf(want.y, -0.3, 0.3)
	var view := Vector2(player.cam.yaw, player.cam.pitch)
	var d := BotAim._wrap(want - view)
	var cap := deg_to_rad(cfg_f("turn_deg_s", 500.0)) * 0.5 * delta
	var step := d * clampf(delta * 6.0, 0.0, 1.0)
	if step.length() > cap:
		step = step.normalized() * cap
	player.cam.yaw = wrapf(view.x + step.x, -PI, PI)
	player.cam.pitch = view.y + step.y


# ---------------------------------------------------------------- retreat and heal

func _retreat(delta: float, opp: Player) -> void:
	var threat := _last_known + Vector3(0, 1.6, 0)
	_cover_t -= delta
	if _cover == Vector3.INF or (_cover_t <= 0.0 and not tactics.hidden(threat, _cover, 1.0)):
		_cover = tactics.retreat_spot(threat, _last_known)
		_cover_t = 0.6
	if _cover == Vector3.INF:
		# Nowhere to hide: smoke between us if it can, else fight it out.
		if _sees and _smoke_cd <= 0.0 and _has_nade("smoke") and _nade_level() >= 1:
			var me := player.global_position
			var mid := me.lerp(_last_known, clampf(5.0 / maxf(me.distance_to(_last_known), 1.0), 0.15, 0.5))
			_start_throw("smoke", mid)
			_smoke_cd = 6.0
			return
		_fight(delta, opp, false)
		return
	# Shoot back while backing off if it has a line.
	if _sees and _seen_t > 0.1:
		_aim_and_shoot(delta, opp, player.current_weapon(), player.global_position.distance_to(_last_known),
			_weapon_class(player.current_weapon()))
	var flat := Vector2(_cover.x - player.global_position.x, _cover.z - player.global_position.z).length()
	if flat > 0.6:
		if not _sees:
			_pre_aim(delta, _last_known)
		_walk_to(delta, _cover, not _sees)
	else:
		_hold("crouch")
		_pre_aim(delta, _last_known)


func _heal(delta: float, _opp: Player) -> void:
	_pre_aim(delta, _last_known)
	_hold("crouch")
	var w := player.current_weapon()
	if w and not w.is_reloading() and w.mag < int(w.stats.get("mag", 30)) and not player.items_busy() \
			and (w.reserve > 0 or w.infinite_reserve):
		_press("reload")
		return
	if w and w.is_reloading():
		return
	if player.items_busy():
		return
	_heal_wait -= delta
	if _heal_wait > 0.0:
		return
	_heal_wait = 0.3
	var hs: HealthState = arena.combat.health.get(player.peer_id)
	if hs and player.plate_id() != "" and hs.plate_block_reason() == "":
		_press("slot_plate")
	elif hs and hs.hp < hs.max_hp and not player.heal_ids().is_empty():
		_press("slot_heal")


# ---------------------------------------------------------------- search

func _search(delta: float, opp: Player) -> void:
	var me := player.global_position
	_search_t -= delta
	var use_map := _flag("use_map", 1) and search.ready()
	if use_map:
		var reached := _search_goal != Vector3.INF and (Vector2(_search_goal.x - me.x, _search_goal.z - me.z).length() < 2.0 \
			or (_path_goal == _search_goal and not _path.is_empty() and _path_i >= _path.size()))
		var unreachable := _search_goal != Vector3.INF and not _path.is_empty() and _path_goal == _search_goal \
			and _path[_path.size() - 1].distance_to(_search_goal) > 2.5
		if reached or unreachable or _search_stuck >= 2:
			search.clear_around(_search_goal, 3.5)    # been there (or can't get there): not there
			_search_stuck = 0
			_search_t = 0.0
		if _search_goal == Vector3.INF or _search_t <= 0.0:
			_search_t = 1.0
			var best: Array = search.best_spot(me)
			_search_goal = best[0]
	else:
		if _known and me.distance_to(_last_known) > 2.0:
			_search_goal = _last_known
		else:
			_known = false
			if _wander == Vector3.INF or me.distance_to(_wander) < 2.0:
				_wander = arena.nav.random_point() if arena.nav else me
			_search_goal = _wander
	if _search_goal == Vector3.INF:
		_search_goal = arena.nav.random_point() if arena.nav else me
	_maybe_gas(opp)
	if not _nade.is_empty():
		return
	var fresh := _heard_t < 0.6
	var near := me.distance_to(_search_goal) < 22.0
	if fresh:
		_pre_aim(delta, _heard_at)
	else:
		# Glance at the likeliest spot now and then; otherwise look where it walks.
		_glance_t -= delta
		if _glance_t < -0.8:
			_glance_t = rng.randf_range(1.0, 2.5)
		if _glance_t < 0.0 and near:
			_pre_aim(delta, _search_goal)
	# Sprint when far; walk (quieter) close to where it thinks you are, ready to shoot.
	var sneak := near and _flag("sneak", 2)
	if sneak:
		_hold("aim")
	_walk_to(delta, _search_goal, not fresh and not sneak)


# ---------------------------------------------------------------- grenades

func _nade_level() -> int:
	return int(_cfg.get("grenades", 0))   # 0 none, 1 smoke to cover, 2 + gas/frag to flush, flash to push


func _has_nade(kind: String) -> bool:
	return int(player.grenade_counts.get(kind, 0)) > 0


## Getting out of the car with you watching: plan a smoke between us for the moment it's
## out (Hard and up, if it carries smoke). Returns true if it will.
func smoke_cover(opp: Player, car_at: Vector3) -> bool:
	if _nade_level() < 1 or not _has_nade("smoke") or _smoke_cd > 0.0:
		return false
	var d := car_at.distance_to(opp.global_position)
	if d < 9.0 or d > 45.0 or not (_sees or _hurt_t < 2.0):
		return false
	_smoke_exit = car_at.lerp(opp.global_position, clampf(5.0 / d, 0.15, 0.5))
	return true


## Gas you out: you've sat still healing, plating or crouched behind low cover where
## it can see you for over a second, at throwing range. Hard and up.
func _maybe_gas_seen(delta: float, opp: Player) -> void:
	var r := _snap(cfg_f("reaction_s", 0.3))     # what it saw a reaction time ago
	if _sees and not opp.in_vehicle and not r.is_empty() and (r[2] as Vector3).length() < 1.2 and (bool(r[4]) or bool(r[7])):
		_still_t += delta
	else:
		_still_t = maxf(0.0, _still_t - delta * 2.0)
	if _nade_level() < 2 or _nade_cd > 0.0 or _flush_kind() == "" or not _nade.is_empty() or player.items_busy():
		return
	var d := player.global_position.distance_to(opp.global_position)
	if _still_t < 1.2 or d < 8.0 or d > 26.0:
		return
	_start_throw(_flush_kind(), _last_known)
	_nade_cd = rng.randf_range(7.0, 11.0)
	_still_t = 0.0


## Gas the spot you're hiding in: you vanished there a moment ago, it's sure you're
## still there (search map), and it's in throwing range.
func _maybe_gas(_opp: Player) -> void:
	if _nade_level() < 2 or _nade_cd > 0.0 or _flush_kind() == "" or not _nade.is_empty() or _sees:
		return
	if not _known or _unseen_t < 0.8 or _unseen_t > 8.0 or player.items_busy():
		return
	var d := player.global_position.distance_to(_last_known)
	if d < 8.0 or d > 26.0:
		return
	if search.ready() and search.chance_near(_last_known, 5.0) < 0.4:
		return
	_start_throw(_flush_kind(), _last_known)
	_nade_cd = rng.randf_range(7.0, 11.0)


## What it throws to get you out of a spot: a frag if it has one, else gas.
func _flush_kind() -> String:
	if _has_nade("frag"):
		return "frag"
	return "gas" if _has_nade("gas") else ""


## Pushing the spot you vanished at: flash it first (Hard and up, if it has one).
func _maybe_flash() -> void:
	if _nade_level() < 2 or _nade_cd > 0.0 or not _has_nade("flash") or not _nade.is_empty() or _sees:
		return
	if _state != "push" or _state_t > 0.4 or not _known or player.items_busy() or player.in_vehicle:
		return
	var d := player.global_position.distance_to(_last_known)
	if d < 8.0 or d > 24.0:
		return
	_start_throw("flash", _last_known.lerp(player.global_position, 2.0 / d))
	_nade_cd = rng.randf_range(6.0, 9.0)


func _start_throw(kind: String, target: Vector3) -> void:
	_nade = {"kind": kind, "target": target, "t": 0.0, "pitch": NAN}


## Pick the grenade, take it out, turn to the right arc, throw. Gives up after 2 s.
func _throwing(delta: float) -> void:
	var kind := str(_nade.kind)
	var target: Vector3 = _nade.target
	_nade.t = float(_nade.t) + delta
	if float(_nade.t) > 2.0 or not _has_nade(kind) or player.items_busy():
		if player.grenade_ready:
			_press("weapon_primary")
		_nade = {}
		return
	if player.selected_grenade != kind:
		_press("cycle_grenade")
		return
	if not player.grenade_ready:
		_press("slot_grenade")
		return
	var to := target - player.global_position
	var yaw := atan2(-to.x, -to.z)
	if is_nan(float(_nade.pitch)):
		var pitch := tactics.throw_pitch(yaw, target, 3.0)
		if is_nan(pitch):
			_press("weapon_primary")    # can't reach it from here
			_nade = {}
			return
		var err := deg_to_rad(cfg_f("throw_error_deg", 2.0))
		_nade.pitch = pitch + rng.randfn(0.0, err)
		_nade.yaw = yaw + rng.randfn(0.0, err)
	var want := Vector2(float(_nade.yaw), float(_nade.pitch))
	var view := Vector2(player.cam.yaw, player.cam.pitch)
	var d := BotAim._wrap(want - view)
	var cap := deg_to_rad(cfg_f("turn_deg_s", 500.0)) * 0.7 * delta
	var step := d if d.length() <= cap else d.normalized() * cap
	player.cam.yaw = wrapf(view.x + step.x, -PI, PI)
	player.cam.pitch = view.y + step.y
	if d.length() < deg_to_rad(1.5):
		_press("fire")
		_nade = {}


# ---------------------------------------------------------------- moving

## Walk (or sprint) along the walkable map to a spot. extra: added sideways drift.
func _walk_to(delta: float, goal: Vector3, sprint: bool, extra := Vector3.ZERO) -> void:
	_repath_t -= delta
	if arena.nav == null:
		_steer((goal - player.global_position).normalized() + extra, sprint)
		return
	if _path.is_empty() or _repath_t <= 0.0 or goal.distance_to(_path_goal) > 1.0:
		_path = arena.nav.path(player.global_position, goal)
		_path_i = 0
		_path_goal = goal
		_repath_t = 0.5
	while _path_i < _path.size():
		var p := _path[_path_i]
		if Vector2(p.x - player.global_position.x, p.z - player.global_position.z).length() > 0.5:
			break
		_path_i += 1
	var dir: Vector3
	if _path_i < _path.size():
		dir = _path[_path_i] - player.global_position
	else:
		dir = goal - player.global_position
	dir.y = 0.0
	if dir.length() < 0.2:
		return
	if not _sees and not pressed("aim") and _expect == Vector3.INF:
		_look_toward(delta, player.global_position + dir.normalized() * 10.0 + Vector3(0, 1.5, 0))
	_steer(dir.normalized() + extra, sprint)


## Push the movement keys toward a world direction (relative to where it's looking).
func _steer(world_dir: Vector3, sprint: bool) -> void:
	world_dir.y = 0.0
	if world_dir.length() < 0.05:
		return
	world_dir = world_dir.normalized()
	var local := Basis(Vector3.UP, -player.cam.yaw) * world_dir
	move = Vector2(local.x, local.z).limit_length(1.0)
	if sprint and not pressed("aim") and not pressed("fire"):
		_hold("sprint")
	# Stuck on something: hop, then pick a new route.
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	if speed < 0.4:
		_stuck_t += get_physics_process_delta_time()
		if _stuck_t > 0.6:
			_tap_jump()
			_repath_t = 0.0
			_wander = Vector3.INF
			_search_stuck += 1
			if _search_stuck >= 2:
				_search_t = 0.0
			_spot_t = 0.0
			_stuck_t = 0.0
	else:
		_stuck_t = 0.0


## A car is about to run it over: sprint sideways out of its path.
func _dodge_cars(delta: float, _opp: Player) -> void:
	_dodge_t -= delta
	if _dodge_t > 0.0:
		_steer(_dodge_dir, true)
		return
	for c in arena.cars.values():
		var car := c as Car
		if car.driver == 0 or car.driver == player.peer_id:
			continue
		var v := Vector3(car.linear_velocity.x, 0, car.linear_velocity.z)
		if v.length() < 7.0:
			continue
		var rel := player.global_position - car.global_position
		rel.y = 0.0
		var t := rel.dot(v) / v.length_squared()
		if t < 0.0 or t > 1.6:
			continue
		var miss := (rel - v * t).length()
		if miss < 2.6:
			var side := Vector3(-v.z, 0, v.x).normalized()
			_dodge_dir = side if side.dot(rel - v * t) >= 0.0 else -side
			_dodge_t = 0.7
			if rng.randf() < 0.5:
				_tap_jump()
			return


# ---------------------------------------------------------------- cars

## Bots that don't drive: if a round starts in the car, they get out (stopped, so
## no bail-out damage). The expert's driving lives in BotDriver.
func _in_car(_delta: float, _opp: Player) -> void:
	var c := player.car
	if c.speed_kmh() > 3.0:
		move = Vector2(0, 1.0 if c.linear_velocity.dot(-c.global_transform.basis.z) > 0.0 else -1.0)
		return
	_hold("interact")
