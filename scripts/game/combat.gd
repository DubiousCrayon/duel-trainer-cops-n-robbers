extends Node
## Bullets, hits, health and deaths for a match.
##
## - The shooter's game spawns the bullet instantly (no input delay) and tells the others.
## - Every game simulates every bullet for tracers/impacts.
## - Only the HOST decides player hits and damage. For the other player's bullets it
##   tests against where players were on THAT player's screen (lag compensation),
##   so a shot that hit on your screen counts.
## - The host owns everyone's health/armor and broadcasts changes.

signal health_changed(peer_id: int)
signal hit_confirmed(headshot: bool, killed: bool)   # on the shooter's game
signal item_denied(reason: String)                   # on the requester's game

const HISTORY_S := 1.0
const MAX_BULLET_TIME := 3.0
const TRACER_LEN := 1.0          # mesh length; stretched per bullet
## Tracer streak length: the distance the bullet covers in this long (like motion blur).
const TRACER_STREAK_S := 0.016
## Tracers start at the gun's barrel and blend onto the bullet's real path over this long.
const TRACER_BLEND_S := 0.1

var arena: Node                      # arena.gd (has .players, .world)
var health: Dictionary = {}          # peer_id -> HealthState (host: authoritative; others: mirror)
var item_users: Dictionary = {}      # host: peer_id -> ItemUser
var item_state: Dictionary = {}      # everyone: peer_id -> ItemUser.snapshot() (mirror)
var _history: Dictionary = {}        # host: peer_id -> [[t, feet, height, dead], ...]
var _bullets: Array = []
var _fx_root: Node3D
var _tracer_mesh: BoxMesh
var _tracer_mat: StandardMaterial3D


func _ready() -> void:
	name = "Combat"
	_fx_root = Node3D.new()
	add_child(_fx_root)
	# Tracer: a thin glowing streak, brightest at the head.
	_tracer_mesh = BoxMesh.new()
	_tracer_mesh.size = Vector3(0.03, 0.03, TRACER_LEN)
	_tracer_mat = StandardMaterial3D.new()
	_tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Plain (not additive) so it still shows against bright walls and sky.
	_tracer_mat.albedo_color = Color(1.0, 0.78, 0.32)
	for id in Net.players:
		health[id] = HealthState.new()


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


func is_dead(id: int) -> bool:
	return health.has(id) and (health[id] as HealthState).is_dead()


# ---------------------------------------------------------------- health / spawning (host)

## Host: full health + the vest from that player's loadout, then tell everyone.
func reset_health(id: int) -> void:
	if not Net.is_host():
		return
	var lo: Dictionary = Net.players.get(id, {}).get("loadout", {})
	var hs: HealthState = health[id]
	hs.setup(Data.tables.armor, str(lo.get("vest", "none")), bool(MatchManager.settings.get("start_with_full_armor", true)))
	_broadcast_health(id)
	var iu: ItemUser = item_users.get(id)
	if iu == null:
		iu = ItemUser.new()
		item_users[id] = iu
		iu.use_started.connect(func(_i, _d): _broadcast_items.call_deferred(id))
		iu.use_finished.connect(func(_i): _broadcast_items.call_deferred(id))
		iu.item_consumed.connect(func(i):
			MatchManager.stats.item_used(id, str(Data.tables.consumables.items.get(i, {}).get("kind", "heal"))))
		iu.use_cancelled.connect(func(_i, _r): _broadcast_items.call_deferred(id))
	iu.setup(hs, Data.tables.consumables.items, lo.get("items", {}))
	_broadcast_items(id)


func _broadcast_health(id: int) -> void:
	var hs: HealthState = health[id]
	_sync_health.rpc(id, hs.hp, hs.max_hp, hs.armor, hs.armor_max, hs.vest_id)


@rpc("authority", "call_local", "reliable")
func _sync_health(id: int, hp: int, max_hp: int, armor: int, armor_max: int, vest: String) -> void:
	if not health.has(id):
		health[id] = HealthState.new()
	var hs: HealthState = health[id]
	hs.hp = hp
	hs.max_hp = max_hp
	hs.armor = armor
	hs.armor_max = armor_max
	hs.vest_id = vest
	health_changed.emit(id)


# ---------------------------------------------------------------- healing items / plates

func items_of(id: int) -> Dictionary:
	return item_state.get(id, {})


func is_busy(id: int) -> bool:
	var st := items_of(id)
	return str(st.get("active", "")) != "" or str(st.get("chain", "")) != ""


## What the player's hands hold while using an item: "consumable", "plate" or "".
func busy_kind(id: int) -> String:
	var st := items_of(id)
	var item := str(st.get("active", ""))
	if item == "":
		item = str(st.get("chain", ""))
	if item == "":
		return ""
	return "plate" if str(Data.tables.consumables.items[item].kind) == "plate" else "consumable"


func _broadcast_items(id: int) -> void:
	var iu: ItemUser = item_users.get(id)
	if iu:
		_sync_items.rpc(id, iu.snapshot())


@rpc("authority", "call_local", "reliable")
func _sync_items(id: int, snap: Dictionary) -> void:
	item_state[id] = snap
	if OS.get_cmdline_user_args().size() > 0 and health.has(id):
		var hs: HealthState = health[id]
		print("Items: %s  using=%s chain=%s  counts=%s  (hp %d, armor %d)" % [Net.player_name(id), snap.active, snap.chain, JSON.stringify(snap.counts), hs.hp, hs.armor])


## A player simulated here (you, or the AI on the host): ask to start using an item.
func request_item(item: String, who: int = 0) -> void:
	if Net.is_host():
		_host_use_item(who if who != 0 else Net.my_id(), item)
	else:
		_req_item.rpc_id(1, item)


func request_item_cancel(who: int = 0) -> void:
	if Net.is_host():
		_host_cancel_item(who if who != 0 else Net.my_id())
	else:
		_req_item_cancel.rpc_id(1)


@rpc("any_peer", "reliable")
func _req_item(item: String) -> void:
	if multiplayer.is_server():
		_host_use_item(multiplayer.get_remote_sender_id(), item)


@rpc("any_peer", "reliable")
func _req_item_cancel() -> void:
	if multiplayer.is_server():
		_host_cancel_item(multiplayer.get_remote_sender_id())


func _host_use_item(id: int, item: String) -> void:
	var iu: ItemUser = item_users.get(id)
	var p: Player = arena.players.get(id)
	var reason := ""
	if iu == null or p == null or not MatchManager.is_fighting() or is_dead(id):
		reason = "Not now"
	else:
		reason = iu.block_reason(item, p.moving, p.in_vehicle)
	if reason == "":
		iu.start(item, p.moving, p.in_vehicle)
	elif id == Net.my_id():
		print("Items: denied (%s)" % reason)
		item_denied.emit(reason)
	elif not Net.is_bot(id):
		_item_denied.rpc_id(id, reason)


func _host_cancel_item(id: int) -> void:
	var iu: ItemUser = item_users.get(id)
	if iu:
		iu.cancel("cancelled")


@rpc("authority", "reliable")
func _item_denied(reason: String) -> void:
	print("Items: denied (%s)" % reason)
	item_denied.emit(reason)


func _tick_items(delta: float) -> void:
	for id in item_users:
		var iu: ItemUser = item_users[id]
		var hs: HealthState = health[id]
		var p: Player = arena.players.get(id)
		if p == null:
			continue
		if hs.is_dead():
			iu.cancel("died")
			continue
		var before := [hs.hp, hs.armor]
		iu.tick(delta, p.moving, p.airborne, p.in_vehicle)
		if before != [hs.hp, hs.armor]:
			_broadcast_health(id)


# ---------------------------------------------------------------- firing

## Called by the local player's game when its gun fires. dirs: one per pellet.
func fire_local(shooter: int, origin: Vector3, dirs: Array, weapon_id: String, mk: int) -> void:
	_spawn_bullets(shooter, origin, dirs, weapon_id, mk, 0.0)
	_remote_fire.rpc(shooter, origin, dirs, weapon_id, mk)


@rpc("any_peer", "unreliable_ordered", "call_remote")
func _remote_fire(shooter: int, origin: Vector3, dirs: Array, weapon_id: String, mk: int) -> void:
	if multiplayer.get_remote_sender_id() != Net.sim_peer(shooter):
		return
	var rewind := 0.0
	if Net.is_host():
		rewind = _one_way_latency(shooter) + Player.INTERP_DELAY
		if "--dev-no-lagcomp" in OS.get_cmdline_user_args():
			rewind = 0.0
	_spawn_bullets(shooter, origin, dirs, weapon_id, mk, rewind)
	var p: Player = arena.players.get(shooter)
	if p:
		p.show_muzzle_flash()


func _spawn_bullets(shooter: int, origin: Vector3, dirs: Array, weapon_id: String, mk: int, rewind: float) -> void:
	var w: Dictionary = Data.weapon(weapon_id, mk)
	if Net.is_host():
		MatchManager.stats.shot(shooter, dirs.size())
	var p: Player = arena.players.get(shooter)
	var vis_off := Vector3.ZERO
	if p and arena.audio:
		arena.audio.gun_shot(p, w, shooter == Net.my_id())
	if arena.sound_cues:
		arena.sound_cues.emit("gunshot", origin, arena.sound_cues.gun_radius(str(w.get("class", "rifle"))),
			"gun:%d" % shooter, -1.0, shooter)
	if p:
		var m := p.muzzle_world()
		if m.distance_to(origin) < 1.5:
			vis_off = m - origin
	for d in dirs:
		var tracer := MeshInstance3D.new()
		tracer.mesh = _tracer_mesh
		tracer.material_override = _tracer_mat
		tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fx_root.add_child(tracer)
		_bullets.append({"pos": origin, "vel": (d as Vector3).normalized() * float(w.bullet_speed),
			"origin": origin, "shooter": shooter, "w": w, "rewind": rewind, "age": 0.0, "tracer": tracer,
			"vis_off": vis_off})
		tracer.visible = false      # shown from the first step, once it has a direction


func _one_way_latency(peer: int) -> float:
	var mp := multiplayer.multiplayer_peer
	if mp is ENetMultiplayerPeer:
		var pp: ENetPacketPeer = (mp as ENetMultiplayerPeer).get_peer(peer)
		if pp:
			return pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 2000.0
	return 0.0


# ---------------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	if Net.is_host():
		_record_history()
		_tick_items(delta)
	# Item mirrors count down locally so progress bars move smoothly between syncs.
	for id in item_state:
		var st: Dictionary = item_state[id]
		if str(st.get("active", "")) != "":
			st.left = maxf(0.0, float(st.left) - delta)
	var space := get_viewport().world_3d.direct_space_state if get_viewport() else null
	if space == null:
		return
	var g := float(Data.tables.tuning.ballistics.bullet_gravity)
	var keep: Array = []
	for b in _bullets:
		var from: Vector3 = b.pos
		var vel: Vector3 = b.vel
		vel.y -= g * delta
		var to := from + vel * delta
		b.age = float(b.age) + delta
		var hit := _trace(space, from, to, b)
		if not hit.is_empty():
			_impact(b, hit)
			(b.tracer as Node).queue_free()
			continue
		if float(b.age) > MAX_BULLET_TIME:
			(b.tracer as Node).queue_free()
			continue
		b.pos = to
		b.vel = vel
		var tr: MeshInstance3D = b.tracer
		var off: Vector3 = (b.vis_off as Vector3) * clampf(1.0 - float(b.age) / TRACER_BLEND_S, 0.0, 1.0)
		var head := to + off
		# Don't draw the streak behind the barrel while it is still leaving the gun.
		var travelled := (b.origin as Vector3).distance_to(to)
		var length := minf(vel.length() * TRACER_STREAK_S, travelled)
		tr.global_position = head - vel.normalized() * length * 0.5
		if vel.length() > 0.01:
			tr.look_at(tr.global_position + vel, Vector3.UP if absf(vel.normalized().y) < 0.99 else Vector3.RIGHT)
		tr.scale = Vector3(1, 1, maxf(0.05, length / TRACER_LEN))
		tr.visible = true
		keep.append(b)
	_bullets = keep


## Earliest of: world geometry, or a player (host: authoritative, others: visual only).
func _trace(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, b: Dictionary) -> Dictionary:
	var best := {}
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	var wh := space.intersect_ray(q)
	# Glass breaks and the bullet carries on through it.
	var tries := 0
	while wh and tries < 4 and arena.world.on_glass_hit(wh.collider):
		q.exclude = q.exclude + [wh.rid]
		wh = space.intersect_ray(q)
		tries += 1
	if wh:
		best = {"kind": "world", "point": wh.position, "normal": wh.normal,
			"t": from.distance_to(wh.position) / maxf(0.0001, from.distance_to(to))}
	# Cars: only the lower body stops bullets (windows and underneath are open).
	for c in arena.cars.values():
		var ch: Dictionary = (c as Car).bullet_hit(from, to)
		if not ch.is_empty() and (best.is_empty() or float(ch.t) < float(best.t)):
			best = {"kind": "car", "point": ch.point, "t": ch.t, "normal": (from - to).normalized()}
	var t_query := now() - float(b.rewind)
	for id in arena.players:
		if id == int(b.shooter) or is_dead(id):
			continue
		var feet: Vector3
		var height: float
		if Net.is_host():
			var snap := _history_at(id, t_query)
			if snap.is_empty():
				continue
			feet = snap.feet
			height = snap.height
		else:
			var p: Player = arena.players[id]
			feet = p.global_position
			height = p.current_height()
		var ph := HitTest.segment_vs_player(from, to, feet, height)
		if not ph.is_empty() and (best.is_empty() or float(ph.t) < float(best.t)):
			best = {"kind": "player", "id": id, "point": ph.point, "t": ph.t, "head": ph.head}
	return best


func _impact(b: Dictionary, hit: Dictionary) -> void:
	var back: Vector3 = -(b.vel as Vector3).normalized()
	if arena.effects:
		arena.effects.impact(hit.point, hit.get("normal", back), str(hit.kind))
	if arena.audio:
		arena.audio.impact(hit.point, str(hit.kind))
	if hit.kind != "player" or not Net.is_host():
		return
	var victim: int = hit.id
	var w: Dictionary = b.w
	var dist := (b.origin as Vector3).distance_to(hit.point)
	var hs_mult := float(Data.tables.armor.get("headshot_multiplier", 1.5))
	var min_dmg := int(Data.tables.tuning.ballistics.min_damage_per_hit)
	var dmg := Ballistics.damage_at(w, dist, bool(hit.head), hs_mult, min_dmg)
	var bypass := bool(hit.head) and bool(Data.tables.armor.get("headshots_bypass_armor", false))
	MatchManager.stats.hit(int(b.shooter), bool(hit.head))
	_apply_damage(int(b.shooter), victim, dmg, bypass, bool(hit.head), str(w.get("name", "")), dist)


## Host only.
## weapon / distance: the gun and range for a bullet hit (for the match stats).
func _apply_damage(attacker: int, victim: int, amount: int, ignores_armor: bool, headshot := false,
		weapon := "", distance := 0.0) -> void:
	if not MatchManager.is_fighting():
		return
	var hs: HealthState = health[victim]
	if hs.is_dead():
		return
	if attacker != 0 and attacker != victim and Net.side_of(attacker) != "" and Net.side_of(attacker) == Net.side_of(victim):
		return                       # no friendly fire (you against several AIs)
	var res := hs.apply_damage(amount, ignores_armor)
	MatchManager.stats.damage(attacker, victim, int(res.hp_lost) + int(res.armor_lost), weapon, headshot, distance)
	print("Combat: %s -> %s  %d dmg%s  (hp %d, armor %d)" % [Net.player_name(attacker) if attacker else "world", Net.player_name(victim), amount, " HEAD" if headshot else "", hs.hp, hs.armor])
	_broadcast_health(victim)
	if attacker != 0 and attacker != victim:
		if attacker == Net.my_id():
			hit_confirmed.emit(headshot, res.killed)
		elif not Net.is_bot(attacker):
			_hit_confirm.rpc_id(attacker, headshot, res.killed)
	if res.killed:
		MatchManager.report_kill(attacker, victim)


## Host only: damage credited to a player but not from a bullet (gas, frag).
func damage_from(attacker: int, victim: int, amount: int, ignores_armor: bool, source := "Gas") -> void:
	_apply_damage(attacker, victim, amount, ignores_armor, false, source)


## Host only: damage not from a bullet (bail-out, gas...).
func damage_env(victim: int, amount: int, ignores_armor: bool) -> void:
	_apply_damage(0, victim, amount, ignores_armor)


## Anyone: ask the host to apply environmental damage to me (e.g. I bailed out of my car).
## who: a player simulated here (the AI on the host); 0 = me.
func request_self_damage(amount: int, ignores_armor: bool, who: int = 0) -> void:
	if Net.is_host():
		damage_env(who if who != 0 else Net.my_id(), amount, ignores_armor)
	else:
		_req_self_damage.rpc_id(1, amount, ignores_armor)


@rpc("any_peer", "reliable")
func _req_self_damage(amount: int, ignores_armor: bool) -> void:
	if multiplayer.is_server():
		damage_env(multiplayer.get_remote_sender_id(), clampi(amount, 0, 1000), ignores_armor)


@rpc("authority", "reliable")
func _hit_confirm(headshot: bool, killed: bool) -> void:
	hit_confirmed.emit(headshot, killed)


# ---------------------------------------------------------------- lag-compensation history (host)

func _record_history() -> void:
	var t := now()
	for id in arena.players:
		var p: Player = arena.players[id]
		if not _history.has(id):
			_history[id] = []
		var h: Array = _history[id]
		h.append([t, p.global_position, p.current_height()])
		while h.size() > 2 and t - float(h[0][0]) > HISTORY_S:
			h.pop_front()


func _history_at(id: int, t: float) -> Dictionary:
	var h: Array = _history.get(id, [])
	if h.is_empty():
		return {}
	if t <= float(h[0][0]):
		return {"feet": h[0][1], "height": h[0][2]}
	for i in range(h.size() - 1, -1, -1):
		if float(h[i][0]) <= t:
			if i == h.size() - 1:
				return {"feet": h[i][1], "height": h[i][2]}
			var a: Array = h[i]
			var b: Array = h[i + 1]
			var f := (t - float(a[0])) / maxf(0.0001, float(b[0]) - float(a[0]))
			return {"feet": (a[1] as Vector3).lerp(b[1], f), "height": lerpf(a[2], b[2], f)}
	return {"feet": h[0][1], "height": h[0][2]}
