class_name MenuStage
extends SubViewportContainer
## The title screen's backdrop: the cop and the robber standing by their cars at dusk,
## with a slow camera drift. Its own little 3D world in an off-screen viewport, so it
## never touches the game's scene. Built from the game's own character and car models.

var _vp: SubViewport
var _cam: Camera3D
var _rigs: Array[CharacterRig] = []
var _t := 0.0


func _ready() -> void:
	stretch = true
	mouse_filter = MOUSE_FILTER_IGNORE
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	add_child(_vp)
	var root := Node3D.new()
	_vp.add_child(root)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.11, 0.13, 0.2)
	sm.sky_horizon_color = Color(0.62, 0.42, 0.3)
	sm.ground_horizon_color = Color(0.25, 0.2, 0.18)
	sm.ground_bottom_color = Color(0.05, 0.05, 0.06)
	sm.sun_angle_max = 20.0
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = Color(0.35, 0.3, 0.3)
	e.fog_density = 0.012
	e.glow_enabled = true
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-14), deg_to_rad(-60), 0)
	sun.light_color = Color(1.0, 0.78, 0.6)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	root.add_child(sun)

	# Asphalt with a couple of painted lines.
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 80)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.16, 0.16, 0.17)
	gm.roughness = 0.9
	ground.material_override = gm
	root.add_child(ground)
	for x: float in [-3.2, 3.6]:
		var line := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.12, 0.01, 6.0)
		line.mesh = lm
		var lmat := StandardMaterial3D.new()
		lmat.albedo_color = Color(0.8, 0.78, 0.7)
		line.material_override = lmat
		line.position = Vector3(x, 0.005, -1.5)
		root.add_child(line)

	_car(root, true, Vector3(-1.9, 0, -2.2), deg_to_rad(28))
	_car(root, false, Vector3(2.6, 0, -3.4), deg_to_rad(-22))
	_person(root, "cop", Color(0.25, 0.45, 0.9), Vector3(-0.55, 0, 0.2), deg_to_rad(18))
	_person(root, "robber", Color(0.85, 0.3, 0.25), Vector3(0.75, 0, 0.0), deg_to_rad(-20))

	# A street lamp glow behind them.
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.5, 3.5, -5.0)
	lamp.light_color = Color(1.0, 0.75, 0.45)
	lamp.light_energy = 2.5
	lamp.omni_range = 9.0
	root.add_child(lamp)

	_cam = Camera3D.new()
	_cam.fov = 40.0
	root.add_child(_cam)
	_cam.current = true
	_place_camera()


func _car(root: Node3D, police: bool, at: Vector3, yaw: float) -> void:
	var body := Node3D.new()
	body.position = at
	body.rotation.y = yaw
	root.add_child(body)
	var col := Color(0.25, 0.45, 0.9) if police else Color(0.85, 0.3, 0.25)
	var look := CarLook.build(body, col.lerp(Color(0.85, 0.85, 0.85), 0.35), police, "royal_e" if police else "fukurou_spark")
	look.update(0.016, 0.0, police, 0.0)


func _person(root: Node3D, outfit: String, color: Color, at: Vector3, yaw: float) -> void:
	if not CharacterRig.available():
		return
	var holder := Node3D.new()
	holder.position = at
	holder.rotation.y = PI + yaw     # face the camera
	root.add_child(holder)
	var rig := CharacterRig.new(color, outfit)
	holder.add_child(rig)
	_rigs.append(rig)


func _place_camera() -> void:
	var a := sin(_t * 0.12) * 0.12
	var pos := Vector3(sin(a) * 6.8 - 1.9, 1.7, cos(a) * 6.8 + 0.6)
	_cam.look_at_from_position(pos, Vector3(-1.3, 0.95, -0.8), Vector3.UP)


func _process(delta: float) -> void:
	_t += delta
	for r in _rigs:
		r.update(delta, {"speed": 0.0})
	_place_camera()
