class_name WorldKit
extends Node3D
## Shared helpers for maps: sky + sun, ground, boxes. A map fills in `spawns` and can
## override the hooks below (breakable glass, bushes that hide nameplates).

var spawns: Array[Transform3D] = []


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


func _environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color(0.35, 0.55, 0.8)
	mat.sky_horizon_color = Color(0.85, 0.8, 0.72)
	mat.ground_horizon_color = Color(0.6, 0.6, 0.6)
	mat.ground_bottom_color = Color(0.45, 0.45, 0.45)
	sky.sky_material = mat
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)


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


func _box(center: Vector3, size: Vector3, color: Color) -> StaticBody3D:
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
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material_override = mat
	body.add_child(mesh)
	add_child(body)
	return body
