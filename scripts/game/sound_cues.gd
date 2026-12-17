class_name SoundCues
extends Node
## Sound visualisation: anything that makes noise reports a "cue" (what kind of sound,
## where, how far it carries), and the HUD shows an icon around the crosshair pointing
## at every cue you are close enough to hear.
##
## Nothing here knows about footsteps or engines. Two ways to make a sound:
##   - Continuous: put a node in the group "sound_source" and give it
##       func sound_cues(out: Array) -> void
##     that appends {kind, pos, radius} (+ optional "key") each frame it is audible.
##     Player (footsteps) and Car (engine) do this.
##   - One-shot: call arena.sound_cues.emit(kind, pos, radius, key, hold_s, owner) from
##     anywhere (gunshots, grenades, crashes), on every machine where the event happens.
##     owner: the player who made it; they don't see their own noises.
## Kinds and their icons live in data/sounds.json; a kind with no entry gets a plain dot.
## Gunshot ranges by gun class are there too (gun_radius).
##
## Both machines run this from state they already share (player and car snapshots), so
## it needs no network traffic of its own.

const GROUP := "sound_source"

## key -> {kind, pos, radius, left, owner}: "left" counts down; a cue shows until it runs out.
var cues: Dictionary = {}
var _cfg: Dictionary


func _ready() -> void:
	var data := get_node_or_null("/root/Data")
	_cfg = data.tables.get("sounds", {}) if data else {}


func emit(kind: String, pos: Vector3, radius: float, key := "", hold_s := -1.0, owner := 0) -> void:
	if radius <= 0.0:
		return
	if key == "":
		key = "%s@%d" % [kind, Time.get_ticks_usec()]
	if hold_s < 0.0:
		hold_s = float(_kind(kind).get("hold_s", _cfg.get("indicator", {}).get("hold_s", 0.4)))
	cues[key] = {"kind": kind, "pos": pos, "radius": radius, "left": hold_s, "owner": owner}


func _process(delta: float) -> void:
	for key in cues.keys():
		cues[key].left -= delta
		if cues[key].left <= 0.0:
			cues.erase(key)
	var out: Array = []
	for n in get_tree().get_nodes_in_group(GROUP):
		if n.has_method("sound_cues"):
			n.sound_cues(out)
	for c: Dictionary in out:
		emit(str(c.kind), c.pos, float(c.radius), str(c.get("key", "")), float(c.get("hold_s", -1.0)))


## What a listener at `ear` hears, skipping their own sources (keys in `ignore`, and
## one-shot noises made by player `me`). Each entry: {kind, pos, strength 0..1, left}.
func heard(ear: Vector3, ignore: Array = [], me := 0) -> Array:
	var res: Array = []
	for key in cues:
		if key in ignore:
			continue
		var c: Dictionary = cues[key]
		if me != 0 and int(c.get("owner", 0)) == me:
			continue
		var s := strength(ear, c.pos, float(c.radius))
		if s > 0.0:
			res.append({"kind": c.kind, "pos": c.pos, "strength": s, "left": c.left})
	return res


## How far a gun of this class is heard (sources.gunshot in data/sounds.json).
func gun_radius(gun_class: String) -> float:
	var g: Dictionary = _cfg.get("sources", {}).get("gunshot", {})
	return float(g.get(gun_class + "_m", g.get("default_m", 110.0)))


func kind_info(kind: String) -> Dictionary:
	return _kind(kind)


func _kind(kind: String) -> Dictionary:
	return _cfg.get("kinds", {}).get(kind, {})


## 1 right next to the source, falling to 0 at its radius (silent beyond).
static func strength(ear: Vector3, pos: Vector3, radius: float) -> float:
	if radius <= 0.0:
		return 0.0
	var d := ear.distance_to(pos)
	return 0.0 if d > radius else 1.0 - d / radius


## Screen angle of a sound for a camera facing `cam_yaw`: 0 = straight ahead (top of the
## ring), positive = clockwise (to your right), in radians.
static func screen_angle(cam_yaw: float, ear: Vector3, pos: Vector3) -> float:
	var to := pos - ear
	var world := atan2(-to.x, -to.z)      # same convention as camera yaw
	return wrapf(cam_yaw - world, -PI, PI)
