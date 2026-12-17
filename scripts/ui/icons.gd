extends Node
## Pictures for item tiles, rendered once from the game's own 3D models (autoload
## "Icons"): guns side-on, vests, the cars, and the healing items, plates and
## grenades built from simple shapes. Each picture is a small off-screen viewport
## that draws a single frame and is kept, so its texture stays valid.
##
## Headless runs (tests, the dedicated host) get null textures; tiles then show text.

var _cache := {}


func gun(id: String, mk := 1) -> Texture2D:
	var key := "gun/%s/%d" % [id, mk]
	if not _cache.has(key):
		var stats: Dictionary = Data.weapon(id, mk)
		var root := Node3D.new()
		var g := GunModel.new(stats)
		g.rotation.y = -PI * 0.5        # barrel to the right
		root.add_child(g)
		_cache[key] = _render(root, Vector2i(320, 144), Vector3(0, 0, 1))
	return _cache[key]


func vest(id: String) -> Texture2D:
	var key := "vest/" + id
	if not _cache.has(key):
		_cache[key] = _render(_vest_model(id), Vector2i(160, 160), Vector3(0.35, 0.15, 1))
	return _cache[key]


func car(vehicle_id: String, police: bool) -> Texture2D:
	var key := "car/%s/%s" % [vehicle_id, police]
	if not _cache.has(key):
		var root := Node3D.new()
		var body := Node3D.new()
		root.add_child(body)
		var col := Color(0.25, 0.45, 0.9) if police else Color(0.85, 0.3, 0.25)
		CarLook.build(body, col.lerp(Color(0.85, 0.85, 0.85), 0.35), police, vehicle_id)
		_cache[key] = _render(root, Vector2i(256, 160), Vector3(-1, 0.45, -0.85))
	return _cache[key]


func item(id: String) -> Texture2D:
	var key := "item/" + id
	if not _cache.has(key):
		_cache[key] = _render(_item_model(id), Vector2i(128, 128), Vector3(0.5, 0.35, 1))
	return _cache[key]


# ---------------------------------------------------------------- rendering

## Renders `root` once, framed to fit, seen from direction `view` (toward the camera).
func _render(root: Node3D, px: Vector2i, view: Vector3) -> Texture2D:
	if DisplayServer.get_name() == "headless":
		root.free()
		return null
	var vp := SubViewport.new()
	vp.size = px
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	vp.add_child(root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.75, 0.8)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	vp.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-40), deg_to_rad(30), 0)
	key.light_energy = 1.4
	vp.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-20), deg_to_rad(-140), 0)
	fill.light_energy = 0.5
	vp.add_child(fill)
	# Frame the model's bounds from the view direction with an orthographic camera.
	var box := _bounds(root)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var dir := view.normalized()
	var center := box.get_center()
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.FORWARD
	cam.look_at_from_position(center + dir * (box.size.length() + 2.0), center, up)
	# Size: the box's extent across the camera's view, fitted to the picture's shape.
	var inv := cam.transform.basis.inverse()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for i in 8:
		var c := inv * (box.get_endpoint(i) - center)
		lo = lo.min(Vector2(c.x, c.y))
		hi = hi.max(Vector2(c.x, c.y))
	var ext := hi - lo
	var aspect := float(px.x) / float(px.y)
	cam.size = maxf(ext.y, ext.x / aspect) * 1.08
	cam.near = 0.01
	cam.far = box.size.length() * 2.0 + 10.0
	vp.add_child(cam)
	cam.current = true
	return vp.get_texture()


func _bounds(root: Node3D) -> AABB:
	var acc: Array = [null]
	_walk(root, Transform3D.IDENTITY, acc)
	return acc[0] if acc[0] != null else AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)


func _walk(n: Node, xf: Transform3D, acc: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var b: AABB = t * (n as MeshInstance3D).get_aabb()
		acc[0] = b if acc[0] == null else (acc[0] as AABB).merge(b)
	for c in n.get_children():
		_walk(c, t, acc)


# ---------------------------------------------------------------- models

func _mat(c: Color, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _mesh(root: Node3D, mesh: Mesh, at: Vector3, mat: Material, rot := Vector3.ZERO, scale := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.rotation = rot
	mi.scale = scale
	root.add_child(mi)
	return mi


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _cyl(r: float, h: float, r_top := -1.0) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.bottom_radius = r
	c.top_radius = r if r_top < 0.0 else r_top
	c.height = h
	c.radial_segments = 24
	return c


## A plate carrier: front plate, shoulder straps and pouches. Bigger vests are bulkier
## and darker; no vest is an empty rack outline.
func _vest_model(id: String) -> Node3D:
	var root := Node3D.new()
	var prot := float(Data.tables.armor.vests.get(id, {}).get("protection", 0))
	var k := clampf(prot / 125.0, 0.0, 1.0)
	var col := Color(0.42, 0.42, 0.3).lerp(Color(0.13, 0.13, 0.14), k)
	if id == "light":
		col = Color(0.45, 0.43, 0.3)
	var m := _mat(col, 0.85)
	var depth := 0.07 + 0.08 * k
	var body := _cyl(0.5, 1.0)
	_mesh(root, body, Vector3(0, 0, 0), m, Vector3.ZERO, Vector3(0.42, 0.5, depth * 2.0))
	for x: float in [-0.14, 0.14]:
		_mesh(root, _box(Vector3(0.09, 0.16, 0.05)), Vector3(x, 0.3, 0.0), m)
	if prot >= 50:
		for x: float in [-0.12, 0.0, 0.12]:
			_mesh(root, _box(Vector3(0.1, 0.12, 0.05)), Vector3(x, -0.12, depth + 0.02), m)
	if prot >= 100:
		# Shoulder and collar armour on the heavy ones.
		for x: float in [-0.21, 0.21]:
			_mesh(root, _box(Vector3(0.14, 0.06, depth * 2.2)), Vector3(x, 0.22, 0), m, Vector3(0, 0, -0.5 * signf(x)))
		_mesh(root, _cyl(0.17, 0.08, 0.15), Vector3(0, 0.3, -0.02), m, Vector3.ZERO, Vector3(1, 1, 0.6))
	if prot >= 125:
		_mesh(root, _box(Vector3(0.36, 0.1, depth * 2.2)), Vector3(0, -0.28, 0), m)
	return root


func _item_model(id: String) -> Node3D:
	var root := Node3D.new()
	if id.begins_with("plate"):
		var legendary := id.ends_with("legendary")
		var c := Color(0.78, 0.65, 0.25) if legendary else Color(0.5, 0.52, 0.42)
		var plate := _mesh(root, _cyl(0.5, 1.0), Vector3.ZERO, _mat(c, 0.5, 0.4), Vector3(PI * 0.5, 0, 0), Vector3(0.5, 0.05, 0.68))
		plate.rotation.z = 0.0
	elif id.begins_with("painkillers"):
		var c2 := Color(0.95, 0.5, 0.12) if not id.ends_with("epic") else Color(0.6, 0.3, 0.85)
		_mesh(root, _cyl(0.14, 0.36), Vector3(0, 0, 0), _mat(c2, 0.3))
		_mesh(root, _cyl(0.15, 0.09), Vector3(0, 0.22, 0), _mat(Color(0.95, 0.95, 0.93), 0.4))
		_mesh(root, _box(Vector3(0.22, 0.16, 0.01)), Vector3(0, 0, 0.142), _mat(Color(0.95, 0.95, 0.9), 0.6))
		_mesh(root, _box(Vector3(0.05, 0.11, 0.012)), Vector3(0, 0, 0.15), _mat(Color(0.85, 0.1, 0.1)))
		_mesh(root, _box(Vector3(0.11, 0.05, 0.012)), Vector3(0, 0, 0.15), _mat(Color(0.85, 0.1, 0.1)))
	elif id == "afak":
		_mesh(root, _box(Vector3(0.5, 0.36, 0.2)), Vector3.ZERO, _mat(Color(0.75, 0.15, 0.17), 0.8))
		_mesh(root, _box(Vector3(0.08, 0.22, 0.02)), Vector3(0, 0, 0.105), _mat(Color(0.95, 0.95, 0.95)))
		_mesh(root, _box(Vector3(0.22, 0.08, 0.02)), Vector3(0, 0, 0.105), _mat(Color(0.95, 0.95, 0.95)))
	elif id.begins_with("injector"):
		var c3 := Color(0.6, 0.3, 0.85) if id.ends_with("epic") else Color(0.9, 0.72, 0.2)
		var r := Node3D.new()
		r.rotation.z = deg_to_rad(-55)
		root.add_child(r)
		_mesh(r, _cyl(0.045, 0.5), Vector3.ZERO, _mat(Color(0.92, 0.92, 0.94), 0.3))
		_mesh(r, _cyl(0.05, 0.2), Vector3(0, -0.08, 0), _mat(c3, 0.3))
		_mesh(r, _cyl(0.008, 0.12), Vector3(0, -0.31, 0), _mat(Color(0.7, 0.7, 0.72), 0.2, 0.9))
		_mesh(r, _cyl(0.035, 0.06), Vector3(0, 0.28, 0), _mat(Color(0.2, 0.2, 0.22)))
	elif id == "smoke" or id == "gas":
		var c4 := Color(0.35, 0.42, 0.3) if id == "smoke" else Color(0.75, 0.68, 0.15)
		_mesh(root, _cyl(0.12, 0.34), Vector3.ZERO, _mat(c4, 0.6))
		_mesh(root, _cyl(0.06, 0.08), Vector3(0, 0.21, 0), _mat(Color(0.3, 0.3, 0.32), 0.4, 0.6))
		_mesh(root, _box(Vector3(0.03, 0.18, 0.04)), Vector3(0.09, 0.15, 0), _mat(Color(0.3, 0.3, 0.32), 0.4, 0.6))
		_mesh(root, _cyl(0.124, 0.06), Vector3(0, 0.05, 0), _mat(Color(0.95, 0.95, 0.95) if id == "smoke" else Color(0.1, 0.1, 0.1)))
	elif id == "frag":
		var sm := SphereMesh.new()
		sm.radius = 0.15
		sm.height = 0.38
		_mesh(root, sm, Vector3(0, -0.03, 0), _mat(Color(0.3, 0.36, 0.22), 0.55))
		for y: float in [-0.12, -0.03, 0.06]:
			_mesh(root, _cyl(0.152 - absf(y + 0.03) * 0.35, 0.012), Vector3(0, y, 0), _mat(Color(0.18, 0.22, 0.13), 0.7))
		_mesh(root, _cyl(0.06, 0.08), Vector3(0, 0.19, 0), _mat(Color(0.3, 0.3, 0.32), 0.4, 0.6))
		_mesh(root, _box(Vector3(0.03, 0.2, 0.04)), Vector3(0.09, 0.12, 0), _mat(Color(0.3, 0.3, 0.32), 0.4, 0.6))
	elif id == "flash":
		_mesh(root, _cyl(0.11, 0.34), Vector3.ZERO, _mat(Color(0.55, 0.57, 0.6), 0.5, 0.3))
		for y: float in [-0.1, 0.0, 0.1]:
			_mesh(root, _cyl(0.113, 0.025), Vector3(0, y, 0), _mat(Color(0.08, 0.08, 0.09)))
		_mesh(root, _cyl(0.06, 0.08), Vector3(0, 0.21, 0), _mat(Color(0.3, 0.3, 0.32), 0.4, 0.6))
		_mesh(root, _box(Vector3(0.03, 0.18, 0.04)), Vector3(0.09, 0.15, 0), _mat(Color(0.3, 0.3, 0.32), 0.4, 0.6))
	else:
		_mesh(root, _box(Vector3(0.3, 0.3, 0.3)), Vector3.ZERO, _mat(Color(0.5, 0.5, 0.5)))
	return root
