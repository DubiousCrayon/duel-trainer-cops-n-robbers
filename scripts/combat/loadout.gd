class_name Loadout
extends RefCounted
## A player's kit as a plain Dictionary (easy to send over the network):
## {
##   "primary": "kl545", "primary_mk": 1, "secondary": "dp9", "vest": "heavy",
##   "vehicle": "royal_j", "items": {"painkillers": 3, ...}, "grenades": {"smoke": 1, ...}
## }
## sanitize() is run by the host on every loadout it receives, so nobody can
## pick something that doesn't exist or exceed the match limits.


static func default_loadout(data) -> Dictionary:
	var primaries: Array = data.weapon_ids("primary")
	var secondaries: Array = data.weapon_ids("secondary")
	var l := {
		"primary": "kl545" if primaries.has("kl545") else primaries[0],
		"primary_mk": 1,
		"secondary": "dp9" if secondaries.has("dp9") else secondaries[0],
		"vest": "heavy",
		"vehicle": "royal_j",
		"items": {"painkillers": 2, "injector_epic": 1, "afak": 1, "plate": 3},
		"grenades": {"smoke": 1, "gas": 0},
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

	var item_table: Dictionary = data.tables.consumables.items
	var heal_left := int(settings.get("max_heal_items", 8))
	var plate_left := int(settings.get("max_plates", 8))
	out.items = {}
	var wanted: Dictionary = l.get("items", {})
	for id in data.item_ids():
		var n := maxi(0, int(wanted.get(id, 0)))
		if str(item_table[id].kind) == "plate":
			n = mini(n, plate_left)
			plate_left -= n
		else:
			n = mini(n, heal_left)
			heal_left -= n
		if n > 0:
			out.items[id] = n

	var nade_left := int(settings.get("max_grenades", 3))
	out.grenades = {}
	var wanted_g: Dictionary = l.get("grenades", {})
	for id in data.grenade_ids():
		var n := mini(maxi(0, int(wanted_g.get(id, 0))), nade_left)
		nade_left -= n
		if n > 0:
			out.grenades[id] = n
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
