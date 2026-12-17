extends Node3D
## Smoke, gas, frag and flash grenades (numbers in data/grenades.json, placeholders until measured).
##
## - The thrower's game spawns the grenade at once and tells the other game, and both
##   simulate the flight (bounces off the world).
## - The HOST decides where it goes off and tells everyone, so both games put the cloud
##   in the same place. The host also applies gas damage (straight to health) to anyone
##   inside, credited to the thrower.
## - Smoke blocks sight; while a player is behind or inside smoke their nameplate hides.
## - Frag: one blast. The host hurts everyone with a clear line to it (walls and car bodies
##   shield you; inside a car you take part of it), credited to the thrower.
## - Flash: one bang. Every game blinds the players it runs itself (you; the host also its
##   bots) by how directly they were looking at it and how close it was.
## - Every game also plays the sounds and reports them to the HUD's sound indicators.

const GRAVITY := 9.8
const BOUNCE := 0.35
const GROW_S := 1.5
const FADE_S := 2.0

var arena: Node
var combat: Node
var clouds: Array = []          # {id, kind, center, radius, left, total, thrower, node, mat, carry:{}}
var _nades: Array = []          # {id, kind, pos, vel, fuse, thrower, node}
var _next_id := 1
var _ball_mesh: SphereMesh
var _fx: Array = []             # blast effects fading out: {node, light, mats, age, life}

const COLORS := {"smoke": Color(0.55, 0.6, 0.55), "gas": Color(0.45, 0.6, 0.15),
	"frag": Color(0.25, 0.3, 0.2), "flash": Color(0.3, 0.32, 0.36)}
## World and car bodies (players don't shield each other from a blast).
const BLAST_MASK := 1 | 4


func _ready() -> void:
	name = "Grenades"
	_ball_mesh = SphereMesh.new()
	_ball_mesh.radius = 0.06
	_ball_mesh.height = 0.12


## New round: remove everything.
func clear_all() -> void:
	for n in _nades:
		(n.node as Node).queue_free()
	for c in clouds:
		(c.node as Node).queue_free()
	for f in _fx:
		(f.node as Node).queue_free()
	_nades.clear()
	clouds.clear()
	_fx.clear()


## Local player throws. Returns nothing; counts are tracked by the player.
func throw_local(thrower: int, kind: String, origin: Vector3, vel: Vector3) -> void:
	var gid := thrower * 1000 + _next_id
	_next_id += 1
	_spawn(gid, thrower, kind, origin, vel)
	_remote_throw.rpc(gid, thrower, kind, origin, vel)


@rpc("any_peer", "reliable", "call_remote")
func _remote_throw(gid: int, thrower: int, kind: String, origin: Vector3, vel: Vector3) -> void:
	if multiplayer.get_remote_sender_id() != Net.sim_peer(thrower) or not Data.tables.grenades.grenades.has(kind):
		return
	_spawn(gid, thrower, kind, origin, vel)


func _spawn(gid: int, thrower: int, kind: String, origin: Vector3, vel: Vector3) -> void:
	if Net.is_host():
		MatchManager.stats.grenade(thrower)
	var who = arena.players.get(thrower) if arena else null
	if who:
		who.on_throw()
	var m := MeshInstance3D.new()
	m.mesh = _ball_mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COLORS.get(kind, Color(0.4, 0.4, 0.4))
	m.material_override = mat
	add_child(m)
	m.global_position = origin
	var g: Dictionary = Data.tables.grenades.grenades[kind]
	_nades.append({"id": gid, "kind": kind, "pos": origin, "vel": vel, "fuse": float(g.fuse_s),
		"thrower": thrower, "node": m})
	var t: Dictionary = Data.tables.grenades.throw
	_noise("fx/nade_pin", origin, float(t.get("pin_sound_m", 6.0)), -6.0, "grenade", "nade:%d" % gid, -1.0, thrower)


## Where a grenade thrown this way would fly (for the aiming arc). Stops at the first hit.
static func predict(space: PhysicsDirectSpaceState3D, origin: Vector3, vel: Vector3, seconds: float, exclude: Array) -> PackedVector3Array:
	var pts := PackedVector3Array([origin])
	var pos := origin
	var v := vel
	var dt := 1.0 / 30.0
	var t := 0.0
	while t < seconds:
		v.y -= GRAVITY * dt
		var to := pos + v * dt
		var q := PhysicsRayQueryParameters3D.create(pos, to, 1, exclude)
		var hit := space.intersect_ray(q)
		if hit:
			pts.append(hit.position)
			break
		pos = to
		pts.append(pos)
		t += dt
	return pts


func _physics_process(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	var keep: Array = []
	for n in _nades:
		var v: Vector3 = n.vel
		var pos: Vector3 = n.pos
		v.y -= GRAVITY * delta
		var to := pos + v * delta
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos, to, 1))
		if hit:
			var nrm: Vector3 = hit.normal
			if v.length() > 2.5:
				var t: Dictionary = Data.tables.grenades.throw
				_noise("fx/nade_bounce", hit.position, float(t.get("bounce_sound_m", 12.0)),
					linear_to_db(clampf(v.length() / 15.0, 0.15, 1.0)), "grenade", "nade:%d" % int(n.id), -1.0, int(n.thrower))
			v = v.bounce(nrm) * BOUNCE
			if nrm.y > 0.7 and v.length() < 1.0:
				v = Vector3.ZERO
			pos = hit.position + nrm * 0.06
		else:
			pos = to
		n.vel = v
		n.pos = pos
		(n.node as Node3D).global_position = pos
		n.fuse = float(n.fuse) - delta
		if float(n.fuse) <= 0.0 and Net.is_host():
			_detonate.rpc(int(n.id), str(n.kind), int(n.thrower), pos)
			continue
		if float(n.fuse) < -2.0:   # host never answered (left?): drop it
			(n.node as Node).queue_free()
			continue
		keep.append(n)
	_nades = keep
	_tick_clouds(delta)
	_tick_fx(delta)


@rpc("authority", "call_local", "reliable")
func _detonate(gid: int, kind: String, thrower: int, pos: Vector3) -> void:
	for n in _nades:
		if int(n.id) == gid:
			(n.node as Node).queue_free()
			_nades.erase(n)
			break
	var g: Dictionary = Data.tables.grenades.grenades[kind]
	if OS.get_cmdline_user_args().size() > 0:
		print("Grenades: %s went off at %s" % [kind, pos.snappedf(0.1)])
	if kind == "frag" or kind == "flash":
		_blast(kind, g, thrower, pos)
		return
	_noise("fx/nade_hiss", pos, float(g.get("sound_m", 35.0)), -4.0, "grenade", "", 1.0, thrower)
	var c := {"id": gid, "kind": kind, "center": pos + Vector3(0, float(g.radius_m) * 0.3, 0), "radius": float(g.radius_m),
		"left": float(g.duration_s), "total": float(g.duration_s), "thrower": thrower,
		"dps": float(g.get("damage_per_s", 0)), "ignores_armor": bool(g.get("ignores_armor", false)), "carry": {}}
	_build_cloud(c)
	clouds.append(c)


func _build_cloud(c: Dictionary) -> void:
	var root := Node3D.new()
	add_child(root)
	root.global_position = c.center
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var smoke: bool = c.kind == "smoke"
	if smoke:
		# Write depth so overlapping puffs don't flicker in sort order.
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	mat.albedo_color = Color(0.82, 0.83, 0.85, 0.93) if smoke else Color(0.55, 0.75, 0.2, 0.32)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(c.id)
	var r: float = c.radius
	var count := 26 if smoke else 14
	for i in count:
		var puff := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var pr := rng.randf_range(0.35, 0.55) * r
		sm.radius = pr
		sm.height = pr * 1.6
		puff.mesh = sm
		puff.material_override = mat
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.35), rng.randf_range(-1, 1))
		puff.position = d.limit_length(1.0) * (r - pr)
		root.add_child(puff)
	root.scale = Vector3.ONE * 0.05
	c.node = root
	c.mat = mat
	c.base_alpha = mat.albedo_color.a


func _tick_clouds(delta: float) -> void:
	var keep: Array = []
	for c in clouds:
		c.left = float(c.left) - delta
		var age: float = float(c.total) - float(c.left)
		var root: Node3D = c.node
		root.scale = Vector3.ONE * clampf(age / GROW_S, 0.05, 1.0)
		var mat: StandardMaterial3D = c.mat
		mat.albedo_color.a = float(c.base_alpha) * clampf(float(c.left) / FADE_S, 0.0, 1.0)
		if Net.is_host() and float(c.dps) > 0.0 and age > 0.3:
			_gas_damage(c, delta)
		if float(c.left) <= 0.0:
			root.queue_free()
			continue
		keep.append(c)
	clouds = keep


## Host: gas hurts anyone whose chest is inside the cloud (thrower included).
func _gas_damage(c: Dictionary, delta: float) -> void:
	var r := float(c.radius) * root_scale(c)
	for id in arena.players:
		var p: Player = arena.players[id]
		if combat.is_dead(id) or p.in_vehicle:
			continue
		var chest := p.global_position + Vector3(0, 1.1, 0)
		if chest.distance_to(c.center) > r:
			continue
		var carry: Dictionary = c.carry
		carry[id] = float(carry.get(id, 0.0)) + float(c.dps) * delta
		var whole := int(floor(float(carry[id])))
		if whole > 0:
			carry[id] = float(carry[id]) - whole
			combat.damage_from(int(c.thrower), id, whole, bool(c.ignores_armor))


func root_scale(c: Dictionary) -> float:
	return (c.node as Node3D).scale.x


## Does smoke block the straight line between two points?
func blocks_view(from: Vector3, to: Vector3) -> bool:
	for c in clouds:
		if c.kind != "smoke" or float(c.left) < FADE_S * 0.5:
			continue
		var r := float(c.radius) * 0.85 * root_scale(c)
		if r < 0.5:
			continue
		var center: Vector3 = c.center
		if from.distance_to(center) < r or to.distance_to(center) < r:
			return true
		if not Geometry3D.segment_intersects_sphere(from, to, center, r).is_empty():
			return true
	return false


# ---------------------------------------------------------------- frag and flash

## A frag in the air or on the ground near `at`, thrown at least `seen_after` seconds ago
## by someone else (for the AI to run from). Vector3.INF if none.
func live_frag_near(at: Vector3, me: int, seen_after: float) -> Vector3:
	for n in _nades:
		if str(n.kind) != "frag" or int(n.thrower) == me:
			continue
		var g: Dictionary = Data.tables.grenades.grenades.frag
		if float(g.fuse_s) - float(n.fuse) < seen_after:
			continue
		var pos: Vector3 = n.pos
		if Vector2(at.x - pos.x, at.z - pos.z).length() < float(g.radius_m) * 0.9:
			return pos
	return Vector3.INF


## A sound at a point, and the matching sound-indicator cue.
## owner: who made it (they don't get an indicator for their own grenade's clinks).
func _noise(key: String, pos: Vector3, radius: float, db: float, cue: String, cue_key := "", hold := -1.0, owner := 0) -> void:
	if arena == null:
		return
	if arena.audio:
		arena.audio.play_at(key, pos, radius, db)
	if arena.sound_cues:
		arena.sound_cues.emit(cue, pos, radius, cue_key, hold, owner)


## Every game: the bang, the light, and its effect on the players this game runs.
func _blast(kind: String, g: Dictionary, thrower: int, pos: Vector3) -> void:
	var frag := kind == "frag"
	var centre := pos + Vector3(0, 0.25, 0)
	_noise("fx/frag_explode" if frag else "fx/flash_bang", centre, float(g.get("sound_m", 120.0)), 0.0,
		"explosion", "", 1.2)
	_blast_fx(centre, frag)
	if frag:
		if Net.is_host():
			_frag_damage(g, thrower, centre)
		var me = arena.players.get(Net.my_id()) if arena else null
		if me and not me.dead and me.cam:
			var d: float = me.global_position.distance_to(pos)
			me.cam.shake(clampf(1.2 - d / float(g.radius_m) * 0.6, 0.0, 1.0) if d < float(g.radius_m) * 2.5 else 0.0)
		return
	for id in arena.players:
		var p: Player = arena.players[id]
		if p.is_local and not p.dead:
			var amt := flash_amount(g, p, centre)
			if amt.x > 0.0 or amt.y > 0.0:
				p.flash(amt.x, amt.y)


## How long a flash at `centre` blinds (x) and deafens (y) player p: nothing through
## walls, car bodies or smoke; less the further away and the more they look away.
func flash_amount(g: Dictionary, p: Player, centre: Vector3) -> Vector2:
	var eye := p.global_position + Vector3(0, p.head_height(), 0)
	var d := eye.distance_to(centre)
	var deaf := Blast.flash_deafen(g, d)
	if d > float(g.radius_m):
		return Vector2.ZERO
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(centre, eye, BLAST_MASK)
	if p.car:
		q.exclude = [p.car.get_rid()]
	if space.intersect_ray(q) or blocks_view(centre, eye):
		return Vector2(0.0, deaf * 0.5)
	var look := Vector3.FORWARD
	if p.cam and p.cam.camera:
		look = -p.cam.camera.global_basis.z
	return Vector2(Blast.flash_blind(g, d, look.normalized().dot((centre - eye).normalized())), deaf)


## Host: frag damage to everyone the blast can reach.
func _frag_damage(g: Dictionary, thrower: int, centre: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var r := float(g.radius_m)
	for id in arena.players:
		var p: Player = arena.players[id]
		if combat.is_dead(id):
			continue
		var dmg := Blast.frag_damage(g, centre.distance_to(p.global_position + Vector3(0, 1.0, 0)))
		if dmg <= 0:
			continue
		if p.in_vehicle:
			dmg = int(round(dmg * float(g.get("car_mult", 0.5))))
		else:
			var clear := false
			for h: float in [0.3, 1.1, p.head_height() - 0.1]:
				var q := PhysicsRayQueryParameters3D.create(centre, p.global_position + Vector3(0, h, 0), BLAST_MASK)
				if not space.intersect_ray(q):
					clear = true
					break
			if not clear:
				continue
		if dmg > 0 and centre.distance_to(p.global_position) < r + 1.0:
			combat.damage_from(thrower, id, dmg, bool(g.get("ignores_armor", false)), str(g.get("name", "Frag")))


func _blast_fx(centre: Vector3, frag: bool) -> void:
	var root := Node3D.new()
	add_child(root)
	root.global_position = centre + Vector3(0, 0.5 if frag else 0.2, 0)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3) if frag else Color(0.92, 0.95, 1.0)
	light.light_energy = 8.0 if frag else 16.0
	light.omni_range = 9.0 if frag else 14.0
	light.shadow_enabled = false
	root.add_child(light)
	var mats: Array = []
	var puffs: Array = []
	# The fireball / white flash.
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	ball.mesh = sm
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_color = Color(1.0, 0.5, 0.12, 0.85) if frag else Color(1, 1, 1, 0.95)
	ball.material_override = bm
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.scale = Vector3.ONE * (1.2 if frag else 0.8)
	root.add_child(ball)
	mats.append(bm)
	# A white-hot core that adds light on top of whatever is behind it.
	var core := MeshInstance3D.new()
	core.mesh = sm
	var cm := StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	cm.albedo_color = Color(1.0, 0.85, 0.5, 1.0) if frag else Color(1, 1, 1, 1)
	core.material_override = cm
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.scale = Vector3.ONE * 0.7
	root.add_child(core)
	mats.append(cm)
	if frag:
		# Dust and smoke thrown up around it.
		var dm := StandardMaterial3D.new()
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.albedo_color = Color(0.32, 0.29, 0.25, 0.75)
		var rng := RandomNumberGenerator.new()
		rng.randomize()

		for i in 9:
			var puff := MeshInstance3D.new()
			var pm := SphereMesh.new()
			pm.radius = rng.randf_range(0.5, 0.9)
			pm.height = pm.radius * 1.6
			puff.mesh = pm
			puff.material_override = dm
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			puff.position = Vector3(rng.randf_range(-1, 1), rng.randf_range(0.0, 0.8), rng.randf_range(-1, 1)).limit_length(1.0) * 1.6
			root.add_child(puff)
			puffs.append(puff)
		mats.insert(1, dm)
	_fx.append({"node": root, "light": light, "ball": ball, "mats": mats, "puffs": puffs, "age": 0.0,
		"life": 1.6 if frag else 0.5, "frag": frag})


func _tick_fx(delta: float) -> void:
	var keep: Array = []
	for f in _fx:
		f.age = float(f.age) + delta
		var k := clampf(float(f.age) / float(f.life), 0.0, 1.0)
		var light: OmniLight3D = f.light
		light.light_energy = (8.0 if f.frag else 16.0) * pow(1.0 - minf(1.0, k * 3.0), 2.0)
		var ball: MeshInstance3D = f.ball
		ball.scale = Vector3.ONE * lerpf(1.2, 2.6, minf(1.0, k * 4.0)) if f.frag else Vector3.ONE * lerpf(0.8, 2.0, k)
		var bm: StandardMaterial3D = f.mats[0]
		bm.albedo_color.a = (0.9 if f.frag else 0.95) * (1.0 - minf(1.0, k * (4.0 if f.frag else 1.0)))
		if f.frag:
			var dm: StandardMaterial3D = f.mats[1]
			dm.albedo_color.a = 0.75 * (1.0 - k)
			for puff: Node3D in f.puffs:
				puff.scale = Vector3.ONE * lerpf(0.5, 1.6, sqrt(k))
				puff.position += puff.position.normalized() * delta * 1.2 + Vector3(0, delta * 0.6, 0)
		var cm: StandardMaterial3D = f.mats[-1]
		cm.albedo_color.a = 1.0 - minf(1.0, k * (6.0 if f.frag else 2.0))
		if k >= 1.0:
			(f.node as Node).queue_free()
			continue
		keep.append(f)
	_fx = keep
