class_name Loadout
extends RefCounted
## A player's kit as a plain Dictionary (easy to send over the network):
## {
##   "primary": "kl545", "primary_mk": 1, "secondary": "dp9", "vest": "heavy",
##   "vehicle": "royal_j", "items": {"painkillers": 3, ...}, "grenades": {"smoke": 1, ...},
##   "slots": ["plate", "painkillers", "smoke", ""]   # the 4 utility slots, mixed freely
## }
## sanitize() is run by the host on every loadout it receives, so nobody can
## pick something that doesn't exist or exceed the match limits.


const UTILITY_SLOTS := 4


## "items" for healing items and plates, "grenades" for grenades, "" for anything else.
static func utility_kind(id: String, data) -> String:
	if data.tables.consumables.items.has(id):
		return "items"
	if data.tables.grenades.grenades.has(id):
		return "grenades"
	return ""


static func default_loadout(data) -> Dictionary:
	var primaries: Array = data.weapon_ids("primary")
	var secondaries: Array = data.weapon_ids("secondary")
	var l := {
		"primary": "kl545" if primaries.has("kl545") else primaries[0],
		"primary_mk": 1,
		"secondary": "dp9" if secondaries.has("dp9") else secondaries[0],
		"vest": "heavy",
		"vehicle": "royal_j",
		"items": {"plate": 3, "painkillers": 2, "afak": 1},
		"grenades": {"smoke": 1},
		"slots": ["plate", "painkillers", "afak", "smoke"],
	}
	return l


static func sanitize(l: Dictionary, data, settings: Dictionary) -> Dictionary:
	var d := default_loadout(data)
	var out := {}
	var primaries: Array = data.weapon_ids("primary")
	var secondaries: Array = data.weapon_ids("secondary")
	out.primary = l.primary if primaries.has(l.get("primary")) else d.primary
	var tiers: Array = data.weapon_tiers(out.primary)
	var mk := int(l.get("primary_mk", tiers[0]))
	out.primary_mk = mk if tiers.has(mk) else tiers[0]
	out.secondary = l.secondary if secondaries.has(l.get("secondary")) else d.secondary
	out.vest = l.vest if data.vest_ids().has(l.get("vest")) else d.vest
	out.vehicle = l.vehicle if data.vehicle_ids().has(l.get("vehicle")) else d.vehicle

	# Utility: at most `utility_slots` (4) different healing items, plates or grenades,
	# mixed any way you like. "slots" keeps which item sits in which slot ("" = empty);
	# "items" and "grenades" hold the counts. The per-kind totals still apply.
	var item_table: Dictionary = data.tables.consumables.items
	var cap := clampi(int(settings.get("utility_slots", UTILITY_SLOTS)), 1, 8)
	var wanted: Dictionary = l.get("items", {})
	var wanted_g: Dictionary = l.get("grenades", {})
	var want := func(id: String) -> int:
		return maxi(0, int(wanted_g.get(id, 0) if utility_kind(id, data) == "grenades" else wanted.get(id, 0)))
	var slots: Array = []
	slots.resize(cap)
	slots.fill("")
	var asked: Array = l.get("slots", [])
	for i in mini(cap, asked.size()):
		var id := str(asked[i])
		if utility_kind(id, data) != "" and not slots.has(id) and int(want.call(id)) > 0:
			slots[i] = id
	# Anything counted but not placed fills the free slots, in the order the kit lists
	# them (items, then grenades).
	var order: Array = wanted.keys() + wanted_g.keys()
	for id in data.item_ids() + data.grenade_ids():
		if not order.has(id):
			order.append(id)
	for id_v in order:
		var id := str(id_v)
		if utility_kind(id, data) == "":
			continue
		if not slots.has(id) and int(want.call(id)) > 0 and slots.has(""):
			slots[slots.find("")] = id
	var left := {"heal": int(settings.get("max_heal_items", 8)), "plate": int(settings.get("max_plates", 8)),
		"grenade": int(settings.get("max_grenades", 3))}
	out.items = {}
	out.grenades = {}
	for i in cap:
		var id := str(slots[i])
		if id == "":
			continue
		var kind := utility_kind(id, data)
		var bucket := "grenade" if kind == "grenades" else ("plate" if str(item_table[id].kind) == "plate" else "heal")
		var n := mini(int(want.call(id)), int(left[bucket]))
		left[bucket] = int(left[bucket]) - n
		if n > 0:
			out[kind][id] = n
		else:
			slots[i] = ""
	out.slots = slots
	return out


static func summary(l: Dictionary, data) -> String:
	if l.is_empty():
		return "(choosing...)"
	return "%s Mk%d + %s | %s vest | %s" % [
		data.display_name("weapons", l.get("primary", "")), int(l.get("primary_mk", 1)),
		data.display_name("weapons", l.get("secondary", "")),
		data.display_name("vests", l.get("vest", "")),
		data.display_name("vehicles", l.get("vehicle", "")),
	]
