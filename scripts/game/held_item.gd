class_name HeldItem
## Small hand-held models for pouch items, made from primitives: a steel plate, a first
## aid kit, a pill bottle, an injector, a smoke or gas grenade. Built in the hand's frame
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
				# A ceramic-steel plate held upright, face forward.
				_box(root, Vector3(0.2, 0.26, 0.025), Vector3(0, 0.09, -0.02),
					Color(0.78, 0.62, 0.2) if gold else Color(0.42, 0.44, 0.47), 0.8)
				_box(root, Vector3(0.17, 0.22, 0.006), Vector3(0, 0.09, -0.036), Color(0.18, 0.19, 0.2), 0.2)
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
	# Grenades: a can with a lever and ring on top.
	var col := Color(0.55, 0.62, 0.25) if id == "gas" else Color(0.38, 0.42, 0.4)
	_cyl(root, 0.034, 0.11, Vector3(0, 0.05, -0.02), col, 0.3)
	_cyl(root, 0.02, 0.02, Vector3(0, 0.115, -0.02), Color(0.3, 0.3, 0.32), 0.8)
	_box(root, Vector3(0.012, 0.07, 0.008), Vector3(0.03, 0.085, -0.02), Color(0.3, 0.3, 0.32), 0.8)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.008
	tm.outer_radius = 0.014
	ring.mesh = tm
	ring.position = Vector3(-0.022, 0.125, -0.02)
	ring.rotation = Vector3(0, 0, PI * 0.5)
	ring.material_override = _mat(Color(0.7, 0.7, 0.72), 0.9)
	root.add_child(ring)
	return root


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
