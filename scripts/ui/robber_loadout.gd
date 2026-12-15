class_name RobberLoadout
extends Control
## "Gear up": the robber's screen during the countdown before each round. The cop picks
## one of the police kits (LoadoutPicker); the robber builds their own loadout here.
## Left: what you're carrying (click a slot). Right: the stash for that slot (click to
## equip). Four utility slots take any mix of healing items, plates and grenades,
## each with a count (+/-). Quick presets fill everything in one click.
## Every change is sent at once; you fight with whatever is equipped when the timer
## ends, and the build is kept for the next round and the next match.

const LOCK_BEFORE_END_S := 0.35
const SLOTS := ["primary", "secondary", "vest", "vehicle", "util"]
const SLOT_NAMES := {primary = "Primary", secondary = "Sidearm", vest = "Vest", vehicle = "Getaway car",
	util = "Utility slot"}

var side := "robber"
var _loadout: Dictionary = {}
var _slot := "primary"
var _util := 0                 # which utility slot is open when _slot == "util"
var _dev_kit := ""             # --dev-kit=<preset id>: applied at the last moment (lag test)
var _timer_label: Label
var _bar: ColorRect
var _total := 10.0
var _gear: VBoxContainer         # left: equipped slots
var _stash_title: Label
var _stash_note: Label
var _stash: VBoxContainer         # right: choices for the selected slot
var _presets: HBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	mouse_filter = MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.05, 0.06, 0.82)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	dim.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(dim)
	var word := UI.heading("ROUND %d" % maxi(1, MatchManager.round_number), 300, Color(1, 1, 1, 0.04))
	word.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
	word.position = Vector2(40, -260)
	word.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(word)

	var col := UI.vbox(16)
	var head := UI.hbox(24)
	var title_col := UI.vbox(0)
	title_col.add_child(UI.heading("Gear up", 52))
	title_col.add_child(UI.label("Robber  •  click a slot, then pick from the stash  •  you go with what's equipped when the timer ends", 17, UI.DIM))
	head.add_child(title_col)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(spacer)
	_timer_label = UI.heading("10", 64, UI.LIME)
	head.add_child(_timer_label)
	col.add_child(head)
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(1, 1, 1, 0.08)
	bar_bg.custom_minimum_size = Vector2(0, 4)
	_bar = ColorRect.new()
	_bar.color = UI.LIME
	_bar.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
	_bar.custom_minimum_size = Vector2(0, 4)
	bar_bg.add_child(_bar)
	col.add_child(bar_bg)

	var body := UI.hbox(16)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	# Left: what you carry, and the presets.
	var left := UI.vbox(12)
	_gear = UI.vbox(10)
	left.add_child(_gear)
	var fill := Control.new()
	fill.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(fill)
	left.add_child(UI.caption("Quick presets"))
	_presets = UI.hbox(6)
	left.add_child(_presets)
	var left_panel := UI.titled_panel("Loadout", left)
	left_panel.custom_minimum_size = Vector2(560, 0)
	body.add_child(left_panel)
	# Right: the stash for the selected slot.
	var right := UI.vbox(10)
	var rhead := UI.hbox(12)
	_stash_title = UI.heading("", 26)
	rhead.add_child(_stash_title)
	var rfill := Control.new()
	rfill.size_flags_horizontal = SIZE_EXPAND_FILL
	rhead.add_child(rfill)
	_stash_note = UI.label("", 16, UI.DIM)
	_stash_note.size_flags_vertical = SIZE_SHRINK_CENTER
	rhead.add_child(_stash_note)
	right.add_child(rhead)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_stash = UI.vbox(10)
	_stash.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(_stash)
	right.add_child(scroll)
	var right_panel := UI.titled_panel("Stash", right)
	right_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_child(right_panel)
	col.add_child(body)
	add_child(UI.margins(col, 44))

	_total = maxf(0.5, float(MatchManager.settings.get("pre_round_countdown_s", 10)))
	for k: Dictionary in Data.kits(side):
		var kit := k
		var b := UI.button(str(k.name), func(): _apply_preset(str(kit.id)))
		b.add_theme_color_override("font_color", _rarity_text(str(k.get("rarity", "common"))))
		b.add_theme_font_size_override("font_size", 15)
		_presets.add_child(b)
	_choose_initial()


## Your last build (else the first preset). Automated tests that set guns on the
## command line keep the lobby's loadout.
func _choose_initial() -> void:
	var from_lobby := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dev-kit="):
			_dev_kit = a.trim_prefix("--dev-kit=")
		if a.begins_with("--dev-guns=") or a.begins_with("--dev-nades="):
			from_lobby = true
	var start: Dictionary = Net.players.get(Net.my_id(), {}).get("loadout", {}) if from_lobby else Settings.custom_kit
	if start.is_empty():
		var kits := Data.kits(side)
		start = Data.kit_loadout(kits[0]) if not kits.is_empty() else Loadout.default_loadout(Data)
	_loadout = Loadout.sanitize(start, Data, MatchManager.settings)
	_commit(false)


func _process(_delta: float) -> void:
	var t := maxf(0.0, MatchManager.time_left)
	_timer_label.text = str(int(ceil(t)))
	_bar.size.x = (_bar.get_parent() as Control).size.x * clampf(t / _total, 0.0, 1.0)
	if _dev_kit != "" and t <= LOCK_BEFORE_END_S + 0.1:   # test: change just before the lock
		var k := _dev_kit
		_dev_kit = ""
		_apply_preset(k, true)


func _locked() -> bool:
	return MatchManager.time_left >= 0.0 and MatchManager.time_left <= LOCK_BEFORE_END_S


func _apply_preset(id: String, force := false) -> void:
	if _locked() and not force:
		return
	for k: Dictionary in Data.kits(side):
		if str(k.id) == id:
			_loadout = Loadout.sanitize(Data.kit_loadout(k), Data, MatchManager.settings)
	_commit(true)


func _change(fn: Callable) -> void:
	if _locked():
		return
	fn.call()
	_loadout = Loadout.sanitize(_loadout, Data, MatchManager.settings)
	_commit(true)


## Send the build, keep it for next time, redraw both sides.
func _commit(save: bool) -> void:
	Net.set_loadout(_loadout)
	if save:
		Settings.custom_kit = _loadout.duplicate(true)
		Settings.save()
	_build_gear()
	_build_stash()


func _select_slot(s: String) -> void:
	_slot = s
	_build_gear()
	_build_stash()


# ---------------------------------------------------------------- left: equipped

func _build_gear() -> void:
	UI.clear(_gear)
	var pid := str(_loadout.primary)
	var mk := int(_loadout.primary_mk)
	var pst: Dictionary = Player.match_stats(Data.weapon(pid, mk))
	var sid := str(_loadout.secondary)
	var sst: Dictionary = Player.match_stats(Data.weapon(sid, 1))
	var row1 := UI.hbox(10)
	var prim := _slot_tile("primary", Icons.gun(pid, mk), _mk_rarity(mk), Vector2(310, 130), str(int(pst.get("mag", 0))), _gun_label(pid, mk))
	prim.ammo = true
	prim.tooltip_text = _gun_tip(pst)
	row1.add_child(_labelled("Primary", prim))
	var sec := _slot_tile("secondary", Icons.gun(sid, 1), "common", Vector2(196, 130), str(int(sst.get("mag", 0))), Data.display_name("weapons", sid))
	sec.ammo = true
	sec.tooltip_text = _gun_tip(sst)
	row1.add_child(_labelled("Sidearm", sec))
	_gear.add_child(row1)

	var row2 := UI.hbox(10)
	var vid := str(_loadout.vest)
	var vest := _slot_tile("vest", Icons.vest(vid), _vest_rarity(vid), Vector2(150, 118), "", Data.display_name("vests", vid))
	var prot := int(Data.tables.armor.vests.get(vid, {}).get("protection", 0))
	vest.bar = Vector2(prot / 25, maxi(1, prot / 25)) if prot > 0 else Vector2(-1, 0)
	row2.add_child(_labelled("Vest", vest))
	var cid := str(_loadout.vehicle)
	var car := _slot_tile("vehicle", Icons.car(cid, false), "common", Vector2(356, 118), "", _car_name(cid))
	row2.add_child(_labelled("Getaway car", car))
	_gear.add_child(row2)

	_gear.add_child(_utility_row())


## The pouch: 4 utility slots (keys 3-6 in a fight), any healing item, plate or grenade
## in each, with its count. Laid out 2 x 2 like the game's pouch.
func _utility_row() -> Control:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	var slots: Array = _loadout.get("slots", [])
	for k in slots.size():
		var id := str(slots[k])
		var t: UI.Tile
		if id != "":
			var kind := Loadout.utility_kind(id, Data)
			var n := int(_loadout[kind].get(id, 0))
			t = UI.tile(Icons.item(id), _item_rarity(id), Vector2(128, 82), str(n)) as UI.Tile
			t.tooltip_text = "Key %d: %s x%d" % [k + 3, Data.display_name(kind, id), n]
		else:
			t = UI.tile(null, "none", Vector2(128, 82)) as UI.Tile
			t.tooltip_text = "Key %d: empty" % (k + 3)
		t.key = str(k + 3)
		t.selected = _slot == "util" and _util == k
		var slot_i := k
		t.mouse_filter = MOUSE_FILTER_STOP
		t.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		t.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_util = slot_i
				_select_slot("util"))
		grid.add_child(t)
	var row := UI.hbox(14)
	row.add_child(grid)
	var note := UI.label("Keys 3-6 in a fight use what's in each box. Mix healing, plates and grenades any way you like.", 14, UI.DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	note.custom_minimum_size = Vector2(180, 0)
	note.size_flags_horizontal = SIZE_EXPAND_FILL
	note.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(note)
	return _labelled("Pouch", row)


func _slot_tile(slot: String, tex: Texture2D, rarity: String, sz: Vector2, count := "", text := "") -> UI.Tile:
	var t := UI.tile(tex, rarity, sz, count, text) as UI.Tile
	t.selected = _slot == slot
	_clickable(t, slot)
	return t


func _clickable(c: Control, slot: String) -> void:
	c.mouse_filter = MOUSE_FILTER_STOP
	c.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	c.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_select_slot(slot))


func _labelled(title: String, child: Control) -> Control:
	var v := UI.vbox(4)
	v.add_child(UI.caption(title))
	v.add_child(child)
	return v


# ---------------------------------------------------------------- right: the stash

func _build_stash() -> void:
	UI.clear(_stash)
	_stash_title.text = str(SLOT_NAMES[_slot]).to_upper()
	_stash_note.text = ""
	match _slot:
		"primary", "secondary":
			_weapon_stash(_slot)
		"vest":
			var g := _grid(4)
			for id in Data.vest_ids():
				var prot := int(Data.tables.armor.vests[id].protection)
				var t := _choice(Icons.vest(id), _vest_rarity(id), Vector2(170, 120), "", Data.display_name("vests", id),
					str(_loadout.vest) == id, func(): _loadout.vest = id)
				t.bar = Vector2(prot / 25, maxi(1, prot / 25)) if prot > 0 else Vector2(-1, 0)
				t.tooltip_text = "%d armour" % prot
				g.add_child(t)
		"vehicle":
			var g := _grid(3)
			for id in Data.vehicle_ids():
				var v: Dictionary = Data.tables.vehicles.vehicles[id]
				var cell := UI.vbox(2)
				cell.add_child(_choice(Icons.car(id, false), "common", Vector2(230, 112), "", _car_name(id),
					str(_loadout.vehicle) == id, func(): _loadout.vehicle = id))
				cell.add_child(UI.label("Speed %s  •  Accel %s  •  Handling %s" % [v.top_speed, v.acceleration, v.handling], 13, UI.DIM))
				g.add_child(cell)
		"util":
			_stash_title.text = "POUCH SLOT %d" % (_util + 3)
			var heal := 0
			var plates := 0
			for id in _loadout.items:
				if str(Data.tables.consumables.items[id].kind) == "plate":
					plates += int(_loadout.items[id])
				else:
					heal += int(_loadout.items[id])
			var nades := 0
			for id in _loadout.grenades:
				nades += int(_loadout.grenades[id])
			var st := MatchManager.settings
			_stash_note.text = "Healing %d/%d   Plates %d/%d   Grenades %d/%d" % [heal, int(st.get("max_heal_items", 8)),
				plates, int(st.get("max_plates", 8)), nades, int(st.get("max_grenades", 3))]
			_utility_stash()


func _weapon_stash(slot: String) -> void:
	if slot == "primary":
		var tiers := Data.weapon_tiers(str(_loadout.primary))
		if tiers.size() > 1:
			var mk_row := UI.hbox(8)
			mk_row.add_child(UI.caption("Tier"))
			for mk in tiers:
				var m: int = mk
				var b := UI.button("Mk%d" % m, func(): _change(func(): _loadout.primary_mk = m))
				if int(_loadout.primary_mk) == m:
					b.theme_type_variation = "LimeButton"
				else:
					b.add_theme_color_override("font_color", _rarity_text(_mk_rarity(m)))
				mk_row.add_child(b)
			_stash.add_child(mk_row)
	var g := _grid(4)
	var cur := str(_loadout[slot])
	for id in Data.weapon_ids(slot):
		var w: Dictionary = Player.match_stats(Data.weapon(id, 1))
		var mk := int(_loadout.primary_mk) if slot == "primary" and id == cur else 1
		var t := _choice(Icons.gun(id, mk), _mk_rarity(mk) if id == cur else "common", Vector2(196, 104),
			str(w.get("class", "")).to_upper(), Data.display_name("weapons", id), id == cur, func():
				_loadout[slot] = id
				if slot == "primary":
					_loadout.primary_mk = Data.weapon_tiers(id)[0])
		t.tooltip_text = _gun_tip(w)
		var cell := UI.vbox(2)
		cell.add_child(t)
		cell.add_child(UI.label("%d dmg  •  %d rpm  •  %d mag" % [int(w.damage), int(w.rpm), int(w.get("mag", 0))], 13, UI.DIM))
		g.add_child(cell)


## Everything that can go in a utility slot. Left click / + puts it in the open slot
## (or adds one more if it's already there; if it sits in another slot the two swap).
## Right click / - takes one away; at zero the slot is empty.
func _utility_stash() -> void:
	var slots: Array = _loadout.get("slots", [])
	var here := str(slots[_util]) if _util < slots.size() else ""
	var top := UI.hbox(8)
	var empty := UI.button("Empty this slot", func(): _change(func(): _set_count(here, 0)))
	empty.disabled = here == ""
	top.add_child(empty)
	_stash.add_child(top)
	for group: Array in [["Healing", "heal"], ["Plates", "plate"], ["Grenades", "grenade"]]:
		_stash.add_child(UI.caption(str(group[0])))
		var g := _grid(4)
		var ids: Array = Data.grenade_ids() if group[1] == "grenade" else Data.item_ids().filter(
			func(i): return (str(Data.tables.consumables.items[i].kind) == "plate") == (group[1] == "plate"))
		for id: String in ids:
			g.add_child(_utility_cell(id, slots, here))


func _utility_cell(id: String, slots: Array, here: String) -> Control:
	var kind := Loadout.utility_kind(id, Data)
	var n := int(_loadout[kind].get(id, 0))
	var other := slots.find(id)
	var cell := UI.vbox(4)
	var count := str(n) if id == here else ""
	var text := Data.display_name(kind, id)
	if other >= 0 and id != here:
		text += "  · key %d" % (other + 3)
	var t := UI.tile(Icons.item(id), _item_rarity(id), Vector2(150, 96), count, text) as UI.Tile
	t.selected = id == here
	t.mouse_filter = MOUSE_FILTER_STOP
	t.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	t.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			if ev.button_index == MOUSE_BUTTON_LEFT:
				_change(func(): _put(id))
			elif ev.button_index == MOUSE_BUTTON_RIGHT and id == here:
				_change(func(): _set_count(id, n - 1)))
	t.tooltip_text = "Left click: put in slot %d / add one  •  Right click: remove one" % (_util + 3)
	cell.add_child(t)
	var pm := UI.hbox(4)
	var minus := UI.button("−", func(): _change(func(): _set_count(id, n - 1)))
	var plus := UI.button("+", func(): _change(func(): _put(id)))
	minus.disabled = id != here
	minus.size_flags_horizontal = SIZE_EXPAND_FILL
	plus.size_flags_horizontal = SIZE_EXPAND_FILL
	pm.add_child(minus)
	pm.add_child(plus)
	cell.add_child(pm)
	return cell


## Put `id` in the open utility slot: one more if it's already there, a swap if it's
## in another slot, otherwise it replaces what was there (starting at 1).
func _put(id: String) -> void:
	var slots: Array = _loadout.get("slots", []).duplicate()
	if _util >= slots.size():
		return
	var here := str(slots[_util])
	if here == id:
		_set_count(id, int(_loadout[Loadout.utility_kind(id, Data)].get(id, 0)) + 1)
		return
	var other := slots.find(id)
	if other >= 0:
		slots[other] = here
	else:
		if here != "":
			_set_count(here, 0)
		_set_count(id, 1)
	slots[_util] = id
	_loadout.slots = slots


func _set_count(id: String, n: int) -> void:
	var kind := Loadout.utility_kind(id, Data)
	if kind == "":
		return
	if n > 0:
		_loadout[kind][id] = n
	else:
		_loadout[kind].erase(id)


func _grid(cols: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	_stash.add_child(g)
	return g


func _choice(tex: Texture2D, rarity: String, sz: Vector2, count: String, text: String, on: bool, apply: Callable) -> UI.Tile:
	var t := UI.tile(tex, rarity, sz, count, text) as UI.Tile
	t.selected = on
	t.mouse_filter = MOUSE_FILTER_STOP
	t.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	t.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_change(apply))
	return t


# ---------------------------------------------------------------- labels and colours

func _gun_label(id: String, mk: int) -> String:
	return Data.display_name("weapons", id) + ("  Mk%d" % mk if Data.weapon_tiers(id).size() > 1 else "")


func _gun_tip(st: Dictionary) -> String:
	if st.is_empty():
		return ""
	return "%s (%s)\n%d damage, %d rpm, %d round magazine" % [st.get("name", ""), st.get("class", ""), int(st.get("damage", 0)), int(st.get("rpm", 0)), int(st.get("mag", 0))]


func _car_name(id: String) -> String:
	return str(Data.tables.vehicles.vehicles.get(id, {}).get("name", id)).replace(" (rental)", "")


## A readable text colour for a rarity (its tile colour, brightened).
func _rarity_text(r: String) -> Color:
	var c: Color = (UI.RARITY.get(r, UI.RARITY.none) as Array)[0]
	return c.lightened(0.45)


func _mk_rarity(mk: int) -> String:
	return "legendary" if mk >= 3 else ("rare" if mk == 2 else "common")


func _vest_rarity(id: String) -> String:
	match id:
		"none":
			return "none"
		"heavy", "bastion":
			return "legendary"
		"medium", "assault":
			return "rare"
	return "common"


func _item_rarity(id: String) -> String:
	if id.ends_with("_legendary"):
		return "legendary"
	if id.ends_with("_epic"):
		return "rare"
	return "common"
