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

var recovery_rate := 6.0         # per second, set from the current gun
var _cfg: Dictionary
var _ads_t := 0.0
var _shoulder_t := 1.0
var _pitch_node: Node3D
var _arm: SpringArm3D
var camera: Camera3D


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
	var sens := deg_to_rad(Settings.mouse_sensitivity)
	if aiming:
		sens *= Settings.ads_sensitivity_mult
	yaw -= dx_px * sens
	var inv := -1.0 if Settings.invert_y else 1.0
	pitch -= dy_px * sens * inv
	var lim: Array = _cfg.get("pitch_limits_deg", [-70, 60])
	pitch = clampf(pitch, deg_to_rad(float(lim[0])), deg_to_rad(float(lim[1])))


func add_recoil(kick_deg: Vector2) -> void:
	recoil += Vector2(deg_to_rad(kick_deg.x), deg_to_rad(kick_deg.y))


func swap_shoulder() -> void:
	shoulder = -shoulder


func forward_flat() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


## Point the player is aiming at (centre of screen), up to max_dist.
func aim_point(space: PhysicsDirectSpaceState3D, max_dist := 500.0, exclude: Array[RID] = []) -> Vector3:
	var from := camera.global_position
	var dir := -camera.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * max_dist)
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	return hit.position if hit else from + dir * max_dist


func _process(delta: float) -> void:
	if target == null or _cfg.is_empty():
		return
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

	if recovering:
		recoil = recoil.lerp(Vector2.ZERO, clampf(delta * recovery_rate, 0.0, 1.0))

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


func _aspect() -> float:
	var vp := get_viewport().get_visible_rect().size
	return vp.x / maxf(1.0, vp.y)


static func horizontal_to_vertical_fov(h_deg: float, aspect: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(h_deg) * 0.5) / aspect))
