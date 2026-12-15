class_name CarLook
extends RefCounted
## How a car looks, built in code. Nothing here touches physics or bullets; those use
## the boxes in CarShape.of(vehicle_id), which each body follows closely.
##
## The lower body and the roof are lofts: slices along the car, each a rounded
## rectangle (superellipse), so the edges, nose and tail are soft. Pillars, glass,
## wheels with rims, mirrors, lights, door lines and seats are added on top.
##
## Body styles (CarShape.PROFILES): the rental hatchback (Spark; the Royal E police car
## uses the same body), a small sedan (Tensa), a big police sedan (Royal J), a panel van,
## a pickup with a bed cover (Titan), a muscle car (Wild) and a mid-engined supercar
## (Soltempra). Paint: the rental (white with an orange and green stripe and a roof strip
## in the owner's colour), the police car (black and white, light bar, push bar), or the
## model's own colour with the owner's colour as an accent.
## Textures: seat fabric, leather and diamond plate (Poly Haven, CC0); tyre tread and
## grilles drawn in code; clear-coated paint with a fine orange-peel ripple.
## update() turns the steering wheel, spins and steers the wheels and flashes the bar.

const WHITE := Color(0.93, 0.92, 0.88)
const POLICE_DARK := Color(0.06, 0.06, 0.08)

## The rental hatchback's hand-tuned lower body slices, front to back: [z, half-width, bottom, top].
const HATCH_BODY_ROWS := [
	[-2.0, 0.72, 0.4, 0.68], [-1.975, 0.8, 0.34, 0.74], [-1.92, 0.845, 0.31, 0.785],
	[-1.8, 0.86, 0.3, 0.82], [-1.4, 0.86, 0.3, 0.85], [-0.8, 0.86, 0.3, 0.885],
	[1.6, 0.86, 0.3, 0.9], [1.84, 0.855, 0.31, 0.89], [1.94, 0.83, 0.33, 0.865], [2.0, 0.75, 0.38, 0.81],
]
## The hatchback's roof slices.
const HATCH_ROOF_ROWS := [
	[-0.2, 0.75, 1.31, 1.37], [-0.15, 0.785, 1.3, 1.41], [-0.07, 0.8, 1.3, 1.42],
	[1.56, 0.8, 1.3, 1.42], [1.65, 0.785, 1.3, 1.41], [1.7, 0.75, 1.31, 1.37],
]

## Each model's own paint (colour, metallic, roughness) and number plate.
const MODELS := {
	"fukurou_spark": {"paint": Color(0.93, 0.92, 0.88), "metal": 0.15, "rough": 0.35, "plate": "RNT 427"},
	"royal_e": {"paint": Color(0.93, 0.92, 0.88), "metal": 0.15, "rough": 0.35, "plate": "PD 1180"},
	"fukurou_tensa": {"paint": Color(0.52, 0.58, 0.64), "metal": 0.55, "rough": 0.3, "plate": "TNS 802"},
	"royal_j": {"paint": Color(0.93, 0.92, 0.88), "metal": 0.15, "rough": 0.3, "plate": "PD 2207"},
	"longhorn_van": {"paint": Color(0.9, 0.9, 0.87), "metal": 0.05, "rough": 0.5, "plate": "LHV 316"},
	"longhorn_titan": {"paint": Color(0.14, 0.25, 0.19), "metal": 0.35, "rough": 0.38, "plate": "TTN 550"},
	"longhorn_wild": {"paint": Color(0.86, 0.36, 0.07), "metal": 0.25, "rough": 0.28, "plate": "WLD 75"},
	"buletti_soltempra": {"paint": Color(0.66, 0.03, 0.04), "metal": 0.4, "rough": 0.22, "plate": "SOL 90"},
}

static var _tex := {}

var steering: Node3D
var s: CarShape
var _style := "hatch"
var _vid := "fukurou_spark"
var _police := false
var _hw := 0.86
var _hl := 2.0
var _wheel_w := 0.2
var _steering_tilt := Basis.IDENTITY
var _steering_turn := 0.0
var _steer_nodes: Array[Node3D] = []      # front wheels: turn with steering
var _spin_nodes: Array[Node3D] = []       # all wheels: roll with speed
var _spin := 0.0
var _bar_red: StandardMaterial3D
var _bar_blue: StandardMaterial3D
var _root: Node3D
var _mats := {}


static func build(car: Node3D, color: Color, police: bool, vehicle_id := "fukurou_spark") -> CarLook:
	var look := CarLook.new()
	look._root = car
	look._vid = vehicle_id
	look.s = CarShape.of(vehicle_id)
	look._style = look.s.style
	look._police = police
	look._hw = look.s.width * 0.5
	look._hl = look.s.length * 0.5
	look._wheel_w = float({"van": 0.22, "pickup": 0.28, "muscle": 0.27, "super": 0.29}.get(look._style, 0.2))
	look._build(color)
	return look


## Each frame: driver's steer (-1..1), whether someone drives, forward speed (m/s).
func update(delta: float, steer: float, driven: bool, forward_speed: float) -> void:
	_steering_turn = move_toward(_steering_turn, -steer * 1.6 if driven else 0.0, delta * 8.0)
	steering.basis = _steering_tilt * Basis(Vector3.UP, _steering_turn)
	var wheel_yaw := _steering_turn / 1.6 * 0.45
	for n in _steer_nodes:
		n.rotation.y = wheel_yaw
	_spin = fmod(_spin - forward_speed * delta / s.wheel_r, TAU)
	for n in _spin_nodes:
		n.rotation.x = _spin
	if _bar_red:
		var on := driven and int(Time.get_ticks_msec() / 180) % 2 == 0
		_bar_red.emission_energy_multiplier = 2.5 if on else (0.15 if driven else 0.0)
		_bar_blue.emission_energy_multiplier = 2.5 if driven and not on else (0.15 if driven else 0.0)


func _model() -> Dictionary:
	return MODELS.get(_vid, MODELS["fukurou_spark"])


func _base_color() -> Color:
	return WHITE if _police else (_model().paint as Color)


func _build(color: Color) -> void:
	var dark := _mat(Color(0.07, 0.07, 0.08), 0.6)
	var trim := _mat(Color(0.2, 0.2, 0.22), 0.55)
	var paint := _paint()
	var base := _base_color()
	var police := _police
	var style := _style
	var shape := s
	var dark_y := lerpf(shape.clearance, shape.belt, 0.448)
	var dark_back := (shape.rear_glass_base_z if shape.rear_glass else _hl) - 0.33
	var body_color := func(z: float, y: float) -> Color:
		if police and (y < dark_y or z < shape.windshield_base_z - 0.02 or z > dark_back):
			return POLICE_DARK
		return base
	var flat := func(_z: float, _y: float) -> Color: return base
	if style in ["van", "pickup", "super"]:
		# Unpainted cladding (carbon on the supercar) along the bottom of the sides.
		var clad := _mat(Color(0.05, 0.05, 0.06) if style == "super" else Color(0.12, 0.12, 0.13), 0.7)
		var span := (shape.wheel_z - shape.wheel_r - 0.1) * 2.0
		for sx: float in [-1.0, 1.0]:
			_box(Vector3(0.02, 0.12, span), Vector3(sx * (_hw + 0.004), shape.clearance + 0.07, 0.0), clad)
	if style == "hatch":
		_add(_loft(HATCH_BODY_ROWS, 8.0, body_color), paint)
		_add(_loft(HATCH_ROOF_ROWS, 6.0, flat), paint)
	else:
		var n := float({"sedan": 7.0, "van": 10.0, "pickup": 9.0, "muscle": 7.5, "super": 5.0}.get(style, 8.0))
		_add(_loft(_body_rows(), n, body_color), paint)
		if style == "van":
			_add(_loft(_roof_rows(shape.roof_front_z, shape.c_pillar_z + 0.08), 6.0, flat), paint)
			_add(_loft(_cargo_rows(), 14.0, flat), paint)
		else:
			_add(_loft(_roof_rows(shape.roof_front_z, shape.roof_back_z), 5.0 if style == "super" else 6.0, flat), paint)
	var body_mat := _mat(base, 0.4)
	body_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pillars(body_mat)
	_glass()
	_wheels()
	_details(dark, trim)
	_interior(dark, trim)
	match style:
		"sedan": _sedan(color, dark)
		"van": _van(color, dark, trim)
		"pickup": _pickup(color, dark, trim)
		"muscle": _muscle(color, dark)
		"super": _super(color, dark)
	if police:
		_police_kit()
	elif style == "hatch":
		_rental(color)


# --- body slices --------------------------------------------------------------

## Lower body: nose, hood rising to the windscreen, flat sides, boot/tail.
func _body_rows() -> Array:
	var hl := _hl
	var hw := _hw
	var c := s.clearance
	var h := s.hood_y
	var t := s.tail_y
	var nose_round := 0.25
	var tip := 0.12
	if _style == "super":
		nose_round = 0.45      # long low wedge
		tip = 0.06
	elif _style == "van":
		nose_round = 0.18
	return [
		[-hl, hw - 0.13, c + tip, h - 0.12],
		[-hl + 0.03, hw - 0.05, c + tip * 0.45, h - 0.05],
		[-hl + 0.1, hw - 0.015, c + 0.015, h - 0.012],
		[-hl + nose_round, hw, c, h],
		[s.windshield_base_z, hw, c, s.belt - 0.005],
		[hl - 0.45, hw, c, t],
		[hl - 0.18, hw - 0.005, c + 0.01, t - 0.01],
		[hl - 0.07, hw - 0.03, c + 0.03, t - 0.04],
		[hl, hw - 0.12, c + 0.09, t - 0.1],
	]


## Roof slices from z0 to z1, softly rounded at both ends.
func _roof_rows(z0: float, z1: float) -> Array:
	var hw := _hw
	var r := s.roof_y
	var top := s.height
	return [
		[z0 - 0.05, hw - 0.11, r - 0.01, top - 0.05], [z0, hw - 0.075, r - 0.02, top - 0.01],
		[z0 + 0.08, hw - 0.06, r - 0.02, top], [z1 - 0.08, hw - 0.06, r - 0.02, top],
		[z1, hw - 0.075, r - 0.02, top - 0.01], [z1 + 0.05, hw - 0.11, r - 0.01, top - 0.05],
	]


## The van's cargo box: full width from the window line to the roof, square back.
func _cargo_rows() -> Array:
	var hw := _hw
	var b := s.belt - 0.03
	var top := s.height
	var z0 := s.c_pillar_z
	return [
		[z0, hw - 0.06, b, top - 0.02], [z0 + 0.06, hw - 0.015, b, top],
		[_hl - 0.06, hw - 0.015, b, top], [_hl, hw - 0.05, b + 0.02, top - 0.03],
	]


# --- parts --------------------------------------------------------------------

func _pillars(paint: Material) -> void:
	var px := _hw - 0.075
	var black := _mat(Color(0.1, 0.1, 0.11), 0.4)
	for sx: float in [-1.0, 1.0]:
		# A-pillar along the windscreen edge.
		var a := Vector3(sx * px, s.belt - 0.04, s.windshield_base_z - 0.02)
		var b := Vector3(sx * (px - 0.02), s.roof_y + 0.02, s.roof_front_z)
		_beam(a, b, Vector2(0.08, 0.07), paint)
		# B-pillar behind the door window.
		_box(Vector3(0.09, s.roof_y - s.belt + 0.1, 0.12), Vector3(sx * px, (s.belt + s.roof_y) * 0.5, s.b_pillar_z + 0.065), black)
		if _style == "van":
			continue      # the cargo box is the rest of the side
		# C-pillar: a side panel from the rear side window to the sloped rear glass.
		var front := s.c_pillar_z if s.has_rear_side_window() else s.b_pillar_z + 0.12
		var poly := PackedVector2Array([
			Vector2(front, s.belt - 0.06), Vector2(s.rear_glass_base_z + 0.02, s.belt - 0.06),
			Vector2(s.roof_back_z + 0.02, s.roof_y + 0.02), Vector2(front, s.roof_y + 0.02)])
		_add(_side_prism(poly, sx * px, 0.1), paint)
	# Header above the windscreen.
	_box(Vector3(s.width - 0.2, 0.05, 0.08), Vector3(0, s.roof_y, s.roof_front_z + 0.02), paint)


func _glass() -> void:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.16, 0.22, 0.26, 0.42)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.metallic = 0.6
	glass.roughness = 0.05
	for w in s.panes():
		var size: Vector3 = w[1]
		var at: Vector3 = w[0]
		if size.x < 0.05:
			# Side panes: down into the body so no gap shows at the rounded belt line.
			size.y += 0.1
			at.y -= 0.05
			at.x = signf(at.x) * (_hw - 0.075)
		var m := _box(size, at, glass)
		m.rotation.x = -float(w[2])
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _wheels() -> void:
	var r := s.wheel_r
	var ww := _wheel_w
	var tyre := _tyre_mat()
	var rim_col: Color = {"pickup": Color(0.42, 0.43, 0.45), "super": Color(0.16, 0.16, 0.18),
		"van": Color(0.55, 0.56, 0.58), "muscle": Color(0.8, 0.81, 0.83)}.get(_style, Color(0.72, 0.73, 0.75))
	var rim := _mat(rim_col, 0.3, 0.8)
	var hub := _mat(Color(0.25, 0.26, 0.28), 0.4, 0.6)
	var arch := _mat(Color(0.02, 0.02, 0.02), 1.0)
	var flare := _mat(Color(0.08, 0.08, 0.09), 0.7)
	var spokes := int({"super": 10, "muscle": 5, "pickup": 6, "van": 8}.get(_style, 5))
	var rim_r := r * (0.72 if _style == "super" else 0.63)
	var wx := _hw - 0.08 - (ww - 0.2) * 0.5
	for sx: float in [-1.0, 1.0]:
		for z: float in [-s.wheel_z, s.wheel_z]:
			# Dark wheel arch: a disc just proud of the body side behind the tyre.
			var a := _cyl(r + 0.05, 0.07, Vector3(sx * (_hw - 0.02), r, z), arch)
			a.rotation.z = PI * 0.5
			if _style in ["pickup", "muscle"]:
				var fl := _cyl(r + 0.09, 0.05, Vector3(sx * (_hw + 0.005), r + 0.01, z), flare)
				fl.rotation.z = PI * 0.5
			var pivot := Node3D.new()
			pivot.position = Vector3(sx * wx, r, z)
			_root.add_child(pivot)
			if z < 0.0:
				_steer_nodes.append(pivot)
			var spin := Node3D.new()
			pivot.add_child(spin)
			_spin_nodes.append(spin)
			var t := _cyl(r, ww, Vector3.ZERO, tyre, spin)
			t.rotation.z = PI * 0.5
			var rm := _cyl(rim_r, ww + 0.01, Vector3.ZERO, rim, spin)
			rm.rotation.z = PI * 0.5
			var h := _cyl(r * 0.2, ww + 0.03, Vector3.ZERO, hub, spin)
			h.rotation.z = PI * 0.5
			# Spokes on the outer face, so you can see the wheel turn.
			var thin := 0.025 if spokes > 6 else 0.04
			for k in spokes:
				var sp := _box(Vector3(0.012, rim_r * 0.8, thin), Vector3.ZERO, hub, spin)
				var ang := TAU * k / float(spokes)
				sp.rotation.x = ang
				sp.position = Vector3(sx * (ww * 0.5 + 0.008), 0.0, 0.0) + Basis(Vector3.RIGHT, ang) * Vector3(0, rim_r * 0.53, 0)
			if _style == "super":
				# Big brake disc and a yellow caliper.
				var disc := _cyl(rim_r * 0.85, 0.03, Vector3(-sx * (ww * 0.5 - 0.04), 0, 0), _mat(Color(0.35, 0.35, 0.36), 0.3, 0.9), spin)
				disc.rotation.z = PI * 0.5
				_box(Vector3(0.05, 0.12, 0.08), Vector3(sx * (wx - ww * 0.5 + 0.06), r + rim_r * 0.55, z), _mat(Color(0.95, 0.75, 0.1), 0.4))


func _details(dark: Material, trim: Material) -> void:
	var hl := _hl
	var w := s.width
	var c := s.clearance
	var chrome := _mat(Color(0.85, 0.86, 0.88), 0.12, 1.0)
	var bumper: Material = chrome if _style == "muscle" else trim
	# Bumpers wrapping the nose and tail.
	var by := c + 0.12
	if _style == "super":
		# Splitter and diffuser instead of bumpers.
		_box(Vector3(w - 0.2, 0.03, 0.22), Vector3(0, c + 0.02, -hl + 0.08), dark)
		_box(Vector3(w - 0.4, 0.14, 0.2), Vector3(0, c + 0.08, hl - 0.06), dark)
		for k in 5:
			_box(Vector3(0.015, 0.14, 0.22), Vector3(-0.4 + k * 0.2, c + 0.08, hl - 0.05), trim)
	else:
		_rounded_bar(Vector3(w - 0.06, 0.16, 0.12), Vector3(0, by, -hl + 0.03), bumper)
		_rounded_bar(Vector3(w - 0.06, 0.16, 0.12), Vector3(0, by + 0.02, hl - 0.03), bumper)
	# Grille.
	var gy := s.hood_y - 0.25
	var gsize: Vector3 = {"van": Vector3(1.0, 0.3, 0.04), "pickup": Vector3(1.3, 0.42, 0.05),
		"muscle": Vector3(1.4, 0.22, 0.04), "super": Vector3(1.1, 0.16, 0.04),
		"sedan": Vector3(0.85, 0.16, 0.04)}.get(_style, Vector3(0.6, 0.09, 0.04))
	if _style == "super":
		gy = c + 0.18
	elif _style == "pickup":
		gy = s.hood_y - 0.32
	var gz := -hl + (0.02 if _style == "hatch" else 0.035)
	var gm := _box(gsize, Vector3(0, gy, gz), dark if _style == "hatch" else _grille_mat())
	gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _style in ["pickup", "sedan", "van"]:
		# Chrome surround.
		_box(Vector3(gsize.x + 0.06, 0.03, 0.05), Vector3(0, gy + gsize.y * 0.5 + 0.015, gz), chrome)
		_box(Vector3(gsize.x + 0.06, 0.03, 0.05), Vector3(0, gy - gsize.y * 0.5 - 0.015, gz), chrome)
	# Number plates, with their text.
	var plate := _mat(Color(0.95, 0.95, 0.9), 0.5)
	var front_plate := Vector3(0, by, -hl - 0.04)
	var back_plate := Vector3(0, s.tail_y - 0.28, hl + 0.005)
	if _style == "super":
		front_plate = Vector3(0, c + 0.12, -hl)
		back_plate = Vector3(0, c + 0.3, hl + 0.005)
	_box(Vector3(0.36, 0.1, 0.02), front_plate, plate)
	_box(Vector3(0.36, 0.1, 0.02), back_plate, plate)
	_plate_text(front_plate + Vector3(0, 0, -0.012), PI)
	_plate_text(back_plate + Vector3(0, 0, 0.012), 0.0)
	# Headlights and tail lights.
	var head := _mat(Color(1, 1, 0.9), 0.1)
	head.emission_enabled = true
	head.emission = Color(1, 0.97, 0.85)
	head.emission_energy_multiplier = 0.6
	var tail := _mat(Color(0.75, 0.04, 0.04), 0.2)
	tail.emission_enabled = true
	tail.emission = Color(0.8, 0.02, 0.02)
	tail.emission_energy_multiplier = 0.4
	var ty := s.tail_y - 0.18
	for sx: float in [-1.0, 1.0]:
		match _style:
			"hatch":
				var hlm := _cyl(0.07, 0.06, Vector3(sx * 0.58, 0.7, -hl + 0.035), head)
				hlm.rotation.x = PI * 0.5
				hlm.scale = Vector3(1.7, 1.0, 1.0)
				_box(Vector3(0.14, 0.22, 0.06), Vector3(sx * 0.68, 0.72, hl - 0.02), tail)
			"sedan":
				_box(Vector3(0.34, 0.09, 0.06), Vector3(sx * (_hw - 0.3), s.hood_y - 0.14, -hl + 0.02), head)
				_box(Vector3(0.4, 0.1, 0.05), Vector3(sx * (_hw - 0.26), ty, hl - 0.03), tail)
			"van":
				_box(Vector3(0.24, 0.17, 0.06), Vector3(sx * (_hw - 0.3), s.hood_y - 0.2, -hl + 0.02), head)
				_box(Vector3(0.12, 0.5, 0.06), Vector3(sx * (_hw - 0.09), s.belt + 0.1, hl - 0.02), tail)
			"pickup":
				_box(Vector3(0.26, 0.2, 0.06), Vector3(sx * (_hw - 0.3), s.hood_y - 0.22, -hl + 0.02), head)
				_box(Vector3(0.12, 0.36, 0.06), Vector3(sx * (_hw - 0.08), ty, hl - 0.02), tail)
			"muscle":
				for k: float in [0.0, 1.0]:
					var lm := _cyl(0.075, 0.06, Vector3(sx * (_hw - 0.2 - k * 0.2), gy, -hl + 0.03), head)
					lm.rotation.x = PI * 0.5
				_box(Vector3(0.62, 0.09, 0.05), Vector3(sx * (_hw - 0.4), ty + 0.02, hl - 0.025), tail)
			"super":
				var sl := _box(Vector3(0.5, 0.035, 0.12), Vector3(sx * (_hw - 0.34), s.hood_y - 0.06, -hl + 0.28), head)
				sl.rotation.y = sx * 0.25
				_box(Vector3(0.7, 0.04, 0.05), Vector3(sx * (_hw - 0.45), s.tail_y - 0.09, hl - 0.02), tail)
		# Door lines, handles and wing mirror.
		var side := sx * (_hw + 0.002)
		var door_mid := (s.belt + s.clearance) * 0.5 + 0.05
		var door_h := (s.belt - s.clearance) - 0.08
		var door_front := s.windshield_base_z + 0.02
		var door_back := s.b_pillar_z + 0.12
		for z: float in [door_front, door_back]:
			_box(Vector3(0.012, door_h, 0.012), Vector3(side, door_mid, z), dark)
		if _style in ["sedan", "pickup"]:
			# Rear doors.
			_box(Vector3(0.012, door_h, 0.012), Vector3(side, door_mid, s.c_pillar_z + 0.08), dark)
			_box(Vector3(0.02, 0.025, 0.11), Vector3(sx * (_hw + 0.008), s.belt - 0.1, s.c_pillar_z - 0.1), dark)
		_box(Vector3(0.02, 0.025, 0.11), Vector3(sx * (_hw + 0.008), s.belt - 0.1, door_back - 0.17), dark)
		var big := _style in ["van", "pickup"]
		var mz := s.windshield_base_z + 0.14
		if big:
			_box(Vector3(0.12, 0.03, 0.03), Vector3(sx * (_hw + 0.04), s.belt + 0.04, mz), dark)
			_box(Vector3(0.1, 0.22, 0.06), Vector3(sx * (_hw + 0.11), s.belt + 0.15, mz), dark)
		else:
			_box(Vector3(0.1, 0.03, 0.03), Vector3(sx * (_hw + 0.02), s.belt + 0.04, mz), dark)
			_box(Vector3(0.1, 0.08, 0.05), Vector3(sx * (_hw + 0.07), s.belt + 0.08, mz), dark)
	# Black seals along the window line.
	var seal_end := s.rear_glass_base_z
	if not s.has_rear_side_window():
		seal_end = s.b_pillar_z + 0.13
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(0.03, 0.025, seal_end - s.windshield_base_z), Vector3(sx * (_hw - 0.06), s.belt, (seal_end + s.windshield_base_z) * 0.5), dark)


func _plate_text(at: Vector3, yaw: float) -> void:
	var l := Label3D.new()
	l.text = str(_model().get("plate", ""))
	l.font_size = 40
	l.outline_size = 0
	l.pixel_size = 0.0016
	l.modulate = Color(0.1, 0.12, 0.25)
	l.double_sided = false
	l.position = at
	l.rotation.y = yaw
	_root.add_child(l)


func _interior(dark: Material, trim: Material) -> void:
	var seat_mat: StandardMaterial3D
	match _style:
		"muscle": seat_mat = _textured("fabric_leather_02", Color(0.3, 0.12, 0.08), 2.5)
		"super": seat_mat = _textured("fabric_leather_02", Color(0.95, 0.85, 0.72), 2.5)
		_: seat_mat = _textured("poly_wool_herringbone", Color(0.32, 0.32, 0.36), 3.0)
	var dash := _textured("fabric_leather_02", Color(0.12, 0.12, 0.13), 2.0)
	_box(Vector3(s.width - 0.24, 0.12, 0.36), Vector3(0, s.belt + 0.02, s.windshield_base_z + 0.2), dash)
	var st := s.seat
	# Low cars: the seat back and headrest stay under the roof.
	var back_y := minf(st.y + 0.63, s.roof_y - 0.42)
	var rest_y := minf(st.y + 1.01, s.roof_y - 0.1)
	for x: float in [st.x, -st.x]:
		var back := _box(Vector3(0.46, 0.62, 0.1), Vector3(x, back_y, st.z + 0.35), seat_mat)
		back.rotation.x = deg_to_rad(-10.0)
		_box(Vector3(0.24, 0.13, 0.08), Vector3(x, rest_y, st.z + 0.41), seat_mat)
		_box(Vector3(0.46, 0.12, 0.46), Vector3(x, st.y + 0.32, st.z + 0.08), seat_mat)
	# Rear bench where there is room (under the roof, ahead of the rear glass).
	if _style in ["hatch", "sedan"]:
		_box(Vector3(s.width - 0.3, 0.45, 0.1), Vector3(0, minf(st.y + 0.6, s.roof_y - 0.3), minf(st.z + 1.4, s.roof_back_z - 0.05)), seat_mat)
	elif _style == "pickup":
		_box(Vector3(s.width - 0.3, 0.42, 0.1), Vector3(0, st.y + 0.55, s.c_pillar_z + 0.1), seat_mat)
	elif _style == "van":
		# Bulkhead between the cab and the cargo box.
		_box(Vector3(s.width - 0.12, s.roof_y - s.belt + 0.3, 0.04), Vector3(0, (s.belt + s.roof_y) * 0.5 - 0.1, s.c_pillar_z + 0.04), trim)
	# Steering column and wheel.
	var sw := s.steering_wheel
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


# --- paint jobs and model extras ----------------------------------------------

func _rental(color: Color) -> void:
	var orange := _mat(Color(0.95, 0.5, 0.12), 0.45)
	var green := _mat(Color(0.3, 0.68, 0.25), 0.45)
	var owner := _mat(color, 0.45)
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(0.012, 0.09, s.length * 0.78), Vector3(sx * (_hw + 0.003), 0.7, -0.05), orange)
		_box(Vector3(0.012, 0.2, 0.95), Vector3(sx * (_hw + 0.003), 0.48, _hl - 0.62), green)
		_box(Vector3(0.07, 0.015, s.roof_back_z - s.roof_front_z - 0.1),
			Vector3(sx * (_hw - 0.16), s.height + 0.002, (s.roof_back_z + s.roof_front_z) * 0.5), owner)
	var hood := _box(Vector3(0.28, 0.012, 1.0), Vector3(-0.3, 0.875, -1.3), green)
	hood.rotation.x = atan2(0.885 - 0.85, 0.6)


## Sedans: chrome window trim and a pinstripe in the owner's colour. The Royal J also
## gets a spotlight and an aerial.
func _sedan(color: Color, dark: Material) -> void:
	var chrome := _mat(Color(0.85, 0.86, 0.88), 0.12, 1.0)
	for sx: float in [-1.0, 1.0]:
		if not _police:
			_box(Vector3(0.012, 0.03, s.length * 0.82), Vector3(sx * (_hw + 0.004), s.belt - 0.12, 0.0), _mat(color, 0.4))
		_box(Vector3(0.015, 0.02, s.c_pillar_z - s.windshield_base_z), Vector3(sx * (_hw - 0.055), s.belt + 0.015, (s.c_pillar_z + s.windshield_base_z) * 0.5), chrome)
	# Boot lid line.
	_box(Vector3(s.width - 0.3, 0.012, 0.012), Vector3(0, s.tail_y + 0.002, s.rear_glass_base_z + 0.06), dark)
	if _vid == "royal_j":
		var spot := _cyl(0.07, 0.12, Vector3(-_hw - 0.02, s.belt + 0.12, s.windshield_base_z + 0.28), _mat(Color(0.75, 0.76, 0.78), 0.2, 0.9))
		spot.rotation.x = PI * 0.5
		_box(Vector3(0.01, 0.6, 0.01), Vector3(0.3, s.height + 0.3, s.roof_back_z - 0.1), dark)


## Panel van: roof rack, sliding-door track, split back doors, a rear step and a band in
## the owner's colour along the cargo box.
func _van(color: Color, dark: Material, trim: Material) -> void:
	var owner := _mat(color, 0.45)
	var plate := _textured("metal_plate", Color(0.55, 0.56, 0.58), 1.5, 0.8)
	var slide_front := s.b_pillar_z + 0.2
	for sx: float in [-1.0, 1.0]:
		var x := sx * (_hw + 0.004)
		if not _police:
			_box(Vector3(0.012, 0.22, _hl - s.c_pillar_z - 0.2), Vector3(x, s.belt + 0.35, (s.c_pillar_z + _hl) * 0.5), owner)
		# Sliding door outline and track.
		for z: float in [slide_front, slide_front + 1.25]:
			_box(Vector3(0.012, s.roof_y - s.clearance - 0.1, 0.012), Vector3(x, (s.roof_y + s.clearance) * 0.5, z), dark)
		_box(Vector3(0.03, 0.03, 1.6), Vector3(sx * (_hw + 0.012), s.belt + 0.02, slide_front + 0.9), trim)
		_box(Vector3(0.02, 0.025, 0.14), Vector3(sx * (_hw + 0.008), s.belt - 0.1, slide_front + 0.12), dark)
	# Back doors: split line and a handle.
	_box(Vector3(0.012, s.height - s.clearance - 0.2, 0.012), Vector3(0, (s.height + s.clearance) * 0.5, _hl + 0.003), dark)
	_box(Vector3(0.1, 0.025, 0.02), Vector3(0.08, s.belt, _hl + 0.01), dark)
	# Rear step in diamond plate.
	_box(Vector3(s.width - 0.5, 0.05, 0.22), Vector3(0, s.clearance + 0.04, _hl + 0.08), plate)
	# Roof rack.
	for k in 4:
		var z := s.c_pillar_z + 0.3 + k * ((_hl - s.c_pillar_z - 0.5) / 3.0)
		_box(Vector3(s.width - 0.2, 0.03, 0.04), Vector3(0, s.height + 0.07, z), trim)
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(0.04, 0.04, _hl - s.c_pillar_z - 0.2), Vector3(sx * (_hw - 0.12), s.height + 0.1, (s.c_pillar_z + _hl) * 0.5), trim)
		for z: float in [s.c_pillar_z + 0.2, _hl - 0.15]:
			_box(Vector3(0.04, 0.08, 0.04), Vector3(sx * (_hw - 0.12), s.height + 0.04, z), trim)


## Pickup: a hard bed cover, bed rails, running boards in diamond plate, a tow hitch,
## amber cab lights and a stripe in the owner's colour.
func _pickup(color: Color, dark: Material, trim: Material) -> void:
	var plate := _textured("metal_plate", Color(0.6, 0.6, 0.62), 1.5, 0.8)
	var cover := _mat(Color(0.06, 0.06, 0.07), 0.75)
	var bed0 := s.rear_glass_base_z + 0.08
	var bed_len := _hl - bed0 - 0.06
	_box(Vector3(s.width - 0.16, 0.025, bed_len), Vector3(0, s.belt + 0.01, bed0 + bed_len * 0.5), cover)
	for k in 5:
		_box(Vector3(s.width - 0.16, 0.012, 0.03), Vector3(0, s.belt + 0.028, bed0 + 0.2 + k * (bed_len - 0.4) / 4.0), dark)
	var board := (s.wheel_z - s.wheel_r) * 2.0 - 0.15
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(0.06, 0.05, bed_len), Vector3(sx * (_hw - 0.04), s.belt + 0.04, bed0 + bed_len * 0.5), trim)
		_box(Vector3(0.2, 0.04, board), Vector3(sx * (_hw + 0.08), s.clearance - 0.03, 0.0), plate)
		if not _police:
			_box(Vector3(0.012, 0.06, s.length * 0.8), Vector3(sx * (_hw + 0.003), s.belt - 0.2, 0.0), _mat(color, 0.4))
	# Tailgate line and the hitch.
	_box(Vector3(s.width - 0.2, 0.012, 0.012), Vector3(0, s.belt - 0.04, _hl + 0.003), dark)
	_box(Vector3(0.08, 0.08, 0.25), Vector3(0, s.clearance + 0.02, _hl + 0.1), dark)
	_cyl(0.035, 0.07, Vector3(0, s.clearance + 0.1, _hl + 0.2), _mat(Color(0.7, 0.7, 0.72), 0.3, 0.9))
	# Cab marker lights on the roof front.
	var amber := _mat(Color(1.0, 0.6, 0.1), 0.3)
	amber.emission_enabled = true
	amber.emission = Color(1.0, 0.55, 0.05)
	amber.emission_energy_multiplier = 0.4
	for k in 5:
		_box(Vector3(0.07, 0.03, 0.04), Vector3(-0.3 + k * 0.15, s.height + 0.005, s.roof_front_z + 0.12), amber)


## Muscle car: twin racing stripes in the owner's colour, hood scoop, ducktail spoiler
## and dual exhausts.
func _muscle(color: Color, dark: Material) -> void:
	var stripe := _mat(POLICE_DARK if _police else color.darkened(0.15), 0.35)
	var chrome := _mat(Color(0.85, 0.86, 0.88), 0.12, 1.0)
	var hood_len := s.windshield_base_z + _hl
	var hood_tilt := atan2(s.belt - s.hood_y, hood_len)
	for sx: float in [-0.17, 0.17]:
		var h := _box(Vector3(0.2, 0.012, hood_len - 0.15), Vector3(sx, (s.hood_y + s.belt) * 0.5 + 0.008, -_hl + hood_len * 0.5 + 0.05), stripe)
		h.rotation.x = hood_tilt
		_box(Vector3(0.2, 0.012, s.roof_back_z - s.roof_front_z), Vector3(sx, s.height + 0.004, (s.roof_back_z + s.roof_front_z) * 0.5), stripe)
		_box(Vector3(0.2, 0.012, _hl - s.rear_glass_base_z - 0.05), Vector3(sx, s.tail_y + 0.004, (s.rear_glass_base_z + _hl) * 0.5), stripe)
	# Hood scoop.
	var scoop_z := -_hl + hood_len * 0.55
	var scoop := _box(Vector3(0.5, 0.09, 0.6), Vector3(0, lerpf(s.hood_y, s.belt, 0.55) + 0.04, scoop_z), _mat(Color(0.06, 0.06, 0.07), 0.5))
	scoop.rotation.x = hood_tilt
	_box(Vector3(0.44, 0.05, 0.02), Vector3(0, lerpf(s.hood_y, s.belt, 0.3) + 0.06, scoop_z - 0.3), dark)
	# Ducktail spoiler.
	var lip := _box(Vector3(s.width - 0.2, 0.04, 0.16), Vector3(0, s.tail_y + 0.03, _hl - 0.1), _mat(_base_color(), 0.35))
	lip.rotation.x = -0.25
	# Dual exhausts each side.
	for sx: float in [-1.0, 1.0]:
		for k: float in [0.0, 1.0]:
			var p := _cyl(0.045, 0.16, Vector3(sx * (_hw - 0.3 - k * 0.12), s.clearance + 0.02, _hl + 0.02), chrome)
			p.rotation.x = PI * 0.5


## Supercar: a big rear wing, side intakes, engine cover slats, quad exhausts, and the
## owner's colour on the mirror caps and wing ends.
func _super(color: Color, dark: Material) -> void:
	var owner := _mat(color, 0.35)
	var carbon := _mat(Color(0.05, 0.05, 0.06), 0.3, 0.4)
	for sx: float in [-1.0, 1.0]:
		# Side intake behind the door.
		var poly := PackedVector2Array([Vector2(s.b_pillar_z + 0.2, s.clearance + 0.15), Vector2(s.wheel_z - s.wheel_r - 0.1, s.clearance + 0.15),
			Vector2(s.wheel_z - s.wheel_r - 0.1, s.belt - 0.04), Vector2(s.b_pillar_z + 0.45, s.belt - 0.04)])
		_add(_side_prism(poly, sx * (_hw - 0.01), 0.04), carbon)
		_box(Vector3(0.1, 0.085, 0.06), Vector3(sx * (_hw + 0.07), s.belt + 0.09, s.windshield_base_z + 0.25), owner)
		# Wing uprights and end plates.
		_box(Vector3(0.04, 0.28, 0.1), Vector3(sx * (_hw - 0.35), s.tail_y + 0.12, _hl - 0.25), carbon)
		_box(Vector3(0.025, 0.16, 0.36), Vector3(sx * (_hw - 0.12), s.tail_y + 0.3, _hl - 0.22), owner)
	var wing := _box(Vector3(s.width - 0.22, 0.03, 0.34), Vector3(0, s.tail_y + 0.28, _hl - 0.22), carbon)
	wing.rotation.x = -0.12
	# Engine cover slats across the rear glass.
	for k in 6:
		var f := 0.35 + k * 0.1
		_box(Vector3(s.width - 0.6, 0.012, 0.025), Vector3(0, lerpf(s.roof_y, s.belt, f) + 0.03, lerpf(s.roof_back_z, s.rear_glass_base_z, f)), dark)
	# Quad exhausts in the diffuser.
	var pipe := _mat(Color(0.55, 0.55, 0.58), 0.2, 1.0)
	for x: float in [-0.18, -0.06, 0.06, 0.18]:
		var p := _cyl(0.04, 0.14, Vector3(x, s.clearance + 0.12, _hl + 0.02), pipe)
		p.rotation.x = PI * 0.5


func _police_kit() -> void:
	var dark := _mat(POLICE_DARK, 0.4)
	# Light bar on the roof: dark base, red on the left, blue on the right.
	var bz := s.roof_front_z + 0.4
	var top := s.height
	_box(Vector3(1.0, 0.06, 0.24), Vector3(0, top + 0.03, bz), dark)
	_bar_red = _mat(Color(0.75, 0.05, 0.05), 0.2)
	_bar_red.emission_enabled = true
	_bar_red.emission = Color(1, 0.05, 0.05)
	_bar_red.emission_energy_multiplier = 0.0
	_bar_blue = _mat(Color(0.05, 0.15, 0.8), 0.2)
	_bar_blue.emission_enabled = true
	_bar_blue.emission = Color(0.1, 0.3, 1)
	_bar_blue.emission_energy_multiplier = 0.0
	_box(Vector3(0.42, 0.09, 0.2), Vector3(-0.24, top + 0.1, bz), _bar_red)
	_box(Vector3(0.42, 0.09, 0.2), Vector3(0.24, top + 0.1, bz), _bar_blue)
	_box(Vector3(0.06, 0.09, 0.2), Vector3(0, top + 0.1, bz), _mat(Color(0.85, 0.85, 0.85), 0.3))
	# Push bar on the front.
	var dy := s.clearance - CarShape.CLEARANCE
	var nose := -_hl - 0.1
	for sx: float in [-0.42, 0.42]:
		_box(Vector3(0.05, 0.4, 0.05), Vector3(sx, 0.56 + dy, nose), dark)
	_box(Vector3(0.95, 0.05, 0.05), Vector3(0, 0.72 + dy, nose), dark)
	_box(Vector3(0.95, 0.05, 0.05), Vector3(0, 0.46 + dy, nose), dark)
	_box(Vector3(0.05, 0.05, 0.12), Vector3(-0.42, 0.46 + dy, nose + 0.06), dark)
	_box(Vector3(0.05, 0.05, 0.12), Vector3(0.42, 0.46 + dy, nose + 0.06), dark)
	# POLICE on both front doors.
	for sx: float in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = "POLICE"
		l.font_size = 72
		l.outline_size = 0
		l.pixel_size = 0.0028
		l.modulate = Color(0.08, 0.1, 0.22)
		l.double_sided = false
		l.position = Vector3(sx * (_hw + 0.012), 0.7 + dy, (s.windshield_base_z + s.b_pillar_z) * 0.5 + 0.15)
		l.rotation.y = sx * PI * 0.5
		_root.add_child(l)


# --- materials and textures ---------------------------------------------------

## Body paint uses each vertex's colour (body, or black panels on the police car), with a
## clear coat and a faint orange-peel ripple.
func _paint() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.35 if _police else float(_model().get("rough", 0.35))
	m.metallic = 0.15 if _police else float(_model().get("metal", 0.15))
	m.clearcoat_enabled = true
	m.clearcoat = 0.6
	m.clearcoat_roughness = 0.15
	m.normal_enabled = true
	m.normal_texture = _peel()
	m.normal_scale = 0.12
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(3, 3, 3)
	return m


static func _peel() -> Texture2D:
	if _tex.has("peel"):
		return _tex["peel"]
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = 0.08
	var img := n.get_seamless_image(128, 128)
	img.convert(Image.FORMAT_RGBA8)
	img.bump_map_to_normal_map(1.0)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex["peel"] = t
	return t


## Tyres: rubber with a tread pattern drawn here (grooves around, chevrons across).
func _tyre_mat() -> StandardMaterial3D:
	if _mats.has("tyre"):
		return _mats["tyre"]
	if not _tex.has("tread"):
		var w := 256
		var h := 64
		var bump := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var alb := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			var v := float(y) / h
			var across := absf(v - 0.5)
			var on_tread := across < 0.3
			for x in w:
				var groove := false
				if on_tread:
					groove = across < 0.02 or absf(across - 0.17) < 0.015 or fmod(float(x) / w * 48.0 + across * 3.0, 1.0) < 0.14
				var hgt := 0.7
				if on_tread:
					hgt = 0.25 if groove else 1.0
				bump.set_pixel(x, y, Color(hgt, hgt, hgt))
				var a := 0.45 if groove else 1.0
				alb.set_pixel(x, y, Color(a, a, a))
		bump.bump_map_to_normal_map(4.0)
		bump.generate_mipmaps()
		alb.generate_mipmaps()
		_tex["tread"] = ImageTexture.create_from_image(bump)
		_tex["tread_albedo"] = ImageTexture.create_from_image(alb)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.07, 0.07, 0.075)
	m.albedo_texture = _tex["tread_albedo"]
	m.roughness = 0.92
	m.normal_enabled = true
	m.normal_texture = _tex["tread"]
	_mats["tyre"] = m
	return m


## Grille: slats (trucks, sedans) or honeycomb mesh (muscle, super), drawn here.
func _grille_mat() -> StandardMaterial3D:
	var honey := _style in ["muscle", "super"]
	var key := "grille/%s" % honey
	if _mats.has(key):
		return _mats[key]
	if not _tex.has(key):
		var img := Image.create(128, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 128:
				var hole := false
				if honey:
					var shift := 4.0 if floori(y / 8.0) % 2 == 1 else 0.0
					var cx := fmod(float(x) + shift, 8.0) - 4.0
					var cy := fmod(float(y), 8.0) - 4.0
					hole = absf(cx) + absf(cy) * 0.8 < 2.6
				else:
					hole = y % 10 > 2 and x > 2 and x < 125
				img.set_pixel(x, y, Color(0.02, 0.02, 0.025) if hole else Color(0.22, 0.22, 0.24))
		img.generate_mipmaps()
		_tex[key] = ImageTexture.create_from_image(img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex[key]
	m.roughness = 0.5
	m.metallic = 0.5
	_mats[key] = m
	return m


## A Poly Haven texture set (diff, nor_gl, rough) mapped triplanar and tinted.
func _textured(set_name: String, tint: Color, tile: float, metal := 0.0) -> StandardMaterial3D:
	var key := "tex/%s/%s/%s" % [set_name, tint, tile]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.metallic = metal
	var dir := "res://assets/textures/%s/" % set_name
	if ResourceLoader.exists(dir + "diff.jpg"):
		m.albedo_texture = load(dir + "diff.jpg")
		m.normal_enabled = true
		m.normal_texture = load(dir + "nor_gl.jpg")
		m.roughness_texture = load(dir + "rough.jpg")
		m.roughness = 1.0
	else:
		m.roughness = 0.8
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(tile, tile, tile)
	_mats[key] = m
	return m


# --- mesh building ------------------------------------------------------------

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
	for sl: Array in slices:
		var z: float = sl[0]
		var hw: float = sl[1]
		var yc := (float(sl[2]) + float(sl[3])) * 0.5
		var hh := (float(sl[3]) - float(sl[2])) * 0.5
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
