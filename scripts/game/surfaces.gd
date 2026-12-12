class_name Surfaces
## Textured materials for the maps (CC0 photo-scanned textures from Poly Haven, in
## res://assets/textures/<name>/ as diff / nor_gl / rough). They are mapped in world space
## (triplanar), so any box of any size gets correctly scaled texture with no UVs.

const DIR := "res://assets/textures/%s/%s.jpg"

## name -> [texture set, metres per tile, tint]
const KINDS := {
	"lot": ["asphalt_02", 4.0, Color(0.68, 0.67, 0.66)],
	"road": ["clean_asphalt", 5.0, Color(0.85, 0.85, 0.85)],
	"sidewalk": ["brushed_concrete", 3.0, Color(1.1, 1.08, 1.02)],
	"concrete": ["concrete_wall_008", 3.0, Color(1, 1, 1)],
	"stadium": ["concrete_wall_008", 4.0, Color(0.62, 0.62, 0.66)],
	"stucco": ["white_stucco", 2.5, Color(1.0, 0.95, 0.85)],
	"dirt": ["coast_sand_01", 4.0, Color(1, 1, 1)],
}

static var _cache := {}


static func has(kind: String) -> bool:
	return KINDS.has(kind)


static func mat(kind: String) -> StandardMaterial3D:
	if _cache.has(kind):
		return _cache[kind]
	var def: Array = KINDS[kind]
	var m := StandardMaterial3D.new()
	var set_name: String = def[0]
	m.albedo_texture = _tex(set_name, "diff")
	m.albedo_color = def[2]
	var nor := _tex(set_name, "nor_gl")
	if nor:
		m.normal_enabled = true
		m.normal_texture = nor
	var rough := _tex(set_name, "rough")
	if rough:
		m.roughness_texture = rough
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	var s := 1.0 / float(def[1])
	m.uv1_scale = Vector3(s, s, s)
	m.uv1_triplanar_sharpness = 4.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[kind] = m
	return m


static func _tex(set_name: String, map: String) -> Texture2D:
	var path := DIR % [set_name, map]
	return load(path) if ResourceLoader.exists(path) else null
