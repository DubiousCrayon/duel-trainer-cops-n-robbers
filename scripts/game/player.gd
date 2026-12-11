class_name Player
extends CharacterBody3D
## On-foot character. The local player simulates itself (no input delay) and
## broadcasts its state ~60x/s; the other player's copy interpolates ~100 ms behind.
## Movement numbers come from data/tuning.json "player" (measured from clips).

const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.2
const RADIUS := 0.35
const INTERP_DELAY := 0.1

var peer_id := 1
var is_local := false
var display_name := ""
var frozen := true                 # countdown etc.
var input_blocked := false         # pause menu open
var cam: PlayerCamera

# replicated state
var aiming := false
var crouching := false
var sprinting := false
var holding := "weapon"            # weapon | empty | consumable | plate (sets sprint speed)
var body_yaw := 0.0
var aim_yaw := 0.0
var aim_pitch := 0.0
var moving := false

var _p: Dictionary                 # tuning.player
var _crouch_t := 0.0
var _jump_cd := 0.0
var _was_on_floor := true
var _jumped_this_frame := false
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _visual: Node3D
var _gun: MeshInstance3D
var _nameplate: Label3D
var _snapshots: Array = []


func setup(id: int, local: bool, name_text: String, color: Color) -> void:
	peer_id = id
	is_local = local
	display_name = name_text
	name = "P%d" % id
	set_multiplayer_authority(id)
	_p = Data.tables.tuning.player
	_build_body(color)
	if is_local:
		cam = PlayerCamera.new()
		add_child(cam)
		cam.setup(Data.tables.tuning.camera, self, self)


func place(xform: Transform3D) -> void:
	global_position = xform.origin
	velocity = Vector3.ZERO
	var fwd := -xform.basis.z
	body_yaw = atan2(-fwd.x, -fwd.z)
	if cam:
		cam.yaw = body_yaw
		cam.pitch = -0.08
	_snapshots.clear()


# ---------------------------------------------------------------- body

func _build_body(color: Color) -> void:
	collision_layer = 2
	collision_mask = 1 | 2
	_capsule = CapsuleShape3D.new()
	_capsule.radius = RADIUS
	_capsule.height = STAND_HEIGHT
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.position.y = STAND_HEIGHT * 0.5
	add_child(_shape)

	_visual = Node3D.new()
	add_child(_visual)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = RADIUS
	cm.height = 1.45
	body.mesh = cm
	body.position.y = 0.725
	body.material_override = mat
	_visual.add_child(body)
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.15
	hm.height = 0.3
	head.mesh = hm
	head.position.y = 1.62
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.85, 0.7, 0.55)
	head.material_override = skin
	_visual.add_child(head)
	_gun = MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.07, 0.12, 0.55)
	_gun.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.12, 0.12, 0.12)
	_gun.material_override = gmat
	_visual.add_child(_gun)

	_nameplate = Label3D.new()
	_nameplate.text = display_name
	_nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_nameplate.no_depth_test = true
	_nameplate.font_size = 48
	_nameplate.pixel_size = 0.004
	_nameplate.position.y = 2.05
	_nameplate.modulate = Color(1, 1, 1, 0.9)
	_nameplate.visible = not is_local
	add_child(_nameplate)


func head_height() -> float:
	return lerpf(1.6, 1.6 - float(_p.get("crouch_camera_drop_m", 0.5)), smoothstep(0.0, 1.0, _crouch_t))


func set_nameplate_hidden(hidden: bool) -> void:
	_nameplate.visible = not hidden and not is_local


# ---------------------------------------------------------------- local control

func _unhandled_input(event: InputEvent) -> void:
	if not is_local or input_blocked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam.look(event.relative.x, event.relative.y)
	elif event.is_action_pressed("shoulder_swap"):
		cam.swap_shoulder()
	elif event.is_action_pressed("crouch") and not frozen:
		crouching = not crouching
	elif event.is_action_pressed("holster"):
		holding = "empty" if holding == "weapon" else "weapon"


func _physics_process(delta: float) -> void:
	if is_local:
		_local_move(delta)
		_send_state.rpc(global_position, velocity, body_yaw, cam.yaw, cam.pitch, _flags())
	else:
		_interpolate()
	_update_visuals(delta)


func _local_move(delta: float) -> void:
	var can_act := not frozen and not input_blocked
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back") if can_act else Vector2.ZERO
	aiming = can_act and holding == "weapon" and Input.is_action_pressed("aim")
	moving = input.length() > 0.1
	sprinting = moving and Input.is_action_pressed("sprint") and not crouching \
		and not (aiming and bool(_p.get("ads_blocks_sprint", true)))

	var speed := float(_p.walk_speed)
	if sprinting:
		speed = float(_p.sprint_speed.get(holding, _p.sprint_speed.weapon))
	elif crouching:
		speed = float(_p.crouch_walk_speed)
	if aiming:
		speed = minf(speed, float(_p.walk_speed)) * float(_p.ads_speed_mult)

	var dir := Basis(Vector3.UP, cam.yaw) * Vector3(input.x, 0.0, input.y)
	var target := Vector2(dir.x, dir.z) * speed
	var cur := Vector2(velocity.x, velocity.z)
	var sprint_ref := float(_p.sprint_speed.weapon)
	var rate := sprint_ref / maxf(0.01, float(_p.accel_time_s if target.length() >= cur.length() else _p.decel_time_s))
	if is_on_floor():
		cur = cur.move_toward(target, rate * delta)
	else:
		cur = cur.move_toward(target, rate * float(_p.air_control) * delta)
	velocity.x = cur.x
	velocity.z = cur.y

	_jumped_this_frame = false
	_jump_cd = maxf(0.0, _jump_cd - delta)
	if is_on_floor():
		if not _was_on_floor:
			_jump_cd = float(_p.bunny_hop_cooldown_s)
		if can_act and Input.is_action_just_pressed("jump") and _jump_cd <= 0.0:
			if crouching:
				crouching = false
			else:
				velocity.y = float(_p.jump_velocity)
				_jumped_this_frame = true
	_was_on_floor = is_on_floor()
	velocity.y -= float(_p.gravity) * delta
	move_and_slide()

	# Facing: turn toward movement; lock to the camera while aiming.
	var turn := deg_to_rad(float(_p.body_turn_rate_deg_s)) * delta
	if aiming:
		body_yaw = rotate_toward(body_yaw, cam.yaw, turn * 2.0)
	elif cur.length() > 0.5:
		body_yaw = rotate_toward(body_yaw, atan2(-cur.x, -cur.y), turn)
	aim_yaw = cam.yaw
	aim_pitch = cam.pitch
	cam.aiming = aiming
	cam.head_height = head_height()

	# Crouch height
	var ct := float(_p.crouch_transition_s)
	_crouch_t = move_toward(_crouch_t, 1.0 if crouching else 0.0, delta / maxf(0.01, ct))


func jumped_this_frame() -> bool:
	return _jumped_this_frame


# ---------------------------------------------------------------- replication

func _flags() -> int:
	return int(aiming) | int(crouching) << 1 | int(sprinting) << 2 | int(moving) << 3 | int(holding == "weapon") << 4


@rpc("authority", "unreliable_ordered", "call_remote")
func _send_state(pos: Vector3, vel: Vector3, b_yaw: float, a_yaw: float, a_pitch: float, flags: int) -> void:
	_snapshots.append([Time.get_ticks_msec() / 1000.0, pos, vel, b_yaw, a_yaw, a_pitch, flags])
	if _snapshots.size() > 30:
		_snapshots.pop_front()


func _interpolate() -> void:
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
	var span := maxf(0.0001, float(b[0]) - float(a[0]))
	var t := clampf((render_t - float(a[0])) / span, 0.0, 1.0)
	if render_t > float(b[0]):
		t = 1.0
	global_position = (a[1] as Vector3).lerp(b[1], t)
	velocity = b[2]
	body_yaw = lerp_angle(float(a[3]), float(b[3]), t)
	aim_yaw = lerp_angle(float(a[4]), float(b[4]), t)
	aim_pitch = lerpf(float(a[5]), float(b[5]), t)
	var f := int(b[6])
	aiming = f & 1 != 0
	crouching = f & 2 != 0
	sprinting = f & 4 != 0
	moving = f & 8 != 0
	holding = "weapon" if f & 16 != 0 else "empty"
	while _snapshots.size() > 2 and float(_snapshots[1][0]) < render_t:
		_snapshots.pop_front()


func _update_visuals(delta: float) -> void:
	if not is_local:
		var ct := float(_p.crouch_transition_s)
		_crouch_t = move_toward(_crouch_t, 1.0 if crouching else 0.0, delta / maxf(0.01, ct))
	var c := smoothstep(0.0, 1.0, _crouch_t)
	var h := lerpf(STAND_HEIGHT, CROUCH_HEIGHT, c)
	_capsule.height = h
	_shape.position.y = h * 0.5
	_visual.scale = Vector3(1, h / STAND_HEIGHT, 1)
	_visual.rotation.y = body_yaw
	_nameplate.position.y = h + 0.25
	# Gun: raised and pointing where you aim when aiming, low when running.
	_gun.visible = holding == "weapon"
	if aiming:
		_gun.position = Vector3(0.22, 1.35, -0.35)
		_gun.rotation = Vector3(aim_pitch, aim_yaw - body_yaw, 0)
	else:
		_gun.position = Vector3(0.25, 0.95, -0.25)
		_gun.rotation = Vector3(-0.5 if sprinting else -0.2, 0, 0)
