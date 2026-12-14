class_name Car
extends RigidBody3D
## A drivable car: a small hatchback like the rental, built from boxes (CarShape).
## Bullets pass through the windows (which never break) and under the car; the body,
## roof, pillars and wheels stop them. You can stand on it to shoot over things.
##
## Networking: whoever last drove the car simulates it (its "authority"); at the start of
## every round that is its owner again. The other game shows a copy that follows the
## authority's updates ~100 ms behind; that copy is still a physics body, so your car
## bumps into it with equal mass (a push costs you ~half your speed, as measured).
## Pushes are forwarded to the authority so the pushed car really moves.
## Ramming: the driver's game checks for players in the car's path and knocks them down.

const INTERP_DELAY := 0.1
const SIZE := Vector3(CarShape.WIDTH, CarShape.HEIGHT, CarShape.LENGTH)
const SEAT := CarShape.SEAT                   # driver seat (left-hand drive), local
const DOOR := CarShape.DOOR                   # where you stand to get in / land when getting out

var owner_id := 1
var vehicle_id := "fukurou_spark"
var driver := 0                     # peer id in the driver seat, 0 = empty
var throttle := 0.0                 # set by the driver's Player each frame
var steer := 0.0
var _steering: Node3D                # steering wheel mesh, turned with steer
var _steering_tilt := Basis.IDENTITY
var _steering_turn := 0.0
var handbrake := false
var arena: Node

var _p: Dictionary                  # CarModel.params
var _snapshots: Array = []
var _ram_cd: Dictionary = {}        # victim id -> seconds before they can be rammed again
var _push_cd := 0.0
var _grounded := true
var _smoke: Array[CPUParticles3D] = []
var _last_vel := Vector3.ZERO
var _engine: AudioStreamPlayer3D
var _squeal: AudioStreamPlayer3D
var _slide := 0.0

## Tyres: sliding sideways faster than this (m/s) smokes and leaves marks.
const SLIDE_SMOKE_MS := 2.6
## A change in speed this big in one physics step (m/s) counts as a crash.
const CRASH_DV := 3.5
const REAR_WHEELS := [Vector3(-CarShape.WIDTH * 0.5 + 0.13, 0.05, 1.3), Vector3(CarShape.WIDTH * 0.5 - 0.13, 0.05, 1.3)]


func setup(owner_peer: int, vid: String, color: Color) -> void:
	owner_id = owner_peer
	vehicle_id = vid if Data.tables.vehicles.vehicles.has(vid) else Data.vehicle_ids()[0]
	name = "Car%d" % owner_peer
	add_to_group(SoundCues.GROUP)
	set_multiplayer_authority(Net.sim_peer(owner_peer))
	_p = CarModel.params(Data.vehicle_physics(vehicle_id), Data.tables.tuning.vehicle)
	mass = 1200.0
	collision_layer = 4
	collision_mask = 1 | 4
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 12
	custom_integrator = false
	var pm := PhysicsMaterial.new()
	pm.friction = 0.0
	pm.bounce = 0.05
	physics_material_override = pm
	_build(color)
	for w in REAR_WHEELS:
		var sm := Effects.make_tyre_smoke()
		sm.position = w
		add_child(sm)
		_smoke.append(sm)
	var ecfg: Dictionary = Data.tables.get("sounds", {}).get("sources", {}).get("car_engine", {})
	_engine = GameAudio.make_loop("car/engine_loop", self, float(ecfg.get("max_m", 70.0)))
	_squeal = GameAudio.make_loop("fx/tyre_squeal_loop", self, 60.0)


func is_sim() -> bool:
	return is_multiplayer_authority()


## Engine noise while someone is in the driver's seat (see SoundCues).
func sound_cues(out: Array) -> void:
	if driver == 0:
		return
	var cfg: Dictionary = Data.tables.get("sounds", {}).get("sources", {}).get("car_engine", {})
	var r := minf(float(cfg.get("idle_m", 25.0)) + speed_kmh() * float(cfg.get("per_kmh_m", 0.3)), float(cfg.get("max_m", 70.0)))
	out.append({"kind": "car_engine", "pos": global_position + Vector3(0, 0.6, 0), "radius": r, "key": sound_key()})


func sound_key() -> String:
	return "car:%d" % owner_id


func speed_kmh() -> float:
	return Vector2(linear_velocity.x, linear_velocity.z).length() * CarModel.KMH


func seat_position() -> Vector3:
	return global_transform * SEAT


func door_position() -> Vector3:
	return global_transform * DOOR


func yaw() -> float:
	return rotation.y


func display_name() -> String:
	return Data.display_name("vehicles", vehicle_id)


## New round: park it here, owner simulates it again.
func park(xf: Transform3D) -> void:
	set_multiplayer_authority(Net.sim_peer(owner_id))
	driver = 0
	throttle = 0.0
	steer = 0.0
	handbrake = false
	_snapshots.clear()
	global_transform = xf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)


## Everyone: who drives and who simulates. Called through arena RPCs.
func set_driver(peer: int) -> void:
	driver = peer
	if peer != 0 and get_multiplayer_authority() != Net.sim_peer(peer):
		set_multiplayer_authority(Net.sim_peer(peer))
		_snapshots.clear()


# ---------------------------------------------------------------- body

func _build(color: Color) -> void:
	# Physics: lower body, a narrower cabin on top, and wheel spheres it rides on.
	var lower := CollisionShape3D.new()
	var lb := BoxShape3D.new()
	lb.size = Vector3(SIZE.x, CarShape.BELT - 0.22, SIZE.z)
	lower.shape = lb
	lower.position.y = (CarShape.BELT + 0.22) * 0.5
	add_child(lower)
	var cabin := CollisionShape3D.new()
	var cb := BoxShape3D.new()
	cb.size = Vector3(SIZE.x - 0.12, SIZE.y - CarShape.BELT, CarShape.REAR_GLASS_BASE_Z - CarShape.WINDSHIELD_BASE_Z - 0.3)
	cabin.shape = cb
	cabin.position = Vector3(0, (SIZE.y + CarShape.BELT) * 0.5, (CarShape.REAR_GLASS_BASE_Z + CarShape.WINDSHIELD_BASE_Z) * 0.5)
	add_child(cabin)
	for x in [-0.7, 0.7]:
		for z in [-1.3, 1.3]:
			var ws := CollisionShape3D.new()
			var sp := SphereShape3D.new()
			sp.radius = 0.3
			ws.shape = sp
			ws.position = Vector3(x, 0.3, z)
			add_child(ws)

	# Looks: the rental's white body with an orange and green livery, tinted glass, and a
	# thin strip along the roof in the owner's colour so you can tell whose car it is.
	var paint := _mat(Color(0.93, 0.92, 0.88))
	var orange := _mat(Color(0.95, 0.5, 0.12))
	var green := _mat(Color(0.3, 0.68, 0.25))
	var owner := _mat(color)
	var trim := _mat(Color(0.35, 0.36, 0.38))
	var dark := _mat(Color(0.08, 0.08, 0.09))
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.25, 0.32, 0.36, 0.38)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.metallic = 0.5
	glass.roughness = 0.1
	for part in CarShape.solids():
		var box: AABB = part[0]
		if part[1] == "wheel":
			continue
		_mesh(box.size, box.get_center(), paint)
	var hw := SIZE.x * 0.5
	var hl := SIZE.z * 0.5
	# bumpers; orange side stripe, green lower-rear band and hood stripe
	_mesh(Vector3(SIZE.x + 0.04, 0.2, 0.12), Vector3(0, 0.42, -hl - 0.02), trim)
	_mesh(Vector3(SIZE.x + 0.04, 0.2, 0.12), Vector3(0, 0.42, hl + 0.02), trim)
	for sx in [-1.0, 1.0]:
		_mesh(Vector3(0.02, 0.12, SIZE.z * 0.8), Vector3(sx * (hw + 0.005), 0.66, 0.0), orange)
		_mesh(Vector3(0.02, 0.26, 1.1), Vector3(sx * (hw + 0.005), 0.5, hl - 0.6), green)
		_mesh(Vector3(0.08, 0.02, CarShape.ROOF_BACK_Z - CarShape.ROOF_FRONT_Z),
			Vector3(sx * (hw - 0.1), CarShape.HEIGHT + 0.005, (CarShape.ROOF_BACK_Z + CarShape.ROOF_FRONT_Z) * 0.5), owner)
	_mesh(Vector3(0.3, 0.02, 1.2), Vector3(-0.3, CarShape.BELT + 0.005, -hl + 0.6), green)
	for w in CarShape.windows():
		var m := _mesh(w[1], w[0], glass)
		m.rotation.x = -float(w[2]) if absf(float(w[2])) > 0.0 else 0.0
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for x in [-hw + 0.13, hw - 0.13]:
		for z in [-1.3, 1.3]:
			var wm := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.3
			cm.bottom_radius = 0.3
			cm.height = 0.22
			wm.mesh = cm
			wm.material_override = dark
			wm.rotation.z = PI * 0.5
			wm.position = Vector3(x, 0.3, z)
			add_child(wm)
	# Dashboard under the windscreen and the steering wheel in front of the driver.
	_mesh(Vector3(SIZE.x - 0.24, 0.1, 0.34), Vector3(0, CarShape.BELT + 0.02, CarShape.WINDSHIELD_BASE_Z + 0.2), trim)
	var sw := CarShape.STEERING_WHEEL
	var tilt := Basis(Vector3.RIGHT, PI * 0.5 - CarShape.STEERING_TILT)    # torus axis +Y -> toward the driver
	var col := _mesh(Vector3(0.05, 0.05, 0.34), Vector3.ZERO, dark)
	col.basis = tilt * Basis(Vector3.RIGHT, -PI * 0.5)
	col.position = sw + tilt * Vector3(0, -0.17, 0)
	_steering = Node3D.new()
	_steering.basis = tilt
	_steering_tilt = tilt
	_steering.position = sw
	add_child(_steering)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = CarShape.STEERING_RADIUS - 0.022
	tm.outer_radius = CarShape.STEERING_RADIUS + 0.022
	tm.rings = 24
	tm.ring_segments = 8
	rim.mesh = tm
	rim.material_override = dark
	_steering.add_child(rim)
	var spoke := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(CarShape.STEERING_RADIUS * 2.0, 0.02, 0.035)
	spoke.mesh = sb
	spoke.material_override = dark
	_steering.add_child(spoke)

	# headlights / tail lights so you can tell front from back
	var head := _mat(Color(1, 1, 0.85))
	head.emission_enabled = true
	head.emission = Color(1, 1, 0.8)
	var tail := _mat(Color(0.8, 0.05, 0.05))
	for x in [-0.6, 0.6]:
		_mesh(Vector3(0.32, 0.12, 0.04), Vector3(x, 0.72, -hl - 0.01), head)
		_mesh(Vector3(0.28, 0.2, 0.04), Vector3(x, 0.74, hl + 0.01), tail)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.5
	return m


func _mesh(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.position = pos
	add_child(m)
	return m


## Does a bullet path hit the car's solid parts? Windows and the gap underneath are open.
func bullet_hit(from: Vector3, to: Vector3) -> Dictionary:
	var inv := global_transform.affine_inverse()
	var h := CarShape.bullet_hit_local(inv * from, inv * to)
	if h.is_empty():
		return {}
	var p: Vector3 = global_transform * (h.point as Vector3)
	return {"point": p, "t": float(h.t), "part": h.part}


# ---------------------------------------------------------------- simulation

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not is_sim():
		_follow(state)
		return
	var dt := state.step
	var basis := state.transform.basis
	var fwd_dir := -basis.z
	var right := basis.x
	var v := state.linear_velocity
	var s := {"fwd": v.dot(fwd_dir), "lat": v.dot(right), "yaw_rate": state.angular_velocity.y}
	_grounded = _ground_check(state)
	var drv := driver != 0
	var n := CarModel.step(_p, s, throttle if drv else 0.0, steer if drv else 0.0, handbrake and drv, drv, _grounded, dt)
	var planar: Vector3 = fwd_dir * float(n.fwd) + right * float(n.lat)
	state.linear_velocity = Vector3(planar.x, v.y, planar.z)
	state.angular_velocity = Vector3(0, float(n.yaw_rate), 0)
	_forward_pushes(state)


func _ground_check(state: PhysicsDirectBodyState3D) -> bool:
	var space := state.get_space_state()
	var from := state.transform.origin + Vector3(0, 0.5, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -0.75, 0), 1)
	q.exclude = [get_rid()]
	return not space.intersect_ray(q).is_empty()


## Copy on the other game: steer the body toward the authority's (delayed) state.
func _follow(state: PhysicsDirectBodyState3D) -> void:
	if _snapshots.is_empty():
		return
	var render_t := Time.get_ticks_msec() / 1000.0 - INTERP_DELAY
	var a: Array = _snapshots[0]
	var b: Array = _snapshots[_snapshots.size() - 1]
	for i in range(_snapshots.size() - 1):
		if _snapshots[i][0] <= render_t and _snapshots[i + 1][0] >= render_t:
			a = _snapshots[i]
			b = _snapshots[i + 1]
			break
	var f := clampf((render_t - float(a[0])) / maxf(0.0001, float(b[0]) - float(a[0])), 0.0, 1.0)
	if render_t > float(b[0]):
		f = 1.0
	var target: Vector3 = (a[1] as Vector3).lerp(b[1], f)
	var target_yaw := lerp_angle(float(a[2]), float(b[2]), f)
	var vel: Vector3 = (a[3] as Vector3).lerp(b[3], f)
	var pos := state.transform.origin
	if pos.distance_to(target) > 3.0:
		state.transform = Transform3D(Basis(Vector3.UP, target_yaw), target)
		state.linear_velocity = vel
		return
	state.linear_velocity = vel + (target - pos) * 12.0
	var yaw_err := wrapf(target_yaw - state.transform.basis.get_euler().y, -PI, PI)
	state.angular_velocity = Vector3(0, yaw_err * 12.0, 0)
	while _snapshots.size() > 2 and float(_snapshots[1][0]) < render_t:
		_snapshots.pop_front()


func _physics_process(delta: float) -> void:
	_tyre_fx()
	_crash_check()
	if is_sim():
		_send.rpc(global_position, rotation.y, linear_velocity, driver)
		if driver != 0:
			_check_rams(delta)
	_push_cd = maxf(0.0, _push_cd - delta)


@rpc("authority", "unreliable_ordered", "call_remote")
func _send(pos: Vector3, yaw_v: float, vel: Vector3, drv: int) -> void:
	_snapshots.append([Time.get_ticks_msec() / 1000.0, pos, yaw_v, vel])
	if _snapshots.size() > 30:
		_snapshots.pop_front()
	driver = drv


# ---------------------------------------------------------------- sound

## Engine pitch follows speed; the engine and its indicator carry the same distance.
## Tyres squeal while sliding.
func _process(_delta: float) -> void:
	# Steering wheel follows the driver's steer (the driving game's own input; copies stay straight).
	_steering_turn = move_toward(_steering_turn, -steer * 1.6 if driver != 0 else 0.0, _delta * 8.0)
	_steering.basis = _steering_tilt * Basis(Vector3.UP, _steering_turn)
	var cfg: Dictionary = Data.tables.get("sounds", {}).get("audio", {}).get("car", {})
	var src: Dictionary = Data.tables.get("sounds", {}).get("sources", {}).get("car_engine", {})
	var running := driver != 0
	if _engine and _engine.stream:
		if running and not _engine.playing:
			_engine.play()
		elif not running and _engine.playing:
			_engine.stop()
		if running:
			var kmh := speed_kmh()
			var top := float(_p.get("vmax", 30.0)) * CarModel.KMH
			var f := clampf(kmh / maxf(1.0, top), 0.0, 1.0)
			_engine.pitch_scale = lerpf(float(cfg.get("idle_pitch", 0.75)), float(cfg.get("top_pitch", 1.9)), f)
			_engine.volume_db = float(cfg.get("engine_db", -17.0)) + f * 4.0
			_engine.max_distance = minf(float(src.get("max_m", 70.0)), float(src.get("idle_m", 25.0)) + float(src.get("per_kmh_m", 0.3)) * kmh)
	if _squeal and _squeal.stream:
		if _slide > 0.0 and not _squeal.playing:
			_squeal.play()
		elif _slide <= 0.0 and _squeal.playing:
			_squeal.stop()
		_squeal.volume_db = float(cfg.get("squeal_db", -9.0)) + linear_to_db(maxf(0.05, _slide))
		_squeal.pitch_scale = 0.9 + 0.2 * _slide


# ---------------------------------------------------------------- effects

## Smoke and skid marks while the tyres slide sideways (drifts, handbrake turns). Every
## game works this out from the car's own motion, so the copy smokes too.
func _tyre_fx() -> void:
	var fx: Effects = arena.effects if arena else null
	var v := linear_velocity
	var lat := absf(v.dot(global_transform.basis.x))
	var on_ground := _grounded if is_sim() else absf(v.y) < 1.5
	var slide := clampf((lat - SLIDE_SMOKE_MS) / 6.0, 0.0, 1.0) if on_ground else 0.0
	_slide = slide
	for i in REAR_WHEELS.size():
		var sm := _smoke[i]
		sm.emitting = slide > 0.0
		if fx == null:
			continue
		var key := "%s:%d" % [name, i]
		if slide > 0.0:
			var at: Vector3 = global_transform * (REAR_WHEELS[i] as Vector3)
			at.y = global_position.y
			fx.skid(key, at, slide)
		else:
			fx.skid_end(key)


## Hard hits shake the driver's camera.
func _crash_check() -> void:
	var v := linear_velocity
	var dv := Vector3(v.x - _last_vel.x, 0.0, v.z - _last_vel.z).length()
	_last_vel = v
	if dv < CRASH_DV or arena == null:
		return
	var me: Player = arena.players.get(Net.my_id())
	if me and me.car == self and me.cam:
		me.cam.shake(clampf(dv / 20.0, 0.15, 1.0))
	if arena.audio:
		arena.audio.crash(global_position, dv / 15.0)


# ---------------------------------------------------------------- pushing

## We are simulating and touching another car's copy: tell its simulator how hard we push.
func _forward_pushes(state: PhysicsDirectBodyState3D) -> void:
	if _push_cd > 0.0:
		return
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i)
		if other and other.has_meta("glass_id") and arena:
			arena.world.on_glass_hit(other)    # cars smash shop windows (the sill stops them)
			continue
		if other is Car and not (other as Car).is_sim():
			var nrm := -state.get_contact_local_normal(i)    # from us into them
			nrm.y = 0.0
			if nrm.length() < 0.1:
				continue
			nrm = nrm.normalized()
			var push := state.linear_velocity.dot(nrm)
			if push > 0.5:
				(other as Car)._pushed.rpc_id(other.get_multiplayer_authority(), nrm * push)
				_push_cd = 1.0 / 30.0
				return


## On the pushed car's simulator: move along with the pusher's bumper (equal mass, sticky).
@rpc("any_peer", "unreliable_ordered")
func _pushed(push_vel: Vector3) -> void:
	if not is_sim():
		return
	var dir := push_vel.normalized()
	var along := linear_velocity.dot(dir)
	var want := push_vel.length()
	if along < want:
		linear_velocity += dir * (want - along)


# ---------------------------------------------------------------- ramming

func _check_rams(delta: float) -> void:
	for id in _ram_cd.keys():
		_ram_cd[id] = float(_ram_cd[id]) - delta
		if float(_ram_cd[id]) <= 0.0:
			_ram_cd.erase(id)
	if arena == null:
		return
	var ram: Dictionary = Data.tables.tuning.vehicle.ram
	var v := Vector3(linear_velocity.x, 0, linear_velocity.z)
	if v.length() * CarModel.KMH < float(ram.get("min_speed_kmh", 5.0)):
		return
	var inv := global_transform.affine_inverse()
	for id in arena.players:
		var p: Player = arena.players[id]
		if id == driver or p.in_vehicle or p.dead or _ram_cd.has(id):
			continue
		var local := inv * (p.global_position + Vector3(0, 0.9, 0))
		var pad := 0.35
		if absf(local.x) < SIZE.x * 0.5 + pad and absf(local.z) < SIZE.z * 0.5 + pad and local.y < SIZE.y + 0.5:
			# Only if the car is moving into them, not them walking into a slow car's side.
			var to_p := p.global_position - global_position
			to_p.y = 0
			if v.dot(to_p) <= 0.0 and v.length() < 8.0:
				continue
			_ram_cd[id] = 2.5
			var fling := v * float(ram.get("fling_speed_mult", 0.6)) + Vector3(0, 3.0, 0)
			if p.is_local:
				p.knock_down(fling)        # you, or the AI on the host
			else:
				p.knock_down_remote.rpc_id(id, fling)
