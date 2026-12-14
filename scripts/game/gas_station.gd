extends WorldKit
## The duel map: one city block with a gas station in the middle, a two-lane road all
## the way round, and a small stadium around the outside as the boundary.
##
## Layout (metres, +X east, -Z north; the shop is north of the pumps):
##   lot (asphalt)          -36..36
##   inner sidewalk          36..38.5
##   road, 2 lanes           38.5..45.5   (centre line at 42; concrete medians mid-block)
##   outer sidewalk          45.5..48
##   stadium wall            48.5         (stands rise behind it)
## Shop x -10..10, z -22..-8: front room with glass windows (shoot them out, jump through
## the low sill; cars break them but the sill stops cars), back rooms (storage, office,
## restrooms) and a back door. Canopy with 4 unbreakable pumps in front.
## Hedges (long, boxy, in planters and on medians) are solid: they block you, bullets and
## cars; climb on a car to shoot over them. Bushes (round, spiky mounds, three sizes) are
## the only plants you can walk into: they hide you and your nameplate, bullets pass
## through, and on your own screen the bush you're in turns almost see-through so you can see out.

const ASPHALT := "lot"          # textured surfaces (see Surfaces)
const ROAD := "road"
const WALK := "sidewalk"
const CONCRETE := "concrete"
const SHOP_WALL := "stucco"
const TRIM := Color(0.75, 0.2, 0.15)
const METAL := Color(0.45, 0.47, 0.5)
const LEAF := Color(0.2, 0.42, 0.17)
const HEDGE := Color(0.17, 0.33, 0.14)
## Bush sizes 0..5, [radius, height] in metres. Smallest: a crouching player is hidden
## except maybe the top of the head. Largest: hides a whole rental car, and you can get
## out and stand in it unseen. The rest are evenly spaced in between.
const BUSH_SIZES := [[1.0, 1.35], [1.52, 1.62], [2.04, 1.89], [2.56, 2.16], [3.08, 2.43], [3.6, 2.7]]
const BUSH_FADE_S := 0.12
const BUSH_INSIDE_ALPHA := 0.1   # the bush you're in stays faintly visible
const BUSH_EDGE := 0.9            # inside = within this fraction of the radius (the mound's visible edge)

var _bushes: Array[AABB] = []
var _glass: Array = []               # id -> StaticBody3D (null once broken)
var _glass_defs: Array = []          # id -> [corner a, corner b], to rebuild each round
var _glass_mat: StandardMaterial3D
var _bush_meshes: Array[MeshInstance3D] = []
var _bush_round: Array = []          # [centre, radius, height] per bush
var _bush_fade: Array[float] = []    # opacity: 1 = drawn, BUSH_INSIDE_ALPHA = you're in it (local screen only)
var _bush_hidden: Array[bool] = []
var _bush_faded: Array = []          # per bush: its see-through material, made when first needed


func _ready() -> void:
	name = "World"
	nav_floor_size = 100.0          # inside the stadium wall
	_environment()
	_ground()
	_roads()
	_stadium()
	_shop()
	_canopy()
	_lot_props()
	_street_props()
	var corners := [Vector3(-28, 0.1, 28), Vector3(28, 0.1, -28), Vector3(28, 0.1, 28), Vector3(-28, 0.1, -28)]
	for c in corners:
		var d: Vector3 = -c
		spawns.append(Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.z)), c))


# ---------------------------------------------------------------- hooks

func hides_nameplate(eye: Vector3, target: Vector3) -> bool:
	return bushes_hide(_bushes, eye, target)


## Local player inside a bush: that bush turns almost see-through on this screen only,
## so the over-the-shoulder camera can see out. Everyone else still sees it solid.
func update_local_view(head: Vector3) -> void:
	var dt := get_process_delta_time()
	for i in _bush_round.size():
		var c: Vector3 = _bush_round[i][0]
		var r: float = _bush_round[i][1]
		var h: float = _bush_round[i][2]
		var flat := Vector2(head.x - c.x, head.z - c.z).length()
		# One edge both ways: see-through while you're in it, solid the moment you leave.
		_bush_hidden[i] = flat < r * BUSH_EDGE and head.y < c.y + h
		var goal := BUSH_INSIDE_ALPHA if _bush_hidden[i] else 1.0
		if _bush_fade[i] == goal:
			continue
		_bush_fade[i] = move_toward(_bush_fade[i], goal, dt / BUSH_FADE_S * (1.0 - BUSH_INSIDE_ALPHA))
		var m := _bush_meshes[i]
		if _bush_fade[i] >= 1.0:
			m.material_override = BushMesh.material()
		else:
			if _bush_faded[i] == null:
				_bush_faded[i] = BushMesh.faded_material()
			var fm: StandardMaterial3D = _bush_faded[i]
			fm.albedo_color.a = _bush_fade[i]
			m.material_override = fm


func on_glass_hit(collider: Object) -> bool:
	if collider == null or not (collider as Object).has_meta("glass_id"):
		return false
	var id := int(collider.get_meta("glass_id"))
	if Net.is_host():
		_break.rpc(id)
	else:
		_req_break.rpc_id(1, id)
	return true


@rpc("any_peer", "reliable")
func _req_break(id: int) -> void:
	if multiplayer.is_server():
		_break.rpc(id)


@rpc("authority", "call_local", "reliable")
func _break(id: int) -> void:
	if id < 0 or id >= _glass.size() or _glass[id] == null:
		return
	var body: StaticBody3D = _glass[id]
	_glass[id] = null
	var at := body.global_position
	var size: Vector3 = body.get_meta("size")
	if OS.get_cmdline_user_args().size() > 0:
		print("World: glass %d broken" % id)
	body.queue_free()
	_shards(at, size)


func _shards(at: Vector3, size: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.12, 0.12, 0.01)
	for i in 18:
		var m := MeshInstance3D.new()
		m.mesh = mesh
		m.material_override = _glass_mat
		add_child(m)
		m.global_position = at + Vector3(rng.randf_range(-0.5, 0.5) * size.x, rng.randf_range(-0.5, 0.5) * size.y, rng.randf_range(-0.5, 0.5) * size.z)
		m.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)
		var tw := m.create_tween()
		tw.tween_property(m, "global_position:y", 0.02, rng.randf_range(0.3, 0.6)).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.tween_interval(3.0)
		tw.tween_callback(m.queue_free)


# ---------------------------------------------------------------- building blocks

## `look` is a Color or a Surfaces name ("lot", "stucco", ...).
func _visual(center: Vector3, size: Vector3, look: Variant) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = _look(look)
	m.position = center
	add_child(m)
	return m


## A wall piece from (x0, y0, z0) to (x1, y1, z1) corners.
func _block(a: Vector3, b: Vector3, color: Variant) -> StaticBody3D:
	var lo := Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z))
	var hi := Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z))
	return _box((lo + hi) * 0.5, hi - lo, color)


func _glass_pane(a: Vector3, b: Vector3) -> void:
	if _glass_mat == null:
		_glass_mat = StandardMaterial3D.new()
		_glass_mat.albedo_color = Color(0.65, 0.8, 0.9, 0.28)
		_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass_mat.metallic = 0.6
		_glass_mat.roughness = 0.05
	_glass_defs.append([a, b])
	_glass.append(null)
	_make_glass(_glass.size() - 1)


func _make_glass(id: int) -> void:
	var a: Vector3 = _glass_defs[id][0]
	var b: Vector3 = _glass_defs[id][1]
	var body := _block(a, b, Color.WHITE)
	(body.get_child(1) as MeshInstance3D).material_override = _glass_mat
	body.set_meta("glass_id", id)
	body.set_meta("size", (b - a).abs())
	_glass[id] = body


## New round: put the windows back.
func reset_round() -> void:
	for id in _glass.size():
		if _glass[id] == null:
			_make_glass(id)


## A bush you can walk into (no collision; bullets pass through).
func _bush(center: Vector3, size: int, turn := 0.0) -> void:
	var rh: Array = BUSH_SIZES[size]
	var r := float(rh[0])
	var h := float(rh[1])
	var m := MeshInstance3D.new()
	m.mesh = BushMesh.get_mesh(r, h)
	m.material_override = BushMesh.material()
	m.position = center
	m.rotation.y = turn
	add_child(m)
	_bush_meshes.append(m)
	_bush_round.append([center, r, h])
	_bush_fade.append(1.0)
	_bush_hidden.append(false)
	_bush_faded.append(null)
	# For hiding nameplates: the dense part of the mound, as a box.
	var k := r * 0.75
	_bushes.append(AABB(center - Vector3(k, 0, k), Vector3(k * 2.0, h * 0.85, k * 2.0)))


## A hedge: solid leafy box. Blocks movement, cars and bullets.
func _hedge(center: Vector3, size: Vector3) -> void:
	var body := _box(center + Vector3(0, size.y * 0.5, 0), size, HEDGE)
	var mesh := body.get_child(1) as MeshInstance3D
	(mesh.material_override as StandardMaterial3D).roughness = 1.0
	# Softer, slightly lighter top so it reads as foliage rather than a wall.
	var top := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x - 0.12, 0.14, size.z - 0.12)
	top.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = HEDGE.lightened(0.18)
	mat.roughness = 1.0
	top.material_override = mat
	top.position = Vector3(0, size.y * 0.5 + 0.07, 0)
	body.add_child(top)


func _palm(at: Vector3) -> void:
	var trunk := StaticBody3D.new()
	trunk.position = at + Vector3(0, 3.5, 0)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.25
	cyl.height = 7.0
	cs.shape = cyl
	trunk.add_child(cs)
	var tm := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.16
	cm.bottom_radius = 0.28
	cm.height = 7.0
	tm.mesh = cm
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.45, 0.35, 0.24)
	tm.material_override = bark
	trunk.add_child(tm)
	add_child(trunk)
	var frond := StandardMaterial3D.new()
	frond.albedo_color = Color(0.25, 0.5, 0.2)
	frond.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in 7:
		var f := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.7, 0.05, 3.2)
		f.mesh = bm
		f.material_override = frond
		f.position = at + Vector3(0, 7.0, 0)
		f.rotation = Vector3(0.45, TAU * i / 7.0, 0)
		f.translate_object_local(Vector3(0, 0, -1.4))
		add_child(f)


func _light_pole(at: Vector3, arm_dir: Vector3) -> void:
	_box(at + Vector3(0, 3.75, 0), Vector3(0.22, 7.5, 0.22), METAL)
	_visual(at + Vector3(0, 7.4, 0) + arm_dir * 0.9, Vector3(0.12, 0.12, 0.12) + arm_dir.abs() * 1.8, METAL)
	var lamp := _visual(at + Vector3(0, 7.3, 0) + arm_dir * 1.7, Vector3(0.5, 0.15, 0.5), Color(1, 0.95, 0.8))
	var lm := lamp.material_override as StandardMaterial3D
	lm.emission_enabled = true
	lm.emission = Color(1, 0.9, 0.7)


func _guard_rail(a: Vector3, b: Vector3) -> void:
	var d := b - a
	var center := (a + b) * 0.5
	var along_x := absf(d.x) > absf(d.z)
	var size := Vector3(absf(d.x), 0.35, 0.12) if along_x else Vector3(0.12, 0.35, absf(d.z))
	_box(center + Vector3(0, 0.6, 0), size, Color(0.72, 0.74, 0.76))
	var n := int(d.length() / 2.0)
	for i in n + 1:
		var p := a.lerp(b, float(i) / maxf(1, n))
		_box(p + Vector3(0, 0.38, 0), Vector3(0.12, 0.76, 0.12), METAL)


# ---------------------------------------------------------------- the map

func _ground() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	body.add_child(shape)
	add_child(body)
	_visual(Vector3(0, -0.05, 0), Vector3(140, 0.1, 140), WALK)
	_visual(Vector3(0, 0.005, 0), Vector3(72, 0.01, 72), ASPHALT)
	# Parking bays on the lot: white lines
	for x in [-30, -26, -22, 22, 26, 30]:
		_visual(Vector3(x, 0.012, -27), Vector3(0.12, 0.01, 5), Color(0.9, 0.9, 0.85))
	# Pump lane arrows / stop bars
	_visual(Vector3(0, 0.012, 17), Vector3(26, 0.01, 0.3), Color(0.9, 0.9, 0.85))


func _roads() -> void:
	# Ring road: four straight pieces overlapping at the corners.
	for s in [-1, 1]:
		_visual(Vector3(0, 0.008, s * 42.0), Vector3(91, 0.01, 7), ROAD)
		_visual(Vector3(s * 42.0, 0.008, 0), Vector3(7, 0.01, 91), ROAD)
	var white := Color(0.9, 0.9, 0.88)
	var yellow := Color(0.9, 0.75, 0.2)
	for s in [-1, 1]:
		for edge in [38.7, 45.3]:
			_visual(Vector3(0, 0.014, s * edge), Vector3(84, 0.01, 0.12), white)
			_visual(Vector3(s * edge, 0.014, 0), Vector3(0.12, 0.01, 84), white)
		# Dashed centre line (3 m dash, 9 m gap)
		for i in range(-3, 4):
			var c := i * 12.0
			if absf(c) < 13.0:
				continue      # median there
			_visual(Vector3(c, 0.016, s * 42.0), Vector3(3, 0.01, 0.14), yellow)
			_visual(Vector3(s * 42.0, 0.016, c), Vector3(0.14, 0.01, 3), yellow)
		# Raised concrete medians mid-block (cars can't cross them)
		_block(Vector3(-12, 0, s * 42.0 - 0.5), Vector3(12, 0.35, s * 42.0 + 0.5), CONCRETE)
		_block(Vector3(s * 42.0 - 0.5, 0, -12), Vector3(s * 42.0 + 0.5, 0.35, 12), CONCRETE)
		_hedge(Vector3(-6, 0.35, s * 42.0), Vector3(3.5, 1.1, 0.9))
		_hedge(Vector3(s * 42.0, 0.35, 6), Vector3(0.9, 1.1, 3.5))


func _stadium() -> void:
	var wall := "stadium"
	var seat_a := Color(0.28, 0.33, 0.42)
	var seat_b := Color(0.46, 0.3, 0.26)
	for s in [-1, 1]:
		_box(Vector3(0, 2.5, s * 49.0), Vector3(99, 5, 1), wall)
		_box(Vector3(s * 49.0, 2.5, 0), Vector3(1, 5, 99), wall)
		# Stands rising behind the wall (scenery)
		for t in 8:
			var d := 50.5 + t * 1.6
			var h := 5.0 + t * 0.9
			var col := seat_a if t % 2 == 0 else seat_b
			_visual(Vector3(0, h * 0.5, s * d), Vector3(2.0 * d, h, 1.6), col)
			_visual(Vector3(s * d, h * 0.5, 0), Vector3(1.6, h, 2.0 * d), col)
	# Floodlight towers in the corners
	for x in [-1, 1]:
		for z in [-1, 1]:
			var base := Vector3(x * 52.0, 0, z * 52.0)
			_visual(base + Vector3(0, 11, 0), Vector3(0.8, 22, 0.8), METAL)
			var head := _visual(base + Vector3(0, 22.5, 0), Vector3(3.5, 1.6, 0.6), Color(1, 1, 0.92))
			(head.material_override as StandardMaterial3D).emission_enabled = true
			(head.material_override as StandardMaterial3D).emission = Color(1, 1, 0.9)


func _shop() -> void:
	var H := 4.2
	var t := 0.3
	# Front (south) wall z = -8: pillars, two windows each side of the door.
	var z := -8.0
	_block(Vector3(-10, 0, z - t), Vector3(-9, H, z), SHOP_WALL)
	_block(Vector3(-2, 0, z - t), Vector3(-1.5, H, z), SHOP_WALL)
	_block(Vector3(1.5, 0, z - t), Vector3(2, H, z), SHOP_WALL)
	_block(Vector3(9, 0, z - t), Vector3(10, H, z), SHOP_WALL)
	_block(Vector3(-1.5, 2.6, z - t), Vector3(1.5, H, z), SHOP_WALL)          # over the door
	for span in [[-9.0, -5.5], [-5.5, -2.0], [2.0, 5.5], [5.5, 9.0]]:
		var x0: float = span[0]
		var x1: float = span[1]
		_block(Vector3(x0, 0, z - t), Vector3(x1, 0.45, z), SHOP_WALL)       # low sill: jump over
		_glass_pane(Vector3(x0, 0.45, z - 0.08), Vector3(x1, 2.6, z + 0.04))   # a hair proud of the sill so cars touch it
		_block(Vector3(x0, 2.6, z - t), Vector3(x1, H, z), SHOP_WALL)
	_visual(Vector3(0, H - 0.4, z + 0.05), Vector3(20.4, 0.8, 0.1), TRIM)      # sign band
	# Back wall z = -22 with the back door (x -7.5..-6)
	_block(Vector3(-10, 0, -22), Vector3(-7.5, H, -22 + t), SHOP_WALL)
	_block(Vector3(-6, 0, -22), Vector3(10, H, -22 + t), SHOP_WALL)
	_block(Vector3(-7.5, 2.4, -22), Vector3(-6, H, -22 + t), SHOP_WALL)
	# Side walls
	_block(Vector3(-10, 0, -22), Vector3(-10 + t, H, -8), SHOP_WALL)
	_block(Vector3(10 - t, 0, -22), Vector3(10, H, -8), SHOP_WALL)
	# Roof
	_block(Vector3(-10.2, H, -22.2), Vector3(10.2, H + 0.3, -7.8), Color(0.5, 0.5, 0.5))
	# Divider between the shop floor and the back rooms (z = -15), two doorways
	_block(Vector3(-10, 0, -15 - t * 0.5), Vector3(-7.5, H, -15 + t * 0.5), SHOP_WALL)
	_block(Vector3(-6.3, 0, -15 - t * 0.5), Vector3(3, H, -15 + t * 0.5), SHOP_WALL)
	_block(Vector3(4.2, 0, -15 - t * 0.5), Vector3(10, H, -15 + t * 0.5), SHOP_WALL)
	_block(Vector3(-7.5, 2.4, -15 - t * 0.5), Vector3(-6.3, H, -15 + t * 0.5), SHOP_WALL)
	_block(Vector3(3, 2.4, -15 - t * 0.5), Vector3(4.2, H, -15 + t * 0.5), SHOP_WALL)
	# Back rooms: storage (west) | office (middle) | restrooms (east)
	_block(Vector3(-2 - t * 0.5, 0, -22), Vector3(-2 + t * 0.5, H, -19), SHOP_WALL)
	_block(Vector3(-2 - t * 0.5, 0, -17.8), Vector3(-2 + t * 0.5, H, -15), SHOP_WALL)
	_block(Vector3(-2 - t * 0.5, 2.4, -19), Vector3(-2 + t * 0.5, H, -17.8), SHOP_WALL)
	_block(Vector3(5 - t * 0.5, 0, -22), Vector3(5 + t * 0.5, H, -15), SHOP_WALL)
	_block(Vector3(5, 0, -18.6), Vector3(8.6, H, -18.3), SHOP_WALL)           # restroom stalls
	# Shop floor: shelves (1.6 m: standing cover), fridges, counter (1.05 m)
	var shelf := Color(0.75, 0.75, 0.78)
	_block(Vector3(-7.5, 0, -11.4), Vector3(-3, 1.6, -10.6), shelf)
	_block(Vector3(-7.5, 0, -13.6), Vector3(-3, 1.6, -12.8), shelf)
	_block(Vector3(1, 0, -12.8), Vector3(5, 1.6, -12.0), shelf)
	_block(Vector3(-9.7, 0, -14.6), Vector3(-8.8, 2.0, -9.5), Color(0.85, 0.9, 0.95))   # fridges
	_block(Vector3(6.2, 0, -11.0), Vector3(9.7, 1.05, -10.2), Color(0.5, 0.35, 0.25))  # counter
	# Storage: crates; office: desk
	_block(Vector3(-9.6, 0, -21.6), Vector3(-8.2, 1.4, -20.2), Color(0.6, 0.45, 0.3))
	_block(Vector3(-5.5, 0, -21.6), Vector3(-3.0, 1.0, -20.6), Color(0.6, 0.45, 0.3))
	_block(Vector3(-9.6, 0, -17.6), Vector3(-8.6, 2.2, -15.6), Color(0.6, 0.45, 0.3))
	_block(Vector3(0, 0, -20.5), Vector3(2.4, 0.8, -19.6), Color(0.4, 0.3, 0.22))
	# Out front: bollards stop cars driving in the door; propane cage and ice chest.
	for x in [-1.1, 0.0, 1.1]:
		_box(Vector3(x, 0.5, -6.8), Vector3(0.3, 1.0, 0.3), Color(0.9, 0.8, 0.2))
	_block(Vector3(-12.2, 0, -9.6), Vector3(-10.6, 1.7, -7.8), METAL)
	_block(Vector3(10.6, 0, -9.2), Vector3(12.0, 1.1, -8.2), Color(0.85, 0.9, 0.95))
	# Behind: dumpsters, air machine
	_block(Vector3(-4, 0, -25.4), Vector3(-1.8, 1.4, -24), Color(0.15, 0.35, 0.2))
	_block(Vector3(1.2, 0, -25.4), Vector3(3.4, 1.4, -24), Color(0.15, 0.35, 0.2))
	_block(Vector3(8, 0, -24.0), Vector3(8.8, 1.3, -23.4), Color(0.7, 0.2, 0.15))


func _canopy() -> void:
	# Roof 5.2 m up over the pumps, on 4 columns at the island ends.
	_block(Vector3(-13, 5.2, -3), Vector3(13, 5.7, 15), Color(0.92, 0.92, 0.9))
	_visual(Vector3(0, 5.45, -3.05), Vector3(26, 0.5, 0.1), TRIM)
	_visual(Vector3(0, 5.45, 15.05), Vector3(26, 0.5, 0.1), TRIM)
	for x in [-5.0, 5.0]:
		# Island: raised 0.2 m, cars can't drive over it.
		_block(Vector3(x - 0.7, 0, 2.2), Vector3(x + 0.7, 0.2, 9.8), CONCRETE)
		for zc in [2.6, 9.4]:
			_box(Vector3(x, 2.7, zc), Vector3(0.45, 5.0, 0.45), Color(0.85, 0.85, 0.85))
		for zp in [4.3, 7.7]:
			_box(Vector3(x, 0.2 + 0.95, zp), Vector3(0.7, 1.9, 1.1), Color(0.85, 0.2, 0.15))   # pump
			_visual(Vector3(x, 1.5, zp), Vector3(0.72, 0.5, 0.8), Color(0.15, 0.15, 0.15))
	_light_pole(Vector3(-15, 0, 16.5), Vector3(1, 0, 0))
	_light_pole(Vector3(15, 0, 16.5), Vector3(-1, 0, 0))


func _lot_props() -> void:
	# Planters along the lot edge: bush runs with gaps to drive through, palms at the ends.
	for s in [-1, 1]:
		for run in [[-30.0, -12.0], [12.0, 30.0]]:
			var a: float = run[0]
			var b: float = run[1]
			var n := int((b - a) / 3.0)
			for i in n:
				var c := a + 1.5 + i * 3.0
				_hedge(Vector3(c, 0, s * 34.0), Vector3(3.0, 2.0, 1.6))
				_hedge(Vector3(s * 34.0, 0, c), Vector3(1.6, 2.0, 3.0))
			_palm(Vector3(a - 1.5, 0, s * 34.0))
			_palm(Vector3(b + 1.5, 0, s * 34.0))
			_palm(Vector3(s * 34.0, 0, a - 1.5))
			_palm(Vector3(s * 34.0, 0, b + 1.5))
	# Low hedges by the canopy and behind the shop (solid cover)
	_hedge(Vector3(-17, 0, 5), Vector3(1.6, 1.3, 4.0))
	_hedge(Vector3(17, 0, 5), Vector3(1.6, 1.3, 4.0))
	_hedge(Vector3(-7, 0, -27), Vector3(3.0, 2.0, 1.4))
	_hedge(Vector3(7, 0, -27), Vector3(3.0, 2.0, 1.4))
	# Bushes: single mounds on open ground (hide in them, bullets go through)
	_bush(Vector3(-14, 0, -15), 2, 0.4)
	_bush(Vector3(14.5, 0, -12), 1, 1.9)
	_bush(Vector3(-23, 0, 12), 5, 0.0)        # biggest: park a car in it
	_bush(Vector3(23, 0, -16), 4, 2.2)
	_bush(Vector3(4, 0, 27), 3, 1.1)
	_bush(Vector3(-26, 0, -6), 1, 0.7)
	_bush(Vector3(26, 0, 9), 2, 2.6)
	_bush(Vector3(-15, 0, 22), 0, 1.4)
	_bush(Vector3(-4, 0, -29.5), 0, 0.2)
	_bush(Vector3(22, 0, 22), 3, 0.5)
	# On the sidewalk verges outside the planters
	for s2 in [-1, 1]:
		_bush(Vector3(s2 * 20.0, 0, s2 * 37.3), 0, 0.9)
		_bush(Vector3(s2 * 37.3, 0, -s2 * 21.0), 1, 2.0)
		_bush(Vector3(s2 * 46.8, 0, s2 * 24.0), 0, 0.3)
	_palm(Vector3(-12, 0, -6))
	_palm(Vector3(12, 0, -6))
	# Lot corners: light poles
	for x in [-1, 1]:
		for z in [-1, 1]:
			_light_pole(Vector3(x * 31.0, 0, z * 31.0), Vector3(-x, 0, 0))


func _street_props() -> void:
	for s in [-1, 1]:
		# Guard rails on the outer side of the road, mid-block
		for run in [[-30.0, -15.0], [15.0, 30.0]]:
			_guard_rail(Vector3(run[0], 0, s * 45.9), Vector3(run[1], 0, s * 45.9))
			_guard_rail(Vector3(s * 45.9, 0, run[0]), Vector3(s * 45.9, 0, run[1]))
		# Street lights on the outer sidewalk
		for c in [-36.0, -10.0, 10.0, 36.0]:
			_light_pole(Vector3(c, 0, s * 47.0), Vector3(0, 0, -s))
			_light_pole(Vector3(s * 47.0, 0, c), Vector3(-s, 0, 0))
