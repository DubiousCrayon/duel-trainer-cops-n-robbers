class_name Effects
extends Node3D
## Visual effects for a match, all made in code (no texture files): bullet impacts
## (dust, sparks, blood, bullet holes), tyre smoke and skid marks. The muzzle flash is
## built here too but each player owns theirs. Every game draws its own copy from what
## it already knows (bullets it simulates, cars it sees), so nothing extra is sent.

const MAX_HOLES := 96
const MAX_SKID_QUADS := 2400
const SKID_WIDTH := 0.2
const SKID_FADE_S := 25.0

static var _soft: Texture2D
static var _spark_tex: Texture2D
static var _hole_tex: Texture2D
static var _flash_tex: Texture2D

var _holes: Array[MeshInstance3D] = []
var _hole_mesh: QuadMesh
var _hole_mat: StandardMaterial3D
var _skids: MultiMeshInstance3D
var _skid_next := 0
var _skid_born: PackedFloat32Array
var _skid_alpha: PackedFloat32Array
var _skid_last: Dictionary = {}      # wheel key -> last mark point
var _clock := 0.0


func _ready() -> void:
	name = "Effects"
	_hole_mesh = QuadMesh.new()
	_hole_mesh.size = Vector2(0.11, 0.11)
	_hole_mat = StandardMaterial3D.new()
	_hole_mat.albedo_texture = hole_texture()
	_hole_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hole_mat.albedo_color = Color(0.06, 0.05, 0.05, 0.95)
	_hole_mat.roughness = 1.0
	_build_skids()


func _process(delta: float) -> void:
	_clock += delta
	# Skid marks fade out slowly: alpha by age, kept in the per-quad colour.
	var mm := _skids.multimesh
	for i in range(0, MAX_SKID_QUADS, 4):     # a quarter of them a frame is plenty
		var j := (i + Engine.get_process_frames()) % MAX_SKID_QUADS
		var born := _skid_born[j]
		if born < 0.0:
			continue
		var a := clampf(1.0 - (_clock - born) / SKID_FADE_S, 0.0, 1.0)
		mm.set_instance_color(j, Color(0.04, 0.04, 0.04, _skid_alpha[j] * a))
		if a <= 0.0:
			_skid_born[j] = -1.0
			mm.set_instance_transform(j, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))


# ---------------------------------------------------------------- textures

static func soft_texture() -> Texture2D:
	if _soft == null:
		_soft = _radial([Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)], [0.0, 0.35, 1.0], 64)
	return _soft


static func spark_texture() -> Texture2D:
	if _spark_tex == null:
		_spark_tex = _radial([Color(1, 1, 1, 1), Color(1, 0.8, 0.4, 0.8), Color(1, 0.6, 0.2, 0)], [0.0, 0.25, 1.0], 32)
	return _spark_tex


static func hole_texture() -> Texture2D:
	if _hole_tex == null:
		_hole_tex = _radial([Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)], [0.0, 0.28, 0.45, 1.0], 64)
	return _hole_tex


static func flash_texture() -> Texture2D:
	if _flash_tex == null:
		_flash_tex = _radial([Color(1, 1, 0.9, 1), Color(1, 0.8, 0.35, 0.9), Color(1, 0.45, 0.1, 0)], [0.0, 0.3, 1.0], 64)
	return _flash_tex


static func _radial(colors: Array, offsets: Array, px: int) -> Texture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	g.offsets = PackedFloat32Array(offsets)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = px
	t.height = px
	return t


static func _sprite_mat(tex: Texture2D, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# ---------------------------------------------------------------- muzzle flash

## A muzzle flash for one gun: a bright star facing the camera, a short flame forward
## and a quick light. Show it for a frame or two per shot (Player does).
static func make_muzzle_flash() -> Node3D:
	var root := Node3D.new()
	root.name = "MuzzleFlash"
	var star := Sprite3D.new()
	star.texture = flash_texture()
	star.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	star.shaded = false
	star.pixel_size = 0.0045
	star.modulate = Color(1, 0.9, 0.7)
	star.name = "Star"
	root.add_child(star)
	var flame := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.32)
	flame.mesh = q
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_texture = flash_texture()
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	flame.material_override = fm
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.name = "Flame"
	# Two crossed quads along -Z, starting at the muzzle.
	for i in 2:
		var f := flame if i == 0 else flame.duplicate() as MeshInstance3D
		f.transform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5 * i) * Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -0.14))
		root.add_child(f)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.4)
	light.light_energy = 2.5
	light.omni_range = 4.0
	light.shadow_enabled = false
	light.name = "Light"
	root.add_child(light)
	root.visible = false
	return root


## Vary the flash a bit each shot so it doesn't look stamped.
static func flicker(flash: Node3D, rng: RandomNumberGenerator) -> void:
	var star := flash.get_node_or_null("Star") as Sprite3D
	if star:
		star.rotation.z = rng.randf() * TAU
		star.pixel_size = rng.randf_range(0.0035, 0.0055)
	flash.scale = Vector3.ONE * rng.randf_range(0.8, 1.15)


# ---------------------------------------------------------------- impacts

## A bullet landing. kind: "world", "car" (metal: sparks) or "player" (blood).
func impact(point: Vector3, normal: Vector3, kind: String) -> void:
	if normal.length() < 0.5:
		normal = Vector3.UP
	normal = normal.normalized()
	match kind:
		"player":
			_burst(point, normal, 6, Color(0.45, 0.03, 0.02, 0.7), 0.035, 0.13, 1.4, 0.25, false, 2.0)
		"car":
			_burst(point, normal, 8, Color(1.0, 0.75, 0.35), 0.02, 0.05, 5.0, 0.25, true, 9.0)
			_burst(point, normal, 4, Color(0.6, 0.6, 0.6, 0.6), 0.08, 0.3, 0.8, 0.5, false, 0.0)
			_hole(point, normal)
		_:
			_burst(point, normal, 9, Color(0.5, 0.47, 0.42, 0.8), 0.1, 0.5, 1.6, 0.8, false, 1.0)
			_burst(point, normal, 3, Color(1.0, 0.8, 0.45), 0.015, 0.04, 4.0, 0.15, true, 9.0)
			_hole(point, normal)


func _burst(at: Vector3, normal: Vector3, amount: int, color: Color, size_from: float, size_to: float,
		speed: float, life: float, additive: bool, gravity: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = _sprite_mat(spark_texture() if additive else soft_texture(), additive)
	p.mesh = q
	p.direction = Vector3(0, 0, -1)     # along the node's -Z, which we point at the normal
	p.spread = 55.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -gravity, 0)
	p.damping_min = speed * 0.6
	p.damping_max = speed * 1.2
	p.scale_amount_min = size_from
	p.scale_amount_max = size_from * 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, size_to / maxf(0.001, size_from)))
	curve.max_value = maxf(1.0, size_to / maxf(0.001, size_from))
	p.scale_amount_curve = curve
	var fade := Gradient.new()
	fade.colors = PackedColorArray([color, Color(color.r, color.g, color.b, 0.0)])
	p.color_ramp = fade
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.global_position = at + normal * 0.03
	_face(p, normal)
	p.emitting = true
	get_tree().create_timer(life + 0.2).timeout.connect(p.queue_free)


func _hole(at: Vector3, normal: Vector3) -> void:
	var m: MeshInstance3D
	if _holes.size() < MAX_HOLES:
		m = MeshInstance3D.new()
		m.mesh = _hole_mesh
		m.material_override = _hole_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
	else:
		m = _holes.pop_front()
	_holes.append(m)
	m.global_position = at + normal * 0.006
	_face(m, -normal)       # QuadMesh faces +Z: turn it to look out of the surface
	m.rotate_object_local(Vector3.FORWARD, randf() * TAU)


## Point a node's -Z along dir.
static func _face(n: Node3D, dir: Vector3) -> void:
	var up := Vector3.UP if absf(dir.normalized().y) < 0.95 else Vector3.RIGHT
	n.look_at(n.global_position + dir, up)


# ---------------------------------------------------------------- tyres

func _build_skids() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.orientation = PlaneMesh.FACE_Y
	mm.mesh = q
	mm.instance_count = MAX_SKID_QUADS
	_skid_born.resize(MAX_SKID_QUADS)
	_skid_alpha.resize(MAX_SKID_QUADS)
	for i in MAX_SKID_QUADS:
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
		mm.set_instance_color(i, Color(0, 0, 0, 0))
		_skid_born[i] = -1.0
	_skids = MultiMeshInstance3D.new()
	_skids.name = "SkidMarks"
	_skids.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.05, 0.05)
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.9
	_skids.material_override = mat
	_skids.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_skids)


## A wheel laying rubber at `at` (on the ground) with strength 0..1; key names the wheel.
## Call every frame while it slides; call skid_end when it stops.
func skid(key: String, at: Vector3, strength: float) -> void:
	at.y += 0.012
	var last: Variant = _skid_last.get(key)
	if last == null:
		_skid_last[key] = at
		return
	var from: Vector3 = last
	var seg := at - from
	var length := seg.length()
	if length < 0.12:
		return
	_skid_last[key] = at
	if length > 3.0:            # teleport / respawn: start a new trail
		return
	var dir := seg / length
	var right := dir.cross(Vector3.UP).normalized()
	var basis := Basis(right * SKID_WIDTH, Vector3.UP, -dir * (length + 0.002))
	var i := _skid_next
	_skid_next = (_skid_next + 1) % MAX_SKID_QUADS
	_skids.multimesh.set_instance_transform(i, Transform3D(basis, from + seg * 0.5))
	_skid_alpha[i] = clampf(0.35 + 0.4 * strength, 0.0, 0.75)
	_skids.multimesh.set_instance_color(i, Color(0.04, 0.04, 0.04, _skid_alpha[i]))
	_skid_born[i] = _clock


func skid_end(key: String) -> void:
	_skid_last.erase(key)


## One emitter of tyre smoke for a wheel; Car turns `emitting` on while it slides.
static func make_tyre_smoke() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "TyreSmoke"
	p.amount = 40
	p.lifetime = 1.6
	p.local_coords = false
	p.emitting = false
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = _sprite_mat(soft_texture(), false)
	p.mesh = q
	p.direction = Vector3(0, 1, 0)
	p.spread = 40.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 1.0
	p.gravity = Vector3(0, 0.35, 0)
	p.damping_min = 0.4
	p.damping_max = 0.8
	p.scale_amount_min = 0.35
	p.scale_amount_max = 0.55
	var curve := Curve.new()
	curve.max_value = 5.0
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 4.5))
	p.scale_amount_curve = curve
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(0.85, 0.85, 0.85, 0.0), Color(0.85, 0.85, 0.85, 0.45), Color(0.8, 0.8, 0.8, 0.0)])
	fade.offsets = PackedFloat32Array([0.0, 0.12, 1.0])
	p.color_ramp = fade
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
