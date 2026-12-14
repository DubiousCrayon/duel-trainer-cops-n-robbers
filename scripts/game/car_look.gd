class_name CarLook
extends RefCounted
## How a car looks: a rounded little hatchback built in code. Nothing here touches
## physics or bullets; those use the boxes in CarShape, which this body follows closely.
##
## The lower body and the roof are lofts: slices along the car, each a rounded
## rectangle (superellipse), so the edges, nose and tail are soft. Pillars, glass,
## wheels with rims, mirrors, lights, door lines and seats are added on top.
## Two paint jobs: the rental (white with an orange and green stripe and a roof strip
## in the owner's colour) and the police car (black and white, light bar, push bar).
## update() turns the steering wheel, spins and steers the wheels and flashes the bar.

const HW := CarShape.WIDTH * 0.5
const HL := CarShape.LENGTH * 0.5
const WHEEL_R := 0.3
const WHEEL_W := 0.2
const WHEEL_Z := 1.3
const WHEEL_X := HW - 0.08

## Lower body slices, front to back: [z, half-width, bottom, top].
const BODY_ROWS := [
	[-2.0, 0.72, 0.4, 0.68], [-1.975, 0.8, 0.34, 0.74], [-1.92, 0.845, 0.31, 0.785],
	[-1.8, 0.86, 0.3, 0.82], [-1.4, 0.86, 0.3, 0.85], [-0.8, 0.86, 0.3, 0.885],
	[1.6, 0.86, 0.3, 0.9], [1.84, 0.855, 0.31, 0.89], [1.94, 0.83, 0.33, 0.865], [2.0, 0.75, 0.38, 0.81],
]
## Roof slices.
const ROOF_ROWS := [
	[-0.2, 0.75, 1.31, 1.37], [-0.15, 0.785, 1.3, 1.41], [-0.07, 0.8, 1.3, 1.42],
	[1.56, 0.8, 1.3, 1.42], [1.65, 0.785, 1.3, 1.41], [1.7, 0.75, 1.31, 1.37],
]

const WHITE := Color(0.93, 0.92, 0.88)
const POLICE_DARK := Color(0.06, 0.06, 0.08)

var steering: Node3D
var _steering_tilt := Basis.IDENTITY
var _steering_turn := 0.0
var _steer_nodes: Array[Node3D] = []      # front wheels: turn with steering
var _spin_nodes: Array[Node3D] = []       # all wheels: roll with speed
var _spin := 0.0
var _bar_red: StandardMaterial3D
var _bar_blue: StandardMaterial3D
var _root: Node3D
var _mats := {}


static func build(car: Node3D, color: Color, police: bool) -> CarLook:
	var look := CarLook.new()
	look._root = car
	look._build(color, police)
	return look


## Each frame: driver's steer (-1..1), whether someone drives, forward speed (m/s).
func update(delta: float, steer: float, driven: bool, forward_speed: float) -> void:
	_steering_turn = move_toward(_steering_turn, -steer * 1.6 if driven else 0.0, delta * 8.0)
	steering.basis = _steering_tilt * Basis(Vector3.UP, _steering_turn)
	var wheel_yaw := _steering_turn / 1.6 * 0.45
	for n in _steer_nodes:
		n.rotation.y = wheel_yaw
	_spin = fmod(_spin - forward_speed * delta / WHEEL_R, TAU)
	for n in _spin_nodes:
		n.rotation.x = _spin
	if _bar_red:
		var on := driven and int(Time.get_ticks_msec() / 180) % 2 == 0
		_bar_red.emission_energy_multiplier = 2.5 if on else (0.15 if driven else 0.0)
		_bar_blue.emission_energy_multiplier = 2.5 if driven and not on else (0.15 if driven else 0.0)


func _build(color: Color, police: bool) -> void:
	var dark := _mat(Color(0.07, 0.07, 0.08), 0.6)
	var trim := _mat(Color(0.2, 0.2, 0.22), 0.55)
	var paint := _paint()
	var body_color := func(z: float, y: float) -> Color:
		if police and (y < 0.56 or z < -0.82 or z > 1.62):
			return POLICE_DARK
		return WHITE
	_add(_loft(BODY_ROWS, 8.0, body_color), paint)
	_add(_loft(ROOF_ROWS, 6.0, func(_z: float, _y: float) -> Color: return WHITE), paint)
	var white := _mat(WHITE, 0.4)
	white.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pillars(white)
	_glass()
	_wheels()
	_details(dark, trim)
	_interior(dark, trim)
	if police:
		_police()
	else:
		_rental(color)


# --- parts --------------------------------------------------------------------

func _pillars(paint: Material) -> void:
	var px := HW - 0.075
	for s: float in [-1.0, 1.0]:
		# A-pillar along the windscreen edge.
		var a := Vector3(s * px, CarShape.BELT - 0.04, CarShape.WINDSHIELD_BASE_Z - 0.02)
		var b := Vector3(s * (px - 0.02), CarShape.ROOF_Y + 0.02, CarShape.ROOF_FRONT_Z)
		_beam(a, b, Vector2(0.08, 0.07), paint)
		# B-pillar behind the door window.
		_box(Vector3(0.09, CarShape.ROOF_Y - CarShape.BELT + 0.1, 0.12), Vector3(s * px, (CarShape.BELT + CarShape.ROOF_Y) * 0.5, 0.565), _mat(Color(0.1, 0.1, 0.11), 0.4))
		# C-pillar: a side panel from the rear side window to the sloped hatch glass.
		var poly := PackedVector2Array([
			Vector2(1.25, CarShape.BELT - 0.06), Vector2(CarShape.REAR_GLASS_BASE_Z + 0.02, CarShape.BELT - 0.06),
			Vector2(CarShape.ROOF_BACK_Z + 0.02, CarShape.ROOF_Y + 0.02), Vector2(1.25, CarShape.ROOF_Y + 0.02)])
		_add(_side_prism(poly, s * px, 0.1), paint)
	# Header above the windscreen and the top of the hatch.
	_box(Vector3(CarShape.WIDTH - 0.2, 0.05, 0.08), Vector3(0, CarShape.ROOF_Y, CarShape.ROOF_FRONT_Z + 0.02), paint)


func _glass() -> void:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.16, 0.22, 0.26, 0.42)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.metallic = 0.6
	glass.roughness = 0.05
	for w in CarShape.windows():
		var size: Vector3 = w[1]
		var at: Vector3 = w[0]
		if size.x < 0.05:
			# Side panes: down into the body so no gap shows at the rounded belt line.
			size.y += 0.1
			at.y -= 0.05
			at.x = signf(at.x) * (HW - 0.075)
		var m := _box(size, at, glass)
		m.rotation.x = -float(w[2])
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _wheels() -> void:
	var tyre := _mat(Color(0.05, 0.05, 0.055), 0.9)
	var rim := _mat(Color(0.72, 0.73, 0.75), 0.3, 0.8)
	var hub := _mat(Color(0.25, 0.26, 0.28), 0.4, 0.6)
	var arch := _mat(Color(0.02, 0.02, 0.02), 1.0)
	for sx: float in [-1.0, 1.0]:
		for z: float in [-WHEEL_Z, WHEEL_Z]:
			# Dark wheel arch: a disc just proud of the body side behind the tyre.
			var a := _cyl(WHEEL_R + 0.05, 0.07, Vector3(sx * (HW - 0.02), WHEEL_R, z), arch)
			a.rotation.z = PI * 0.5
			var pivot := Node3D.new()
			pivot.position = Vector3(sx * WHEEL_X, WHEEL_R, z)
			_root.add_child(pivot)
			if z < 0.0:
				_steer_nodes.append(pivot)
			var spin := Node3D.new()
			pivot.add_child(spin)
			_spin_nodes.append(spin)
			var t := _cyl(WHEEL_R, WHEEL_W, Vector3.ZERO, tyre, spin)
			t.rotation.z = PI * 0.5
			var r := _cyl(0.19, WHEEL_W + 0.01, Vector3.ZERO, rim, spin)
			r.rotation.z = PI * 0.5
			var h := _cyl(0.06, WHEEL_W + 0.03, Vector3.ZERO, hub, spin)
			h.rotation.z = PI * 0.5
			# Five spokes on the outer face, so you can see the wheel turn.
			for k in 5:
				var sp := _box(Vector3(0.012, 0.15, 0.04), Vector3.ZERO, hub, spin)
				var ang := TAU * k / 5.0
				sp.rotation.x = ang
				sp.position = Vector3(sx * (WHEEL_W * 0.5 + 0.008), 0.0, 0.0) + Basis(Vector3.RIGHT, ang) * Vector3(0, 0.1, 0)


func _details(dark: Material, trim: Material) -> void:
	# Bumpers wrapping the nose and tail.
	_rounded_bar(Vector3(CarShape.WIDTH - 0.06, 0.16, 0.12), Vector3(0, 0.42, -HL + 0.03), trim)
	_rounded_bar(Vector3(CarShape.WIDTH - 0.06, 0.16, 0.12), Vector3(0, 0.44, HL - 0.03), trim)
	# Grille and number plates.
	_box(Vector3(0.6, 0.09, 0.04), Vector3(0, 0.6, -HL + 0.02), dark)
	var plate := _mat(Color(0.95, 0.95, 0.9), 0.5)
	_box(Vector3(0.36, 0.1, 0.02), Vector3(0, 0.42, -HL - 0.04), plate)
	_box(Vector3(0.36, 0.1, 0.02), Vector3(0, 0.62, HL + 0.005), plate)
	# Headlights and tail lights.
	var head := _mat(Color(1, 1, 0.9), 0.1)
	head.emission_enabled = true
	head.emission = Color(1, 0.97, 0.85)
	head.emission_energy_multiplier = 0.6
	var tail := _mat(Color(0.75, 0.04, 0.04), 0.2)
	tail.emission_enabled = true
	tail.emission = Color(0.8, 0.02, 0.02)
	tail.emission_energy_multiplier = 0.4
	for sx: float in [-1.0, 1.0]:
		var hl := _cyl(0.07, 0.06, Vector3(sx * 0.58, 0.7, -HL + 0.035), head)
		hl.rotation.x = PI * 0.5
		hl.scale = Vector3(1.7, 1.0, 1.0)
		_box(Vector3(0.14, 0.22, 0.06), Vector3(sx * 0.68, 0.72, HL - 0.02), tail)
		# Door line, handle and wing mirror.
		var side := sx * (HW + 0.002)
		for z: float in [-0.78, 0.62]:
			_box(Vector3(0.012, 0.5, 0.012), Vector3(side, 0.6, z), dark)
		_box(Vector3(0.02, 0.025, 0.11), Vector3(sx * (HW + 0.008), 0.78, 0.45), dark)
		var mx := sx * (HW + 0.07)
		_box(Vector3(0.1, 0.03, 0.03), Vector3(sx * (HW + 0.02), CarShape.BELT + 0.04, CarShape.WINDSHIELD_BASE_Z + 0.14), dark)
		_box(Vector3(0.1, 0.08, 0.05), Vector3(mx, CarShape.BELT + 0.08, CarShape.WINDSHIELD_BASE_Z + 0.14), dark)
	# Black seals along the window line.
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(0.03, 0.025, CarShape.REAR_GLASS_BASE_Z - CarShape.WINDSHIELD_BASE_Z), Vector3(sx * (HW - 0.06), CarShape.BELT + 0.0, (CarShape.REAR_GLASS_BASE_Z + CarShape.WINDSHIELD_BASE_Z) * 0.5), dark)


func _interior(dark: Material, trim: Material) -> void:
	_box(Vector3(CarShape.WIDTH - 0.24, 0.12, 0.36), Vector3(0, CarShape.BELT + 0.02, CarShape.WINDSHIELD_BASE_Z + 0.2), trim)
	var seat := _mat(Color(0.14, 0.14, 0.16), 0.9)
	for x: float in [-0.38, 0.38]:
		var back := _box(Vector3(0.46, 0.62, 0.1), Vector3(x, 0.98, 0.5), seat)
		back.rotation.x = deg_to_rad(-10.0)
		_box(Vector3(0.24, 0.13, 0.08), Vector3(x, 1.36, 0.56), seat)
	_box(Vector3(CarShape.WIDTH - 0.3, 0.45, 0.1), Vector3(0, 0.95, 1.55), seat)
	# Steering column and wheel.
	var sw := CarShape.STEERING_WHEEL
	var tilt := Basis(Vector3.RIGHT, PI * 0.5 - CarShape.STEERING_TILT)    # torus axis +Y -> toward the driver
	var col := _box(Vector3(0.05, 0.05, 0.34), Vector3.ZERO, dark)
	col.basis = tilt * Basis(Vector3.RIGHT, -PI * 0.5)
	col.position = sw + tilt * Vector3(0, -0.17, 0)
	steering = Node3D.new()
	steering.basis = tilt
	_steering_tilt = tilt
	steering.position = sw
	_root.add_child(steering)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = CarShape.STEERING_RADIUS - 0.022
	tm.outer_radius = CarShape.STEERING_RADIUS + 0.022
	tm.rings = 24
	tm.ring_segments = 8
	rim.mesh = tm
	rim.material_override = dark
	steering.add_child(rim)
	_box(Vector3(CarShape.STEERING_RADIUS * 2.0, 0.02, 0.035), Vector3.ZERO, dark, steering)


func _rental(color: Color) -> void:
	var orange := _mat(Color(0.95, 0.5, 0.12), 0.45)
	var green := _mat(Color(0.3, 0.68, 0.25), 0.45)
	var owner := _mat(color, 0.45)
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(0.012, 0.09, CarShape.LENGTH * 0.78), Vector3(sx * (HW + 0.003), 0.7, -0.05), orange)
		_box(Vector3(0.012, 0.2, 0.95), Vector3(sx * (HW + 0.003), 0.48, HL - 0.62), green)
		_box(Vector3(0.07, 0.015, CarShape.ROOF_BACK_Z - CarShape.ROOF_FRONT_Z - 0.1),
			Vector3(sx * (HW - 0.16), CarShape.HEIGHT + 0.002, (CarShape.ROOF_BACK_Z + CarShape.ROOF_FRONT_Z) * 0.5), owner)
	var hood := _box(Vector3(0.28, 0.012, 1.0), Vector3(-0.3, 0.875, -1.3), green)
	hood.rotation.x = atan2(0.885 - 0.85, 0.6)


func _police() -> void:
	var dark := _mat(POLICE_DARK, 0.4)
	# Light bar on the roof: dark base, red on the left, blue on the right.
	var bz := 0.25
	_box(Vector3(1.0, 0.06, 0.24), Vector3(0, CarShape.HEIGHT + 0.03, bz), dark)
	_bar_red = _mat(Color(0.75, 0.05, 0.05), 0.2)
	_bar_red.emission_enabled = true
	_bar_red.emission = Color(1, 0.05, 0.05)
	_bar_red.emission_energy_multiplier = 0.0
	_bar_blue = _mat(Color(0.05, 0.15, 0.8), 0.2)
	_bar_blue.emission_enabled = true
	_bar_blue.emission = Color(0.1, 0.3, 1)
	_bar_blue.emission_energy_multiplier = 0.0
	_box(Vector3(0.42, 0.09, 0.2), Vector3(-0.24, CarShape.HEIGHT + 0.1, bz), _bar_red)
	_box(Vector3(0.42, 0.09, 0.2), Vector3(0.24, CarShape.HEIGHT + 0.1, bz), _bar_blue)
	_box(Vector3(0.06, 0.09, 0.2), Vector3(0, CarShape.HEIGHT + 0.1, bz), _mat(Color(0.85, 0.85, 0.85), 0.3))
	# Push bar on the front.
	for sx: float in [-0.42, 0.42]:
		_box(Vector3(0.05, 0.4, 0.05), Vector3(sx, 0.56, -HL - 0.1), dark)
	_box(Vector3(0.95, 0.05, 0.05), Vector3(0, 0.72, -HL - 0.1), dark)
	_box(Vector3(0.95, 0.05, 0.05), Vector3(0, 0.46, -HL - 0.1), dark)
	_box(Vector3(0.05, 0.05, 0.12), Vector3(-0.42, 0.46, -HL - 0.04), dark)
	_box(Vector3(0.05, 0.05, 0.12), Vector3(0.42, 0.46, -HL - 0.04), dark)
	# POLICE on both front doors.
	for sx: float in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = "POLICE"
		l.font_size = 72
		l.outline_size = 0
		l.pixel_size = 0.0028
		l.modulate = Color(0.08, 0.1, 0.22)
		l.double_sided = false
		l.position = Vector3(sx * (HW + 0.012), 0.7, 0.0)
		l.rotation.y = sx * PI * 0.5
		_root.add_child(l)


# --- mesh building ------------------------------------------------------------

## Body paint uses each vertex's colour (white, or black panels on the police car).
func _paint() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.35
	m.metallic = 0.15
	return m


## A loft through rows of [z, half-width, bottom, top]; each slice is a superellipse with
## exponent `n` (higher = squarer). Rows are resampled every few cm so slopes stay smooth.
func _loft(rows: Array, n: float, tint: Callable) -> ArrayMesh:
	var slices: Array = []
	for i in rows.size() - 1:
		var r0: Array = rows[i]
		var r1: Array = rows[i + 1]
		var steps := maxi(1, ceili((float(r1[0]) - float(r0[0])) / 0.05))
		for k in steps:
			var t := float(k) / steps
			slices.append([lerpf(r0[0], r1[0], t), lerpf(r0[1], r1[1], t), lerpf(r0[2], r1[2], t), lerpf(r0[3], r1[3], t)])
	slices.append(rows[rows.size() - 1])
	const SEGS := 56
	var rings: Array = []
	for s: Array in slices:
		var z: float = s[0]
		var hw: float = s[1]
		var yc := (float(s[2]) + float(s[3])) * 0.5
		var hh := (float(s[3]) - float(s[2])) * 0.5
		var ring := PackedVector3Array()
		for j in SEGS:
			var t := TAU * j / SEGS
			var c := cos(t)
			var sn := sin(t)
			ring.append(Vector3(hw * signf(c) * pow(absf(c), 2.0 / n), yc + hh * signf(sn) * pow(absf(sn), 2.0 / n), z))
		rings.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for i in rings.size() - 1:
		var r0: PackedVector3Array = rings[i]
		var r1: PackedVector3Array = rings[i + 1]
		for j in SEGS:
			var j1 := (j + 1) % SEGS
			for p: Vector3 in [r0[j], r1[j], r0[j1], r0[j1], r1[j], r1[j1]]:
				st.set_color(tint.call(p.z, p.y))
				st.add_vertex(p)
	# Flat end caps.
	st.set_smooth_group(0xFFFFFFFF)
	for e in 2:
		var ring: PackedVector3Array = rings[0] if e == 0 else rings[rings.size() - 1]
		var c := Vector3.ZERO
		for p in ring:
			c += p
		c /= ring.size()
		for j in SEGS:
			var j1 := (j + 1) % SEGS
			var tri: Array = [c, ring[j], ring[j1]] if e == 0 else [c, ring[j1], ring[j]]
			for p: Vector3 in tri:
				st.set_color(tint.call(p.z, p.y))
				st.add_vertex(p)
	st.generate_normals()
	return st.commit()


## A flat polygon in the car's side plane (points are z, y) given thickness, at x.
func _side_prism(poly: PackedVector2Array, x: float, thick: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0xFFFFFFFF)
	var tris := Geometry2D.triangulate_polygon(poly)
	var xo := x + thick * 0.5
	var xi := x - thick * 0.5
	for face: float in [xo, xi]:
		for k in range(0, tris.size(), 3):
			var idx := [tris[k], tris[k + 1], tris[k + 2]]
			if face == xi:
				idx.reverse()
			for i: int in idx:
				st.add_vertex(Vector3(face, poly[i].y, poly[i].x))
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var quad := [Vector3(xo, a.y, a.x), Vector3(xi, a.y, a.x), Vector3(xo, b.y, b.x),
			Vector3(xo, b.y, b.x), Vector3(xi, a.y, a.x), Vector3(xi, b.y, b.x)]
		for p: Vector3 in quad:
			st.add_vertex(p)
	st.generate_normals()
	var m := st.commit()
	return m


func _add(mesh: Mesh, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	(parent if parent else _root).add_child(mi)
	return mi


func _box(size: Vector3, at: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var mi := _add(b, mat, parent)
	mi.position = at
	return mi


## A box with rounded ends (a capsule squashed into a bar), for bumpers.
func _rounded_bar(size: Vector3, at: Vector3, mat: Material) -> void:
	var c := CapsuleMesh.new()
	c.radius = 0.5
	c.height = size.x / size.y
	c.radial_segments = 16
	c.rings = 4
	var mi := _add(c, mat)
	mi.rotation.z = PI * 0.5
	mi.scale = Vector3(size.y, size.y, size.z)
	mi.position = at


func _cyl(radius: float, height: float, at: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 24
	c.rings = 1
	var mi := _add(c, mat, parent)
	mi.position = at
	return mi


## A beam of the given cross-section (x, y) from a to b.
func _beam(a: Vector3, b: Vector3, section: Vector2, mat: Material) -> void:
	var d := b - a
	var mi := _box(Vector3(section.x, section.y, d.length()), (a + b) * 0.5, mat)
	mi.basis = Basis.looking_at(d, Vector3.UP)


func _mat(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var key := "%s/%s/%s" % [c, rough, metal]
	if _mats.has(key) and not _mats[key].emission_enabled:
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	_mats[key] = m
	return m
