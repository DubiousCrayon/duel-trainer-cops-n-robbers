class_name BotBrain
extends Node
## The AI opponent's brain. It runs on the host and "plays" its Player the way a
## person does: it holds buttons (move, sprint, aim, fire, crouch, jump), taps them
## (reload, heal, plates) and turns the view. The player code then applies exactly the
## same rules as for you: movement speeds, recoil, spread, reloads, item use times.
## Only its eyes and hands are tuned (data/bots.json): how fast it reacts, how far
## its aim wanders, how well it pulls down recoil.
##
## What it does, roughly:
## - It sees you only with a clear line (walls, car bodies, bushes and smoke block it)
##   and roughly in front of it; it hears footsteps and gunshots and turns to look.
## - Seen: reacts, swings onto you, fires in bursts (single taps for semi-auto guns),
##   aims down sights at range, strafes side to side and keeps the range its gun likes.
## - Hurt: runs to cover (a spot you can't see), reloads, puts in plates and heals.
## - You're weak, reloading or knocked down: it pushes you.
## - Lost you: goes to where it last saw or heard you, then searches the map.
## - A car coming at it: it dives out of the way.
## - Expert only ("drives"): chases you in its car, rams you, gets out slow enough to
##   take no damage and fights on foot; walks back to the car if you get far away
##   (BotDriver).

var player: Player
var arena: Node
var difficulty := "normal"
var move := Vector2.ZERO           # like the movement keys: x right, y back (camera frame)

var _held := {}
var _tap_frame := {}
var _cfg: Dictionary
var _rng := RandomNumberGenerator.new()

# perception
var _sees := false
var _seen_t := 0.0                 # seconds you've been in view without a break
var _unseen_t := 99.0
var _known := false
var _last_known := Vector3.ZERO
var _heard_t := 99.0

# aim
var _track_t := 0.0
var _err_phase := 0.0
var _aim_head := false
var _aim_pick_t := 0.0

# fire
var _burst_left := 0.0
var _pause_left := 0.0
var _click_wait := 0.0

# movement
var _state := "seek"
var _path := PackedVector3Array()
var _path_i := 0
var _path_goal := Vector3.INF
var _repath_t := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _crouch_t := 0.0
var _stuck_t := 0.0
var _wander := Vector3.INF
var _cover := Vector3.INF
var _cover_t := 0.0
var _dodge_t := 0.0
var _dodge_dir := Vector3.ZERO
var _heal_wait := 0.0
var _driver: BotDriver
var _was_in_car := false


var _debug := "--bot-debug" in OS.get_cmdline_user_args()
var _debug_t := 0.0


func _ready() -> void:
	_rng.randomize()
	_driver = BotDriver.new(self)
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


func _opponent() -> Player:
	for p in arena.players.values():
		if p != player:
			return p
	return null


func _physics_process(delta: float) -> void:
	_held.clear()
	move = Vector2.ZERO
	if player == null or arena == null or player.cam == null:
		return
	_cfg = Data.tables.get("bots", {}).get("difficulties", {}).get(difficulty, {})
	if _cfg.is_empty():
		return
	var opp := _opponent()
	if player.dead or not MatchManager.is_fighting() or opp == null:
		_sees = false
		_seen_t = 0.0
		_known = false
		_state = "seek"
		_path = PackedVector3Array()
		_cover = Vector3.INF
		return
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
		_state = "fight" if _sees else "seek"
	if player.knocked:
		return
	_perceive(delta, opp)
	_decide(delta, opp)
	if bool(_cfg.get("drives", false)) and _go_to_car(delta, opp):
		_debug_print(delta, "to car")
		return
	_act(delta, opp)
	_debug_print(delta, _state)


func _debug_print(delta: float, what: String) -> void:
	if not _debug:
		return
	_debug_t -= delta
	if _debug_t <= 0.0:
		_debug_t = 1.0
		var w := player.current_weapon()
		var hs: HealthState = arena.combat.health.get(player.peer_id)
		print("BOT %s pos %s sees %s known %s state %s path %d/%d mag %s move %s hp %s" % [difficulty,
			player.global_position.snappedf(0.1), _sees, _known, what, _path_i, _path.size(),
			w.mag if w else -1, move.snappedf(0.01), hs.hp if hs else -1])


## Expert: you're far away and our car is near, so walk to it and get in.
func _go_to_car(delta: float, opp: Player) -> bool:
	if _sees or _state == "cover" or _state == "heal" or player.items_busy():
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


## Where to drive: where it last saw or heard you, else a spot to search.
func goal_guess() -> Vector3:
	if _known:
		return _last_known
	if _wander == Vector3.INF or player.global_position.distance_to(_wander) < 8.0:
		_wander = arena.nav.random_point() if arena.nav else player.global_position
	return _wander


## Hurt enough to heal while driving.
func wants_heal() -> bool:
	var hs: HealthState = arena.combat.health.get(player.peer_id)
	return hs != null and _health_frac(player.peer_id) < 0.7 and hs.hp < hs.max_hp and not player.heal_ids().is_empty()


# ---------------------------------------------------------------- senses

func _eye() -> Vector3:
	return player.global_position + Vector3(0, player.current_height() - 0.15, 0)


func _body_point(p: Player, head: bool) -> Vector3:
	var h := p.current_height()
	return p.global_position + Vector3(0, h - 0.13 if head else h * 0.55, 0)


## A clear line for eyes or bullets: no wall, no car body, no bush, no smoke.
func clear_line(a: Vector3, b: Vector3, opp: Player) -> bool:
	var space := player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = [player.get_rid(), opp.get_rid()]
	if not space.intersect_ray(q).is_empty():
		return false
	for c in arena.cars.values():
		if not (c as Car).bullet_hit(a, b).is_empty():
			return false
	if a.distance_to(b) > 2.5 and arena.world.hides_nameplate(a, b):
		return false
	if arena.grenades.blocks_view(a, b):
		return false
	return true


func _perceive(delta: float, opp: Player) -> void:
	var eye := _eye()
	var to := opp.global_position - player.global_position
	var dist := to.length()
	var view := player.cam.forward_flat()
	var flat := Vector3(to.x, 0, to.z).normalized()
	# Eyes: about a 200 degree view, and anything within 3 m is felt.
	var in_view := dist < 3.0 or player.in_vehicle or view.dot(flat) > -0.17
	var seen := false
	if in_view and not opp.dead:
		seen = clear_line(eye, _body_point(opp, false), opp) or clear_line(eye, _body_point(opp, true), opp)
	if seen:
		_seen_t += delta
		_unseen_t = 0.0
		_known = true
		_last_known = opp.global_position
	else:
		if _sees:
			_track_t = 0.0
		_seen_t = 0.0
		_unseen_t += delta
	_sees = seen
	# Ears: gunshots carry far, footsteps by how they move (scaled by "hearing").
	_heard_t += delta
	var hearing := float(_cfg.get("hearing", 1.0))
	var radius := 0.0
	if opp._flash.visible:
		radius = 120.0
	elif opp.moving and not opp.airborne and not opp.in_vehicle:
		var fs: Dictionary = Data.tables.get("sounds", {}).get("sources", {}).get("footsteps", {})
		radius = float(fs.get("walk_m", 14.0))
		if opp.sprinting:
			radius = float(fs.get("sprint_m", 24.0))
		elif opp.crouching:
			radius = float(fs.get("crouch_m", 5.0))
	elif opp.in_vehicle:
		radius = 45.0
	if not seen and radius > 0.0 and dist < radius * hearing:
		_known = true
		_heard_t = 0.0
		var fuzz := dist * 0.08
		_last_known = opp.global_position + Vector3(_rng.randf_range(-fuzz, fuzz), 0, _rng.randf_range(-fuzz, fuzz))


# ---------------------------------------------------------------- decisions

func _health_frac(id: int) -> float:
	var hs: HealthState = arena.combat.health.get(id)
	if hs == null:
		return 1.0
	return float(hs.hp + hs.armor) / maxf(1.0, float(hs.max_hp + hs.armor_max))


func _needs_heal() -> bool:
	var hs: HealthState = arena.combat.health.get(player.peer_id)
	if hs == null:
		return false
	var can_plate := player.plate_id() != "" and hs.plate_block_reason() == ""
	var can_heal := hs.hp < hs.max_hp and not player.heal_ids().is_empty()
	return can_plate or can_heal


func _decide(delta: float, opp: Player) -> void:
	var dist := player.global_position.distance_to(opp.global_position)
	var mine := _health_frac(player.peer_id)
	var theirs := _health_frac(opp.peer_id)
	var w := player.current_weapon()
	var empty := w != null and w.mag <= 0 and w.is_reloading()
	var weak_them := opp.knocked or opp.reloading or theirs < 0.3
	var hurt := mine < float(_cfg.get("heal_below", 0.45)) and _needs_heal()
	match _state:
		"cover", "heal":
			# Stay hidden until healed, unless they're right on top of us.
			if _sees and dist < 9.0 and not player.items_busy():
				_state = "fight"
			elif not hurt and not player.items_busy() and not (w and w.is_reloading()):
				_state = "fight" if _sees else "seek"
		_:
			if (hurt or (empty and dist > 8.0)) and _sees:
				_state = "cover"
				_cover = Vector3.INF
			elif hurt and not _sees and _unseen_t > 1.0:
				_state = "heal"
			elif _sees:
				_state = "push" if weak_them and bool(_cfg.get("push_when_weak", false)) and dist < 40.0 else "fight"
			elif _unseen_t < 1.2:
				_state = "fight"        # just ducked out of view: keep pressure on the spot
			else:
				_state = "seek"


# ---------------------------------------------------------------- doing

func _act(delta: float, opp: Player) -> void:
	_dodge_cars(delta, opp)
	var w := player.current_weapon()
	# Make sure a gun is out (not when using an item).
	if player.equipped == "" and not player.items_busy():
		_press("weapon_primary")
	# Out of primary ammo and they're close: pull the pistol (and back when safe).
	if w and w.mag <= 0 and w.reserve <= 0 and not w.infinite_reserve and player.equipped == "primary":
		_press("weapon_secondary")
	match _state:
		"fight", "push":
			_fight(delta, opp, _state == "push")
		"cover":
			_take_cover(delta, opp)
		"heal":
			_heal(delta, opp)
		_:
			_seek(delta, opp)


func _fight(delta: float, opp: Player, push: bool) -> void:
	var w := player.current_weapon()
	var dist := player.global_position.distance_to(opp.global_position)
	var cls := _weapon_class(w)
	var pref := float(Data.tables.bots.get("preferred_range_m", {}).get(cls, 18.0))
	var reacted := _seen_t >= float(_cfg.get("reaction_s", 0.35))
	if _sees:
		_aim_at(delta, opp, reacted)
		var ads := reacted and dist > 7.0 and cls != "shotgun"
		if ads:
			_hold("aim")
		if reacted:
			_trigger(delta, w, opp, dist)
		# Crouch for long shots sometimes (it steadies nothing here, but shrinks you).
		_crouch_t -= delta
		if _crouch_t <= 0.0:
			_crouch_t = _rng.randf_range(1.5, 3.5)
			_held_crouch = ads and dist > 18.0 and _rng.randf() < float(_cfg.get("crouch_chance", 0.0))
		if _held_crouch:
			_hold("crouch")
	else:
		_look_toward(delta, _last_known + Vector3(0, 1.4, 0))
	if _dodge_t > 0.0:
		return
	# Movement: close in or back off to the range the gun likes, strafing in between.
	var to := opp.global_position - player.global_position
	to.y = 0.0
	var side := Vector3(-to.z, 0, to.x).normalized()
	_strafe_t -= delta
	if _strafe_t <= 0.0:
		_strafe_t = _rng.randf_range(0.35, 1.1)
		_strafe = (-1.0 if _rng.randf() < 0.5 else 1.0) if _rng.randf() < float(_cfg.get("strafe", 0.5)) else 0.0
	if push or not _sees or dist > pref * 1.4:
		_walk_to(delta, _last_known if not _sees else opp.global_position, not _sees and dist > 12.0, side * _strafe * 0.5)
	elif dist < pref * 0.55 and cls != "shotgun":
		_steer(-to.normalized() * 0.7 + side * _strafe * 0.6, false)
	else:
		_steer(side * _strafe, false)


var _held_crouch := false


func _take_cover(delta: float, opp: Player) -> void:
	_cover_t -= delta
	var threat := _body_point(opp, true)
	if _cover == Vector3.INF or (_cover_t <= 0.0 and _spot_exposed(_cover, threat, opp)):
		_cover = _find_cover(threat, opp)
		_cover_t = 0.6
	if _cover == Vector3.INF:
		_state = "fight"            # nowhere to hide: fight it out
		return
	# Shoot back while running if it's got a line.
	if _sees and _seen_t > float(_cfg.get("reaction_s", 0.35)):
		_aim_at(delta, opp, true)
		_trigger(delta, player.current_weapon(), opp, player.global_position.distance_to(opp.global_position))
	var flat := Vector2(_cover.x - player.global_position.x, _cover.z - player.global_position.z).length()
	if flat > 0.6:
		if not _sees:
			_look_toward(delta, _cover + Vector3(0, 1.4, 0))
		_walk_to(delta, _cover, not _sees)
	else:
		_state = "heal"


func _heal(delta: float, opp: Player) -> void:
	_look_toward(delta, _last_known + Vector3(0, 1.4, 0))
	_hold("crouch")
	var w := player.current_weapon()
	if w and not w.is_reloading() and w.mag < int(w.stats.get("mag", 30)) and not player.items_busy():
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


func _seek(delta: float, opp: Player) -> void:
	var w := player.current_weapon()
	# Top up the magazine while nobody's around.
	if w and not w.is_reloading() and w.mag < int(w.stats.get("mag", 30)) * 0.6 and _unseen_t > 1.5:
		_press("reload")
	# Patch up between fights too.
	if _needs_heal() and _health_frac(player.peer_id) < 0.85 and _unseen_t > 3.0:
		_state = "heal"
		return
	var goal: Vector3
	if _known and player.global_position.distance_to(_last_known) > 2.0:
		goal = _last_known
	else:
		_known = false
		if _wander == Vector3.INF or player.global_position.distance_to(_wander) < 2.0:
			_wander = arena.nav.random_point() if arena.nav else player.global_position
		goal = _wander
	var fresh := _heard_t < 0.5
	if fresh:
		_look_toward(delta, _last_known + Vector3(0, 1.4, 0))
	_walk_to(delta, goal, not fresh)


# ---------------------------------------------------------------- aiming and shooting

func _weapon_class(w: WeaponState) -> String:
	if w == null:
		return "rifle"
	if str(w.stats.get("id", "")) == "sr_reaper":
		return "sniper"
	return str(w.stats.get("class", "rifle"))


func _aim_at(delta: float, opp: Player, settle: bool) -> void:
	_aim_pick_t -= delta
	if _aim_pick_t <= 0.0:
		_aim_pick_t = _rng.randf_range(0.8, 2.0)
		_aim_head = _rng.randf() < float(_cfg.get("head_chance", 0.0))
	var target := _body_point(opp, _aim_head)
	# Lead a moving target by the bullet's flight time (better players lead more).
	var w := player.current_weapon()
	var speed := float(w.stats.get("bullet_speed", 600.0)) if w else 600.0
	var cam_pos := player.cam.camera.global_position
	var flight := cam_pos.distance_to(target) / maxf(50.0, speed)
	target += opp.velocity * flight * float(_cfg.get("recoil_control", 0.5))
	if settle:
		_track_t += delta
	var dir := (target - cam_pos).normalized()
	var want_yaw := atan2(-dir.x, -dir.z)
	var want_pitch := asin(clampf(dir.y, -1.0, 1.0))
	# Aim wander: big when it first swings on, closing in while it keeps tracking.
	var k := clampf(_track_t / maxf(0.05, float(_cfg.get("settle_s", 0.8))), 0.0, 1.0)
	var err := lerpf(float(_cfg.get("aim_error_deg", 4.0)), float(_cfg.get("aim_error_settled_deg", 1.2)), k)
	var move_mult := 1.0 + clampf(Vector2(opp.velocity.x, opp.velocity.z).length() / 6.0, 0.0, 1.0) * 0.6
	_err_phase += delta * 1.6
	var ex := (sin(_err_phase * 1.3) + sin(_err_phase * 2.9 + 1.7) * 0.5) / 1.5
	var ey := (sin(_err_phase * 1.7 + 4.0) + sin(_err_phase * 3.3) * 0.5) / 1.5
	want_yaw += deg_to_rad(err * move_mult * ex)
	want_pitch += deg_to_rad(err * move_mult * ey * 0.6)
	# Pull against recoil (the view climbs; a good player drags it back down).
	var rc := float(_cfg.get("recoil_control", 0.5))
	want_yaw -= player.cam.recoil.x * rc
	want_pitch -= player.cam.recoil.y * rc
	_turn_view(delta, want_yaw, want_pitch)


func _look_toward(delta: float, point: Vector3) -> void:
	var cam_pos := player.cam.camera.global_position
	var dir := point - cam_pos
	if dir.length() < 0.5:
		return
	dir = dir.normalized()
	_turn_view(delta, atan2(-dir.x, -dir.z), clampf(asin(dir.y), -0.3, 0.3))


func _turn_view(delta: float, yaw: float, pitch: float) -> void:
	var cam := player.cam
	var max_step := deg_to_rad(float(_cfg.get("turn_deg_s", 400.0))) * delta
	# Ease in (fast swing, gentle finish) and never faster than a hand can move a mouse.
	var dyaw := wrapf(yaw - cam.yaw, -PI, PI)
	var dpitch := pitch - cam.pitch
	var ease := 1.0 - exp(-delta * 14.0)
	cam.yaw += clampf(dyaw * ease, -max_step, max_step)
	cam.pitch = clampf(cam.pitch + clampf(dpitch * ease, -max_step, max_step), deg_to_rad(-70.0), deg_to_rad(60.0))


func _trigger(delta: float, w: WeaponState, opp: Player, dist: float) -> void:
	if w == null or w.is_reloading() or player.items_busy():
		return
	var cam := player.cam
	var fwd := -cam.camera.global_transform.basis.z
	var to := _body_point(opp, _aim_head) - cam.camera.global_position
	var off := fwd.angle_to(to.normalized())
	var tol := maxf(atan(0.4 / maxf(1.0, dist)) * 1.6, deg_to_rad(1.2))
	if off > tol:
		_burst_left = 0.0
		return
	if str(w.stats.get("fire_mode", "auto")) == "semi":
		# Tap, let go, tap again, at a human clicking pace.
		_click_wait -= delta
		if _click_wait <= 0.0:
			_hold("fire")
			var rpm := float(w.stats.get("rpm", 300.0))
			_click_wait = maxf(60.0 / maxf(1.0, rpm), 0.11 + (1.0 - float(_cfg.get("recoil_control", 0.5))) * 0.2)
		return
	if _pause_left > 0.0:
		_pause_left -= delta
		return
	if _burst_left <= 0.0:
		_burst_left = float(_cfg.get("burst_s", 0.5)) * (1.4 if dist < 12.0 else 1.0)
	_hold("fire")
	_burst_left -= delta
	if _burst_left <= 0.0:
		_pause_left = float(_cfg.get("burst_pause_s", 0.3)) * clampf(dist / 20.0, 0.4, 2.5)


# ---------------------------------------------------------------- moving

## Walk (or sprint) along the walkable map to a spot. extra: added sideways drift.
func _walk_to(delta: float, goal: Vector3, sprint: bool, extra := Vector3.ZERO) -> void:
	_repath_t -= delta
	if arena.nav == null:
		_steer((goal - player.global_position).normalized() + extra, sprint)
		return
	if _path.is_empty() or _repath_t <= 0.0 or goal.distance_to(_path_goal) > 2.0:
		_path = arena.nav.path(player.global_position, goal)
		_path_i = 0
		_path_goal = goal
		_repath_t = 0.5
	while _path_i < _path.size():
		var p := _path[_path_i]
		if Vector2(p.x - player.global_position.x, p.z - player.global_position.z).length() > 0.6:
			break
		_path_i += 1
	var dir: Vector3
	if _path_i < _path.size():
		dir = _path[_path_i] - player.global_position
	else:
		dir = goal - player.global_position
	dir.y = 0.0
	if dir.length() < 0.3:
		return
	if not _sees and not player.aiming:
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
			_stuck_t = 0.0
	else:
		_stuck_t = 0.0


## A car is about to run it over: sprint sideways out of its path.
func _dodge_cars(delta: float, opp: Player) -> void:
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
			if _rng.randf() < 0.5:
				_tap_jump()
			return


# ---------------------------------------------------------------- cover

func _spot_exposed(spot: Vector3, threat: Vector3, opp: Player) -> bool:
	return clear_line(threat, spot + Vector3(0, 1.0, 0), opp)


## The nearest walkable spot the threat can't see (crouched), not past them.
func _find_cover(threat: Vector3, opp: Player) -> Vector3:
	var me := player.global_position
	var best := Vector3.INF
	var best_cost := INF
	var away := me - opp.global_position
	away.y = 0.0
	away = away.normalized()
	for r: float in [2.5, 4.5, 7.0, 10.0, 14.0]:
		for k in 14:
			var a := TAU * float(k) / 14.0
			var cand := me + Vector3(cos(a), 0, sin(a)) * r
			if arena.nav:
				cand = arena.nav.closest(cand)
			if cand.distance_to(me) > r + 2.0 or absf(cand.y - me.y) > 1.5:
				continue
			if _spot_exposed(cand, threat, opp):
				continue
			var dir := cand - me
			dir.y = 0.0
			var cost := dir.length() - dir.normalized().dot(away) * 2.0
			if cand.distance_to(opp.global_position) < me.distance_to(opp.global_position) * 0.7:
				cost += 10.0
			if cost < best_cost:
				best_cost = cost
				best = cand
		if best != Vector3.INF and r >= 4.5:
			break
	return best


# ---------------------------------------------------------------- cars

## Bots that don't drive: if a round starts in the car, they get out (stopped, so
## no bail-out damage). The expert's driving lives in BotDriver.
func _in_car(delta: float, opp: Player) -> void:
	var c := player.car
	if c.speed_kmh() > 3.0:
		move = Vector2(0, 1.0 if c.linear_velocity.dot(-c.global_transform.basis.z) > 0.0 else -1.0)
		return
	_hold("interact")
