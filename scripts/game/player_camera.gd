class_name PlayerCamera
extends Node3D
## Over-the-shoulder camera (measured from reference clips):
## - 59 deg vertical FOV (90 horizontal at 16:9), right shoulder by default
## - right-click aim mostly moves the camera IN (1.9 m -> 1.1 m) with a slight FOV narrow
## - X swaps shoulder with a 0.22 s eased slide
## A SpringArm pulls the camera in when a wall is behind you.

var yaw := 0.0
var pitch := 0.0
var aiming := false
var first_person := false        # B while aiming (rifles/SMGs)
var recoil := Vector2.ZERO       # radians (yaw, pitch-up), added on top of where you look
var recovering := true
var shoulder := 1.0            # +1 right, -1 left
var head_height := 1.6
var fp_eye := Vector3.ZERO       # first-person eye position (world), set by the player
var target: Node3D
var vehicle: Node3D              # set while driving: orbit camera behind the car

var recovery_rate := 6.0         # per second, set from the current gun
var _cfg: Dictionary
var _ads_t := 0.0
var _shoulder_t := 1.0
var _pitch_node: Node3D
var _arm: SpringArm3D
var camera: Camera3D
var _since_look := 10.0
var _last_vehicle: Node3D
var _trauma := 0.0
var _shake_t := 0.0
var _shake_noise := FastNoiseLite.new()


func setup(cfg: Dictionary, follow: Node3D, exclude: CollisionObject3D) -> void:
	_cfg = cfg
	target = follow
	shoulder = 1.0 if str(cfg.get("default_shoulder", "right")) == "right" else -1.0
	_shoulder_t = shoulder
	top_level = true
	_pitch_node = Node3D.new()
	add_child(_pitch_node)
	_arm = SpringArm3D.new()
	_arm.margin = 0.15
	_arm.collision_mask = 1
	_arm.add_excluded_object(exclude.get_rid())
	var probe := SphereShape3D.new()
	probe.radius = 0.2
	_arm.shape = probe
	_pitch_node.add_child(_arm)
	camera = Camera3D.new()
	camera.near = 0.05
	camera.far = 600.0
	_arm.add_child(camera)
	camera.current = true


func look(dx_px: float, dy_px: float) -> void:
	if absf(dx_px) + absf(dy_px) > 0.5:
		_since_look = 0.0
	var sens := deg_to_rad(Settings.mouse_sensitivity)
	if aiming:
		sens *= Settings.ads_sensitivity_mult
	yaw -= dx_px * sens
	var inv := -1.0 if Settings.invert_y else 1.0
	pitch -= dy_px * sens * inv
	var lim: Array = _cfg.get("pitch_limits_deg", [-70, 60])
	pitch = clampf(pitch, deg_to_rad(float(lim[0])), deg_to_rad(float(lim[1])))


## Recoil is not a jump: each shot's kick is fed in over KICK_EASE_S, so a held
## trigger climbs at a steady rate you can pull against (measured from clips).
const KICK_EASE_S := 0.07
const RECOVER_DELAY_S := 0.06
var _kick_pending := Vector2.ZERO
var _since_kick := 99.0


func add_recoil(kick_deg: Vector2) -> void:
	_kick_pending += Vector2(deg_to_rad(kick_deg.x), deg_to_rad(kick_deg.y))
	_since_kick = 0.0


## Camera shake (crashes, being run over). amount 0..1 adds up; it settles in ~0.6 s.
## Only the picture moves, not the aim.
func shake(amount: float) -> void:
	_trauma = minf(1.0, _trauma + amount)


func _apply_shake(delta: float) -> void:
	if _trauma <= 0.0:
		if camera.h_offset != 0.0 or camera.v_offset != 0.0:
			camera.h_offset = 0.0
			camera.v_offset = 0.0
		return
	_trauma = maxf(0.0, _trauma - delta * 1.6)
	_shake_t += delta * 38.0
	var k := _trauma * _trauma * 0.12
	camera.h_offset = _shake_noise.get_noise_2d(_shake_t, 0.0) * k
	camera.v_offset = _shake_noise.get_noise_2d(0.0, _shake_t) * k


func swap_shoulder() -> void:
	shoulder = -shoulder


func forward_flat() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


## Point the player is aiming at (centre of screen), up to max_dist.
func aim_point(space: PhysicsDirectSpaceState3D, max_dist := 500.0, exclude: Array[RID] = []) -> Vector3:
	var from := camera.global_position
	var dir := -camera.global_transform.basis.z
	# World + players only: cars are left out so you can aim through their windows
	# (bullets are stopped by the car's lower body separately).
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * max_dist, 1 | 2)
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	return hit.position if hit else from + dir * max_dist


func _process(delta: float) -> void:
	if target == null or _cfg.is_empty():
		return
	_apply_shake(delta)
	var in_s := maxf(0.01, float(_cfg.get("ads_in_s", 0.3)))
	var out_s := maxf(0.01, float(_cfg.get("ads_out_s", 0.2)))
	_ads_t = move_toward(_ads_t, 1.0 if aiming else 0.0, delta / (in_s if aiming else out_s))
	_shoulder_t = move_toward(_shoulder_t, shoulder, 2.0 * delta / maxf(0.01, float(_cfg.get("shoulder_swap_s", 0.22))))
	var a := smoothstep(0.0, 1.0, _ads_t)
	var s := smoothstep(-1.0, 1.0, _shoulder_t) * 2.0 - 1.0

	var hip_off: Array = _cfg.get("shoulder_offset", [0.45, 0.35, 0.0])
	var ads_off: Array = _cfg.get("ads_shoulder_offset", hip_off)
	var off := Vector3(lerpf(float(hip_off[0]), float(ads_off[0]), a) * s,
		lerpf(float(hip_off[1]), float(ads_off[1]), a), 0.0)

	_since_kick += delta
	if _kick_pending != Vector2.ZERO:
		var step := _kick_pending * clampf(delta / KICK_EASE_S, 0.0, 1.0)
		if _kick_pending.length() < 0.00002:
			step = _kick_pending
		recoil += step
		_kick_pending -= step
	elif recovering and _since_kick > RECOVER_DELAY_S:
		recoil = recoil.lerp(Vector2.ZERO, clampf(delta * recovery_rate, 0.0, 1.0))

	if vehicle:
		_vehicle_cam(delta)
		return
	if _last_vehicle:
		_arm.clear_excluded_objects()
		_arm.add_excluded_object((target as CollisionObject3D).get_rid())
		_last_vehicle = null

	rotation = Vector3(0, yaw + recoil.x, 0)
	_pitch_node.rotation = Vector3(clampf(pitch + recoil.y, -1.45, 1.45), 0, 0)
	var base_v := horizontal_to_vertical_fov(Settings.fov, _aspect())
	if first_person:
		global_position = fp_eye
		_arm.position = Vector3.ZERO
		_arm.spring_length = 0.0
		camera.fov = float(_cfg.get("first_person_ads_fov", 45.0))
		return
	global_position = target.global_position + Vector3(0, head_height, 0)
	_arm.position = off
	_arm.spring_length = lerpf(float(_cfg.get("distance", 1.9)), float(_cfg.get("ads_distance", 1.1)), a)
	var ratio := float(_cfg.get("ads_fov", 56.5)) / maxf(1.0, float(_cfg.get("fov", 59.0)))
	camera.fov = lerpf(base_v, base_v * ratio, a)


## Driving: orbit behind the car (free look with the mouse; swings back behind the car
## ~0.4 s after you stop moving the mouse). Pulls back with speed: 5.4 m stopped, 8 m at top speed.
func _vehicle_cam(delta: float) -> void:
	var vc: Dictionary = Data.tables.tuning.vehicle.camera
	if _last_vehicle != vehicle:
		_arm.add_excluded_object((vehicle as CollisionObject3D).get_rid())
		_last_vehicle = vehicle
		_since_look = 10.0
	_since_look += delta
	recoil = Vector2.ZERO
	_kick_pending = Vector2.ZERO
	var car_yaw: float = vehicle.rotation.y
	var rb := vehicle as RigidBody3D
	var spd := Vector2(rb.linear_velocity.x, rb.linear_velocity.z).length() if rb else 0.0
	var top := 32.0
	if _since_look > float(vc.get("recenter_lag_s", 0.4)):
		# Recentre behind the direction of travel when moving, else behind the car.
		var follow := car_yaw
		if rb and spd > 3.0:
			var v := rb.linear_velocity
			var travel := atan2(-v.x, -v.z)
			if absf(wrapf(travel - car_yaw, -PI, PI)) < PI * 0.6:
				follow = lerp_angle(car_yaw, travel, 0.5)
		yaw = lerp_angle(yaw, follow, clampf(delta * 3.0, 0.0, 1.0))
		pitch = lerpf(pitch, deg_to_rad(float(vc.get("pitch_deg", -5.0))), clampf(delta * 2.0, 0.0, 1.0))
	# Measured distances are to the rear bumper; the pivot is the car's centre.
	var dist := lerpf(float(vc.get("distance_stopped_m", 5.4)), float(vc.get("distance_top_speed_m", 8.0)), clampf(spd / top, 0.0, 1.0)) \
		+ ((vehicle as Car).shape.length if vehicle is Car else CarShape.LENGTH) * 0.5
	rotation = Vector3(0, yaw, 0)
	_pitch_node.rotation = Vector3(clampf(pitch, -1.2, 0.6), 0, 0)
	var taller := maxf(0.0, ((vehicle as Car).shape.height if vehicle is Car else CarShape.HEIGHT) - CarShape.HEIGHT)
	global_position = vehicle.global_position + Vector3(0, float(vc.get("height_m", 2.4)) - 0.45 + taller * 0.8, 0)
	_arm.position = Vector3.ZERO
	_arm.spring_length = lerpf(_arm.spring_length, dist, clampf(delta * 4.0, 0.0, 1.0))
	camera.fov = horizontal_to_vertical_fov(Settings.fov, _aspect())


func _aspect() -> float:
	var vp := get_viewport().get_visible_rect().size
	return vp.x / maxf(1.0, vp.y)


static func horizontal_to_vertical_fov(h_deg: float, aspect: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(h_deg) * 0.5) / aspect))
