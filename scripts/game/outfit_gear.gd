class_name OutfitGear
extends RefCounted
## Cop and robber looks, built from simple meshes on top of the painted-on clothes.
##
## Each piece is placed in the body's rest pose (model space: +Y up, the face looks
## along +Z, the head spans y 1.60..1.81) and pinned to a bone, so it moves with the
## animation. The cop gets a light blue shirt, navy trousers, a black vest with pouches and
## a badge, a cap and a headset; the robber gets a hoodie in the player's colour with
## the hood down, a beanie, a face mask and a duffel bag slung across the body. Both wear dark shoes.

const COP_SHIRT := Color(0.42, 0.55, 0.74)
const COP_PANTS := Color(0.1, 0.12, 0.2)
const COP_SHOES := Color(0.06, 0.06, 0.07)
const COP_VEST := Color(0.1, 0.1, 0.11)
const COP_NAVY := Color(0.09, 0.12, 0.24)
const GOLD := Color(0.85, 0.68, 0.25)
const ROBBER_PANTS := Color(0.15, 0.15, 0.17)
const ROBBER_SHOES := Color(0.2, 0.2, 0.22)
const ROBBER_BEANIE := Color(0.1, 0.1, 0.11)
const ROBBER_MASK := Color(0.05, 0.05, 0.06)
const ROBBER_BAG := Color(0.13, 0.2, 0.42)
const ROBBER_BAG_TRIM := Color(0.06, 0.06, 0.07)


## Shirt, trousers and shoe colours for the painted-on clothes.
static func clothes(outfit: String, color: Color) -> Dictionary:
	if outfit == "cop":
		return {top = COP_SHIRT, pants = COP_PANTS, shoes = COP_SHOES}
	return {top = color.darkened(0.3), pants = ROBBER_PANTS, shoes = ROBBER_SHOES}


## True if the outfit covers the hair (the hair mesh pokes through hats).
static func covers_hair(outfit: String) -> bool:
	return outfit == "cop" or outfit == "robber"


static func dress(skeleton: Skeleton3D, outfit: String, color: Color) -> void:
	var g := OutfitGear.new()
	g._skel = skeleton
	if outfit == "cop":
		g._cop()
	else:
		g._robber(color)


var _skel: Skeleton3D
var _bones := {}
var _mats := {}


func _cop() -> void:
	# Vest: chest plate over the shirt, with pouches and a badge on the front.
	# An oval tube round the torso, wider at the chest, split over two spine bones so
	# it bends with the body.
	var vest := _mat(COP_VEST, 0.8)
	_cyl("spine_03", 0.21, 0.2, 0.17, Vector3(0, 1.36, -0.025), Vector3(1, 1, 0.88), vest)
	_cyl("spine_02", 0.2, 0.19, 0.16, Vector3(0, 1.2, -0.02), Vector3(1, 1, 0.8), vest)
	for x: float in [-0.1, 0.0, 0.1]:
		_box("spine_02", Vector3(0.08, 0.09, 0.04), Vector3(x, 1.19, 0.14), vest)
	_box("spine_03", Vector3(0.045, 0.055, 0.012), Vector3(0.09, 1.38, 0.16), _mat(GOLD, 0.35, 0.8))
	# Name strip across the back.
	_box("spine_03", Vector3(0.26, 0.06, 0.01), Vector3(0, 1.38, -0.21), _mat(Color(0.8, 0.8, 0.78), 0.7))
	# Cap: crown and a peak that tilts down a little.
	var navy := _mat(COP_NAVY, 0.85)
	_dome("Head", 0.118, 0.105, Vector3(0, 1.74, 0.0), Vector3(1, 1, 1.08), navy)
	_cyl("Head", 0.12, 0.122, 0.03, Vector3(0, 1.75, 0.0), Vector3(1, 1, 1.08), navy)
	var peak := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(12.0)), Vector3(0, 1.748, 0.15))
	_add("Head", _box_mesh(Vector3(0.17, 0.012, 0.1)), peak, navy)
	_box("Head", Vector3(0.03, 0.03, 0.006), Vector3(0, 1.79, 0.126), _mat(GOLD, 0.35, 0.8))
	# Headset: ear cups and a mic boom on the left side.
	var black := _mat(Color(0.05, 0.05, 0.05), 0.5)
	for x: float in [-0.1, 0.1]:
		var cup := Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(x, 1.695, -0.01))
		_add("Head", _cyl_mesh(0.032, 0.032, 0.03), cup, black)
	var boom_from := Vector3(0.105, 1.68, 0.01)
	var boom_to := Vector3(0.045, 1.635, 0.11)
	var dir := (boom_to - boom_from)
	var boom := Transform3D(Basis.looking_at(dir, Vector3.UP), (boom_from + boom_to) * 0.5)
	_add("Head", _box_mesh(Vector3(0.008, 0.008, dir.length())), boom, black)
	_add("Head", SphereMesh.new(), Transform3D(Basis().scaled(Vector3.ONE * 0.018), boom_to), black)


func _robber(color: Color) -> void:
	# Hood down: a soft roll of cloth behind the neck, in the hoodie's colour.
	var hood := _mat(color.darkened(0.38), 0.95)
	_add("spine_03", SphereMesh.new(), Transform3D(Basis().scaled(Vector3(0.3, 0.13, 0.16)), Vector3(0, 1.5, -0.1)), hood)
	# Beanie with a folded cuff.
	var knit := _mat(ROBBER_BEANIE, 0.95)
	_dome("Head", 0.115, 0.115, Vector3(0, 1.735, -0.005), Vector3(1, 1, 1.08), knit)
	_cyl("Head", 0.118, 0.12, 0.045, Vector3(0, 1.745, -0.005), Vector3(1, 1, 1.08), knit)
	# Face mask over the nose, mouth and chin.
	var mask := _mat(ROBBER_MASK, 0.9)
	_cyl("Head", 0.094, 0.1, 0.085, Vector3(0, 1.638, 0.012), Vector3(1, 1, 1.12), mask)
	_duffel()


## A duffel bag slung across the body (as in the reference clips): it lies sideways
## low on the back at the right hip, the strap runs from it up over the left shoulder
## and down across the chest. It stays below the over-the-shoulder camera's view.
## (Model space: the face looks along +Z, so the right side is -X.)
func _duffel() -> void:
	var bag := _mat(ROBBER_BAG, 0.8)
	var trim := _mat(ROBBER_BAG_TRIM, 0.7)
	var hip := "pelvis" if _skel.find_bone("pelvis") >= 0 else "spine_01"
	# Body: a cylinder on its side, tilted a little (the left end rides higher).
	var tilt := Basis(Vector3.BACK, deg_to_rad(-90.0 + 12.0))
	var centre := Vector3(-0.1, 0.98, -0.21)
	_add(hip, _cyl_mesh(0.12, 0.12, 0.46), Transform3D(tilt.scaled(Vector3(1.0, 1.0, 0.85)), centre), bag)
	# End caps and two trim bands.
	var axis := tilt * Vector3.UP
	for e: float in [-0.235, 0.235]:
		_add(hip, _cyl_mesh(0.105, 0.105, 0.02), Transform3D(tilt.scaled(Vector3(1.0, 1.0, 0.85)), centre + axis * e), trim)
	for b: float in [-0.11, 0.11]:
		_add(hip, _cyl_mesh(0.123, 0.123, 0.025), Transform3D(tilt.scaled(Vector3(1.0, 1.0, 0.85)), centre + axis * b), trim)
	# Strap: from the bag's left end up the back, over the left shoulder, down the chest
	# to the right hip.
	var strap := _mat(Color(0.07, 0.07, 0.08), 0.8)
	var left_end := centre + axis * 0.2 + Vector3(0, 0.08, 0.0)
	var pts := [left_end, Vector3(0.12, 1.3, -0.155), Vector3(0.13, 1.48, -0.1), Vector3(0.12, 1.53, 0.02),
		Vector3(0.07, 1.4, 0.15), Vector3(-0.08, 1.18, 0.16), Vector3(-0.17, 1.02, 0.06), centre + axis * -0.2 + Vector3(0, 0.06, 0.05)]
	for i in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]
		var b: Vector3 = pts[i]
		var bone := hip if a.y < 1.12 and b.y < 1.12 else "spine_02"
		var d := b - a
		var t := Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.BACK), (a + b) * 0.5)
		_add(bone, _box_mesh(Vector3(0.045, 0.012, d.length() + 0.02)), t, strap)


# --- building blocks ---------------------------------------------------------

func _attachment(bone: String) -> BoneAttachment3D:
	if _bones.has(bone):
		return _bones[bone]
	var at := BoneAttachment3D.new()
	at.name = "Gear_" + bone
	at.bone_name = bone
	_skel.add_child(at)
	_bones[bone] = at
	return at


## Adds a mesh placed at `rest` (model space, rest pose) that follows `bone`.
func _add(bone: String, mesh: Mesh, rest: Transform3D, mat: Material) -> MeshInstance3D:
	var at := _attachment(bone)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = _skel.get_bone_global_rest(_skel.find_bone(bone)).affine_inverse() * rest
	at.add_child(mi)
	return mi


func _box(bone: String, size: Vector3, at: Vector3, mat: Material) -> void:
	_add(bone, _box_mesh(size), Transform3D(Basis.IDENTITY, at), mat)


func _cyl(bone: String, top: float, bottom: float, height: float, at: Vector3, scale: Vector3, mat: Material) -> void:
	_add(bone, _cyl_mesh(top, bottom, height), Transform3D(Basis().scaled(scale), at), mat)


## Half sphere sitting on `at` (its flat side down).
func _dome(bone: String, radius: float, height: float, at: Vector3, scale: Vector3, mat: Material) -> void:
	var s := SphereMesh.new()
	s.is_hemisphere = true
	s.radius = radius
	s.height = height
	s.radial_segments = 24
	s.rings = 8
	_add(bone, s, Transform3D(Basis().scaled(scale), at), mat)


func _box_mesh(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _cyl_mesh(top: float, bottom: float, height: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = 24
	c.rings = 1
	return c


func _mat(color: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var key := "%s/%s/%s" % [color, rough, metal]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	_mats[key] = m
	return m
