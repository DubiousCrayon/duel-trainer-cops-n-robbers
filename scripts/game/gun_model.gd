class_name GunModel
extends Node3D
## A weapon's 3D model, sized to its real length and pointing along -Z with
## its grip at this node's origin. `muzzle` sits at the barrel tip.

## Real lengths (metres) per class; a gun can override with "model_len_m".
const CLASS_LEN := {"rifle": 0.9, "lmg": 1.0, "smg": 0.6, "shotgun": 1.0, "pistol": 0.21}
## The low-poly models are chunky, so at real length they look oversized in hand:
## every gun is drawn at this fraction of its real length.
const DRAW_SCALE := 0.8

## Where the hand grips, as a share of the length from the back end.
const CLASS_GRIP := {"rifle": 0.36, "lmg": 0.4, "smg": 0.4, "shotgun": 0.36, "pistol": 0.22}

## Where the left hand holds, as a share of the length from the back end (0 = one-handed).
const CLASS_FORE := {"rifle": 0.62, "lmg": 0.62, "smg": 0.62, "shotgun": 0.6, "pistol": 0.0}

static var _cache := {}

var muzzle := Node3D.new()
## The left hand's spot under the barrel; null for one-handed guns.
var foregrip: Node3D = null
## Back end of the stock, which sits in the shoulder.
var butt := Node3D.new()


static func available(stats: Dictionary) -> bool:
	return ResourceLoader.exists(path_for(stats))


static func path_for(stats: Dictionary) -> String:
	return "res://assets/guns/%s.fbx" % str(stats.get("model", ""))


static func drawn_length(stats: Dictionary) -> float:
	return DRAW_SCALE * float(stats.get("model_len_m", CLASS_LEN.get(str(stats.get("class", "rifle")), 0.8)))


func _init(stats: Dictionary = {}) -> void:
	name = "Gun"
	add_child(muzzle)
	var length := drawn_length(stats)
	var path := path_for(stats)
	if not ResourceLoader.exists(path):
		_fallback(length)
		return
	var model: Node3D = (load(path) as PackedScene).instantiate()
	var box := _bounds(model)
	var s := length / maxf(0.001, box.size.x)
	var cls := str(stats.get("class", "rifle"))
	var grip_frac := float(stats.get("grip_frac", CLASS_GRIP.get(cls, 0.35)))
	# Grip point in model space: along the length, a bit above the middle height.
	var grip := Vector3(box.position.x + box.size.x * grip_frac, box.position.y + box.size.y * 0.55, 0.0)
	# Model points along +X: turning +90 deg about Y points it along -Z.
	var b := Basis(Vector3.UP, PI * 0.5).scaled(Vector3.ONE * s)
	model.transform = Transform3D(b, -(b * grip))
	add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	butt.name = "Butt"
	butt.position = model.transform * Vector3(box.position.x, box.position.y + box.size.y * 0.6, 0.0)
	add_child(butt)
	var fore := float(stats.get("fore_frac", CLASS_FORE.get(cls, 0.0)))
	if fore > 0.0:
		foregrip = Node3D.new()
		foregrip.name = "Foregrip"
		foregrip.position = model.transform * Vector3(box.position.x + box.size.x * fore, box.position.y + box.size.y * 0.5, 0.0)
		add_child(foregrip)
	# Barrel tip: the front end, near the top.
	muzzle.position = model.transform * Vector3(box.end.x, box.position.y + box.size.y * 0.75, 0.0)


func _fallback(length: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.06, 0.1, length)
	mi.mesh = bm
	mi.position.z = -length * 0.3
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.12, 0.12, 0.12)
	mi.material_override = m
	add_child(mi)
	muzzle.position.z = -length * 0.8


static func _bounds(root: Node) -> AABB:
	var key := root.scene_file_path
	if key != "" and _cache.has(key):
		return _cache[key]
	var acc := [null]
	_walk(root, Transform3D(), acc)
	var box: AABB = acc[0] if acc[0] != null else AABB(Vector3.ZERO, Vector3.ONE)
	if key != "":
		_cache[key] = box
	return box


static func _walk(n: Node, xf: Transform3D, acc: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var a: AABB = t * (n as MeshInstance3D).get_aabb()
		acc[0] = a if acc[0] == null else (acc[0] as AABB).merge(a)
	for c in n.get_children():
		_walk(c, t, acc)
