extends Node3D
## Smoke and gas grenades (numbers in data/grenades.json, placeholders until measured).
##
## - The thrower's game spawns the grenade at once and tells the other game, and both
##   simulate the flight (bounces off the world).
## - The HOST decides where it goes off and tells everyone, so both games put the cloud
##   in the same place. The host also applies gas damage (straight to health) to anyone
##   inside, credited to the thrower.
## - Smoke blocks sight; while a player is behind or inside smoke their nameplate hides.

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
	_nades.clear()
	clouds.clear()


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
	mat.albedo_color = Color(0.55, 0.6, 0.55) if kind == "smoke" else Color(0.45, 0.6, 0.15)
	m.material_override = mat
	add_child(m)
	m.global_position = origin
	var g: Dictionary = Data.tables.grenades.grenades[kind]
	_nades.append({"id": gid, "kind": kind, "pos": origin, "vel": vel, "fuse": float(g.fuse_s),
		"thrower": thrower, "node": m})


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


@rpc("authority", "call_local", "reliable")
func _detonate(gid: int, kind: String, thrower: int, pos: Vector3) -> void:
	for n in _nades:
		if int(n.id) == gid:
			(n.node as Node).queue_free()
			_nades.erase(n)
			break
	var g: Dictionary = Data.tables.grenades.grenades[kind]
	var c := {"id": gid, "kind": kind, "center": pos + Vector3(0, float(g.radius_m) * 0.3, 0), "radius": float(g.radius_m),
		"left": float(g.duration_s), "total": float(g.duration_s), "thrower": thrower,
		"dps": float(g.get("damage_per_s", 0)), "ignores_armor": bool(g.get("ignores_armor", false)), "carry": {}}
	_build_cloud(c)
	clouds.append(c)
	if OS.get_cmdline_user_args().size() > 0:
		print("Grenades: %s went off at %s" % [kind, pos.snappedf(0.1)])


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
