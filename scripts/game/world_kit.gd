class_name WorldKit
extends Node3D
## Shared helpers for maps: sky + sun, ground, boxes. A map fills in `spawns` and can
## override the hooks below (breakable glass, bushes that hide nameplates).

var spawns: Array[Transform3D] = []
## Side of the square of flat ground the AI may walk on, centred on the origin (the
## ground's collision is an endless plane, which the AI's map can't be built from).
var nav_floor_size := 160.0


## Does something on the map (a bush) hide a player at `target` from someone at `eye`?
func hides_nameplate(_eye: Vector3, _target: Vector3) -> bool:
	return false


## Bushes: someone inside one, or behind one, is hidden; from inside you see out.
static func bushes_hide(bushes: Array[AABB], eye: Vector3, target: Vector3) -> bool:
	for b in bushes:
		var bb := b.grow(0.05)
		if bb.has_point(eye):
			continue
		if bb.has_point(target) or bb.intersects_segment(eye, target) != null:
			return true
	return false


## New round: undo damage to the map (broken glass).
func reset_round() -> void:
	pass


## Called every frame with the local player's head position.
func update_local_view(_head: Vector3) -> void:
	pass


## A bullet or a car hit this collider. Returns true if it was glass (bullets carry on).
func on_glass_hit(_collider: Object) -> bool:
	return false


const SKY := "res://assets/sky/hilly_terrain_01_puresky_2k.hdr"   # CC0, Poly Haven


## Hazy late-afternoon desert light: a photographed sky (it also lights the scene), a
## warm sun, filmic tone mapping and a little distance haze.
func _environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	if ResourceLoader.exists(SKY):
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(SKY)
		pano.energy_multiplier = 1.0
		sky.sky_material = pano
	else:
		var mat := ProceduralSkyMaterial.new()
		mat.sky_top_color = Color(0.35, 0.55, 0.8)
		mat.sky_horizon_color = Color(0.85, 0.8, 0.72)
		sky.sky_material = mat
	e.sky = sky
	e.sky_rotation = Vector3(0, deg_to_rad(SUN_YAW_DEG + SKY_SUN_OFFSET_DEG), 0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.75
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 0.85
	e.tonemap_white = 6.0
	e.fog_enabled = true
	e.fog_light_color = Color(0.78, 0.74, 0.68)
	e.fog_density = 0.0025
	e.fog_sky_affect = 0.15
	e.fog_sun_scatter = 0.15
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.08
	e.adjustment_contrast = 1.04
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-SUN_ELEV_DEG, SUN_YAW_DEG, 0)
	sun.light_color = Color(1.0, 0.88, 0.72)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)


## Sun direction. The sky picture is turned so its bright sun glow sits behind the light.
const SUN_ELEV_DEG := 32.0
const SUN_YAW_DEG := 35.0
const SKY_SUN_OFFSET_DEG := 0.0


func _floor(size: float) -> void:
	var img := Image.create(10, 10, false, Image.FORMAT_RGB8)
	for y in 10:
		for x in 10:
			var c := Color(0.42, 0.42, 0.4) if (x + y) % 2 == 0 else Color(0.36, 0.36, 0.35)
			if x == 0 or y == 0:
				c = Color(0.6, 0.6, 0.55)
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	mat.uv1_scale = Vector3(size / 10.0, size / 10.0, 1)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(size, size)
	mesh.mesh = plane
	mesh.material_override = mat
	add_child(mesh)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var ws := WorldBoundaryShape3D.new()
	shape.shape = ws
	body.add_child(shape)
	add_child(body)


## A plain colour, or a textured surface when given a Surfaces name. Plain colours get
## a fresh material each time (callers tweak them); surfaces are shared.
func _look(look: Variant) -> StandardMaterial3D:
	if look is String and Surfaces.has(look):
		return Surfaces.mat(look)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = look if look is Color else Color.MAGENTA
	return mat


func _box(center: Vector3, size: Vector3, color: Variant) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = _look(color)
	body.add_child(mesh)
	add_child(body)
	return body
