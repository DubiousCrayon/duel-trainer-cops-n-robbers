class_name HeldItem
## Small hand-held models for pouch items, made from primitives: a steel plate, a first
## aid kit, a pill bottle, an injector, a grenade (smoke, gas, frag, flash). Built in the hand's frame
## (x right, y up, -z forward), centred on the palm.


static func build(id: String, data: Node) -> Node3D:
	var root := Node3D.new()
	root.name = id
	var items: Dictionary = data.tables.get("consumables", {}).get("items", {})
	var gold := id.ends_with("_legendary")
	var epic := id.ends_with("_epic")
	if items.has(id):
		match str(items[id].get("kind", "")):
			"plate":
				root.add_child(plate(gold))
			"hot":
				# Auto-injector pen: body, coloured band, cap.
				var band := Color(0.85, 0.7, 0.15) if gold else Color(0.55, 0.3, 0.75)
				_cyl(root, 0.014, 0.13, Vector3(0, 0.05, -0.02), Color(0.85, 0.87, 0.88), 0.3)
				_cyl(root, 0.0155, 0.025, Vector3(0, 0.07, -0.02), band, 0.2)
				_cyl(root, 0.011, 0.02, Vector3(0, 0.125, -0.02), Color(0.9, 0.2, 0.15), 0.1)
			_:
				if id.begins_with("painkillers"):
					# Pill bottle with a cap.
					_cyl(root, 0.03, 0.085, Vector3(0, 0.05, -0.02),
						Color(0.55, 0.3, 0.75) if epic else Color(0.92, 0.6, 0.18), 0.1)
					_cyl(root, 0.032, 0.02, Vector3(0, 0.1, -0.02), Color(0.95, 0.95, 0.95), 0.1)
				else:
					# First aid pouch: red with a white cross.
					_box(root, Vector3(0.15, 0.11, 0.07), Vector3(0, 0.05, -0.03), Color(0.62, 0.12, 0.1), 0.05)
					_box(root, Vector3(0.07, 0.022, 0.004), Vector3(0, 0.05, -0.067), Color(0.95, 0.95, 0.95), 0.0)
					_box(root, Vector3(0.022, 0.07, 0.004), Vector3(0, 0.05, -0.067), Color(0.95, 0.95, 0.95), 0.0)
		return root
	# Grenades: a can (smoke, gas, flash) or an egg (frag) with a lever and ring on top.
	var top := 0.115
	if id == "frag":
		var egg := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.034
		sm.height = 0.085
		egg.mesh = sm
		egg.position = Vector3(0, 0.05, -0.02)
		egg.material_override = _mat(Color(0.27, 0.32, 0.2), 0.2)
		root.add_child(egg)
		top = 0.1
		_cyl(root, 0.016, 0.02, Vector3(0, 0.095, -0.02), Color(0.3, 0.3, 0.32), 0.8)
	else:
		var col: Color = {"gas": Color(0.55, 0.62, 0.25), "flash": Color(0.5, 0.52, 0.55)}.get(id, Color(0.38, 0.42, 0.4))
		_cyl(root, 0.034, 0.11, Vector3(0, 0.05, -0.02), col, 0.3)
		if id == "flash":
			for y: float in [0.02, 0.05, 0.08]:
				_cyl(root, 0.0345, 0.008, Vector3(0, y, -0.02), Color(0.08, 0.08, 0.09), 0.3)
		_cyl(root, 0.02, 0.02, Vector3(0, top, -0.02), Color(0.3, 0.3, 0.32), 0.8)
	_box(root, Vector3(0.012, 0.07, 0.008), Vector3(0.03, top - 0.03, -0.02), Color(0.3, 0.3, 0.32), 0.8)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.008
	tm.outer_radius = 0.014
	ring.mesh = tm
	ring.position = Vector3(-0.022, top + 0.01, -0.02)
	ring.rotation = Vector3(0, 0, PI * 0.5)
	ring.material_override = _mat(Color(0.7, 0.7, 0.72), 0.9)
	root.add_child(ring)
	return root


## Body armour plate: shooter's-cut top corners, a slight curve, a rubber edge trim.
## Centred on its middle, face toward -Z, 25 x 30 cm. Steel is matte grey coating,
## the legendary one gold; both wear the same scratches (Poly Haven, CC0).
const PLATE_W := 0.25
const PLATE_H := 0.30
const PLATE_T := 0.022
const PLATE_CUT := 0.065
const PLATE_BULGE := 0.018
const TEX := "res://assets/textures/armor_plate/"
static var _plate_mesh: ArrayMesh
static var _plate_mats := {}


static func plate(gold: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Plate"
	mi.mesh = _plate_arrays()
	mi.set_surface_override_material(0, _plate_face(gold))
	var edge := _mat(Color(0.07, 0.07, 0.075), 0.0)
	edge.roughness = 0.9
	edge.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.set_surface_override_material(1, edge)
	return mi


static func _plate_face(gold: bool) -> StandardMaterial3D:
	if _plate_mats.has(gold):
		return _plate_mats[gold]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.78, 0.34) if gold else Color(0.55, 0.56, 0.57)
	m.metallic = 1.0 if gold else 0.25
	m.roughness = 0.75 if gold else 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if ResourceLoader.exists(TEX + "plate_detail.png"):
		m.albedo_texture = load(TEX + "plate_detail.png")
		m.roughness_texture = load(TEX + "plate_rough.jpg")
		m.normal_enabled = true
		m.normal_texture = load(TEX + "plate_nor.jpg")
		m.normal_scale = 1.2
	_plate_mats[gold] = m
	return m


## The plate's outline, counter-clockwise seen from the front (-Z).
static func _outline() -> PackedVector2Array:
	var w := PLATE_W * 0.5
	var h := PLATE_H * 0.5
	var c := PLATE_CUT
	return PackedVector2Array([Vector2(w, -h), Vector2(-w, -h), Vector2(-w, h - c), Vector2(-w + c, h),
		Vector2(w - c, h), Vector2(w, h - c)])


## Bulge toward the front (-Z) in the middle, edges back: a single-curve plate.
static func _curve_z(x: float) -> float:
	var u := x / (PLATE_W * 0.5)
	return -PLATE_BULGE * (1.0 - u * u)


static func _plate_arrays() -> ArrayMesh:
	if _plate_mesh:
		return _plate_mesh
	var outline := _outline()
	# Subdivide each edge so the curve shows on the faces and the side strip.
	var ring := PackedVector2Array()
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var n := maxi(1, int(a.distance_to(b) / 0.025))
		for k in n:
			ring.append(a.lerp(b, float(k) / n))
	var tris := Geometry2D.triangulate_polygon(ring)
	var mesh := ArrayMesh.new()
	# Surface 0: front and back faces.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:              # -1 front (-Z), +1 back
		st.set_smooth_group(0 if side < 0.0 else 1)
		for t in range(0, tris.size(), 3):
			var order := [0, 1, 2] if side < 0.0 else [0, 2, 1]
			for o in order:
				var p := ring[tris[t + o]]
				st.set_uv(Vector2(p.x / PLATE_W + 0.5, 0.5 - p.y / PLATE_H))
				st.add_vertex(Vector3(p.x, p.y, _curve_z(p.x) + side * PLATE_T * 0.5))
	st.generate_normals()
	st.generate_tangents()
	st.commit(mesh)
	# Surface 1: the rubber edge all round.
	var ed := SurfaceTool.new()
	ed.begin(Mesh.PRIMITIVE_TRIANGLES)
	ed.set_smooth_group(-1)
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var fa := Vector3(a.x, a.y, _curve_z(a.x) - PLATE_T * 0.5 - 0.002)
		var fb := Vector3(b.x, b.y, _curve_z(b.x) - PLATE_T * 0.5 - 0.002)
		var ba := Vector3(a.x, a.y, _curve_z(a.x) + PLATE_T * 0.5 + 0.002)
		var bb := Vector3(b.x, b.y, _curve_z(b.x) + PLATE_T * 0.5 + 0.002)
		for v in [fa, ba, bb, fa, bb, fb]:
			ed.set_uv(Vector2.ZERO)
			ed.add_vertex(v)
	ed.generate_normals()
	ed.commit(mesh)
	_plate_mesh = mesh
	return mesh


static func _mat(c: Color, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = 0.45
	return m


static func _box(root: Node3D, size: Vector3, pos: Vector3, c: Color, metal: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(c, metal)
	root.add_child(mi)


static func _cyl(root: Node3D, r: float, h: float, pos: Vector3, c: Color, metal: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 14
	mi.mesh = cm
	mi.position = pos
	mi.material_override = _mat(c, metal)
	root.add_child(mi)
