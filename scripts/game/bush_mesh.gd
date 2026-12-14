class_name BushMesh
## The one bush shape: a wide, flattened leafy mound with spiky fronds fanning out
## and down all round. It comes in different sizes (radius R, height H). Built once per
## size and shared. Vertex colours: darker body, lighter fronds with lime tips.

const BODY := Color(0.25, 0.49, 0.16)
const FROND := Color(0.36, 0.62, 0.2)
const TIP := Color(0.58, 0.78, 0.26)

static var _cache := {}
static var _mat: StandardMaterial3D
static var _faded: StandardMaterial3D


static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 1.0
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _mat


## The bush you're standing in, on your own screen: a copy of the material with plain
## alpha blending, faded through its colour's alpha (works in every renderer; a depth
## pre-pass would draw the leaves solid at any fade).
static func faded_material() -> StandardMaterial3D:
	var m := material().duplicate() as StandardMaterial3D
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return m


static func get_mesh(r: float, h: float) -> ArrayMesh:
	var key := "%.2f/%.2f" % [r, h]
	if not _cache.has(key):
		_cache[key] = _build(r, h)
	return _cache[key]


static func _build(r: float, h: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(r * 1000.0) * 31 + int(h * 1000.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Body: a squashed central dome plus a ring of smaller lumps.
	_blob(st, Vector3(0, h * 0.42, 0), Vector3(r * 0.55, h * 0.42, r * 0.55), BODY)
	var lumps := 6
	for i in lumps:
		var a := TAU * float(i) / lumps + rng.randf_range(-0.2, 0.2)
		var p := Vector3(cos(a), 0, sin(a)) * r * 0.5
		_blob(st, p + Vector3(0, h * 0.28, 0), Vector3(r * 0.38, h * 0.28, r * 0.38), BODY.darkened(0.08))
	# Fronds: long thin blades radiating out from the dome, drooping at the ends.
	var fronds := 56
	for i in fronds:
		var a := TAU * float(i) / fronds + rng.randf_range(-0.08, 0.08)
		var layer := i % 3          # low, middle, top rings
		var base_y := h * (0.30 + 0.22 * layer) + rng.randf_range(-0.05, 0.05) * h
		var rise := (0.25 - 0.2 * layer) + rng.randf_range(-0.1, 0.1)    # top ones point up a bit more
		var out := Vector3(cos(a), 0, sin(a))
		var base := out * r * (0.35 - 0.08 * layer) + Vector3(0, base_y, 0)
		var length := r * rng.randf_range(0.62, 0.8) * (1.0 - 0.15 * layer)
		var droop := h * rng.randf_range(0.18, 0.32)
		var mid := base + out * length * 0.55 + Vector3(0, length * rise, 0)
		var tip := base + out * length + Vector3(0, length * rise * 0.4 - droop, 0)
		tip.y = maxf(tip.y, 0.04)
		var side := Vector3(-out.z, 0, out.x) * r * 0.09
		_tri(st, base - side * 0.6, mid - side, mid + side, FROND, FROND, FROND)
		_tri(st, base - side * 0.6, mid + side, base + side * 0.6, FROND, FROND, FROND)
		_tri(st, mid - side, tip, mid + side, FROND, TIP, FROND)
	st.generate_normals()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)


## Low-poly ellipsoid.
static func _blob(st: SurfaceTool, c: Vector3, s: Vector3, col: Color) -> void:
	var rings := 5
	var segs := 10
	var pts := []
	for i in rings + 1:
		var v := PI * float(i) / rings
		var row := []
		for j in segs:
			var u := TAU * float(j) / segs
			row.append(c + Vector3(sin(v) * cos(u) * s.x, cos(v) * s.y, sin(v) * sin(u) * s.z))
		pts.append(row)
	for i in rings:
		for j in segs:
			var a: Vector3 = pts[i][j]
			var b: Vector3 = pts[i][(j + 1) % segs]
			var d: Vector3 = pts[i + 1][j]
			var e: Vector3 = pts[i + 1][(j + 1) % segs]
			_tri(st, a, b, d, col, col, col)
			_tri(st, b, e, d, col, col, col)
