extends Node
## Loads every game-data table (guns, armor, healing, cars, tuning, match rules)
## from the JSON files in res://data.
##
## Tweaking numbers:
##   - In the Godot editor: edit res://data/*.json directly.
##   - In an exported build: copy a file from tuning/defaults/ (next to the .exe)
##     into tuning/, change only what you want; it is merged over the built-in values.
##
## Online: the host's tables are sent to the joining player, so both of you
## always play by exactly the same numbers, even if your files differ.

signal tables_changed

const FILES: Array[String] = ["weapons", "armor", "consumables", "grenades", "vehicles", "tuning", "match_defaults", "sounds", "bots", "kits"]

var tables: Dictionary = {}
var using_host_tables := false
var _local_tables: Dictionary = {}


func _init() -> void:
	load_all()


func _ready() -> void:
	_write_override_templates()


# ---------------------------------------------------------------- loading

func load_all() -> void:
	tables.clear()
	for f in FILES:
		var t: Dictionary = read_json("res://data/%s.json" % f)
		var ov := override_dir().path_join("%s.json" % f)
		if FileAccess.file_exists(ov):
			t = deep_merge(t, read_json(ov))
			print("Data: applied override %s" % ov)
		tables[f] = t
	_local_tables = tables.duplicate(true)
	using_host_tables = false
	tables_changed.emit()


## Called on the joining player with the host's tables.
func apply_host_tables(host_tables: Dictionary) -> void:
	tables = host_tables.duplicate(true)
	using_host_tables = true
	tables_changed.emit()


## Called when leaving a session: go back to this PC's own numbers.
func restore_local() -> void:
	if not using_host_tables:
		return
	tables = _local_tables.duplicate(true)
	using_host_tables = false
	tables_changed.emit()


## Short code both players can compare to confirm they run identical numbers.
func fingerprint() -> String:
	return JSON.stringify(tables, "", true).md5_text().substr(0, 8)


static func override_dir() -> String:
	if OS.has_feature("editor"):
		return "user://tuning"
	return OS.get_executable_path().get_base_dir().path_join("tuning")


static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Data: missing %s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Data: %s is not valid JSON (check for a trailing comma)" % path)
		return {}
	return parsed


static func deep_merge(base: Dictionary, over: Dictionary) -> Dictionary:
	var out := base.duplicate(true)
	for k in over:
		if out.has(k) and typeof(out[k]) == TYPE_DICTIONARY and typeof(over[k]) == TYPE_DICTIONARY:
			out[k] = deep_merge(out[k], over[k])
		else:
			out[k] = over[k]
	return out


## In exported builds, drop reference copies of every table into tuning/defaults/
## so there is something to copy from. Those copies are never read by the game.
func _write_override_templates() -> void:
	if OS.has_feature("editor"):
		return
	var dir := override_dir().path_join("defaults")
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return
	for f in FILES:
		var fa := FileAccess.open(dir.path_join("%s.json" % f), FileAccess.WRITE)
		if fa:
			fa.store_string(JSON.stringify(_local_tables[f], "  "))
	var readme := FileAccess.open(override_dir().path_join("README.txt"), FileAccess.WRITE)
	if readme:
		readme.store_string("Copy a file from defaults/ into this folder and edit it.\n" +
			"You only need to keep the values you change; everything else uses the built-in number.\n" +
			"When you play online, the HOST's numbers are used by both players.\n")


# ---------------------------------------------------------------- lookups

func weapon_ids(slot: String = "") -> Array:
	var out := []
	var classes: Dictionary = tables.weapons.classes
	for id in tables.weapons.weapons:
		var w: Dictionary = tables.weapons.weapons[id]
		if slot == "" or classes[w["class"]].get("slot", "primary") == slot:
			out.append(id)
	return out


## Tiers (Mk numbers) a weapon comes in, ascending.
func weapon_tiers(id: String) -> Array:
	var tiers := []
	for k in tables.weapons.weapons[id].tiers:
		tiers.append(int(k))
	tiers.sort()
	return tiers


## Fully resolved stats for one gun at one Mk: class defaults + gun entry + tier.
func weapon(id: String, mk: int = 1) -> Dictionary:
	var entry: Dictionary = tables.weapons.weapons[id]
	var out: Dictionary = deep_merge(tables.weapons.classes[entry["class"]], entry)
	out.erase("tiers")
	var tiers := weapon_tiers(id)
	if not tiers.has(mk):
		mk = tiers[0]
	var tier: Dictionary = entry.tiers[str(mk)]
	out = deep_merge(out, tier)
	out["id"] = id
	out["mk"] = mk
	if not out.has("falloff_stretch"):
		out["falloff_stretch"] = float(tables.tuning.ballistics.mk2_falloff_stretch) if mk >= 2 else 1.0
	return out


func vest_ids() -> Array:
	return tables.armor.vests.keys()


func item_ids() -> Array:
	return tables.consumables.items.keys()


func grenade_ids() -> Array:
	return tables.grenades.grenades.keys()


func vehicle_ids() -> Array:
	return tables.vehicles.vehicles.keys()


## Display name for an id in any table ("weapons", "vests", "items", "grenades", "vehicles").
func display_name(kind: String, id: String) -> String:
	var src: Dictionary = {}
	match kind:
		"weapons": src = tables.weapons.weapons
		"vests": src = tables.armor.vests
		"items": src = tables.consumables.items
		"grenades": src = tables.grenades.grenades
		"vehicles": src = tables.vehicles.vehicles
	if src.has(id):
		return str(src[id].get("name", id))
	return id


func match_settings_defaults() -> Dictionary:
	return tables.match_defaults.settings.duplicate(true)


func match_schema() -> Array:
	return tables.match_defaults.schema


## Turns a car's 0-100 ratings into physics values using tuning.vehicle_rating_map.
func vehicle_physics(id: String) -> Dictionary:
	var v: Dictionary = tables.vehicles.vehicles[id]
	var m: Dictionary = tables.tuning.vehicle_rating_map
	return {
		"top_speed_kmh": _rating(m.top_speed_kmh, v.top_speed),
		"zero_to_100_s": _rating(m.zero_to_100_kmh_s, v.acceleration),
		"steer_grip": _rating(m.steer_grip, v.handling),
	}


static func _rating(map: Dictionary, rating: float) -> float:
	return lerpf(float(map.at_0), float(map.at_100), clampf(rating / 100.0, 0.0, 1.0))


## The kits offered before each round for a side ("cop" or "robber").
func kits(side: String) -> Array:
	return tables.get("kits", {}).get(side, [])


## A kit as a plain loadout dictionary (what Net.set_loadout takes).
func kit_loadout(kit: Dictionary) -> Dictionary:
	var l := {}
	for k in ["primary", "primary_mk", "secondary", "vest", "vehicle", "items", "grenades", "slots"]:
		if kit.has(k):
			l[k] = kit[k].duplicate(true) if kit[k] is Dictionary else kit[k]
	return l
