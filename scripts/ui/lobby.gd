extends Control
## Lobby: who's here, match settings (host edits, joiner sees them), loadout picker, ready/start.

var _players_box: VBoxContainer
var _settings_grid: GridContainer
var _loadout_grid: GridContainer
var _ready_btn: Button
var _start_btn: Button
var _bot_row: HBoxContainer
var _bot_pick: OptionButton
var _info: Label
var _loadout: Dictionary = {}
var _building := false
var _kit_preview: HBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	add_child(UI.backdrop("Lobby"))
	var page := UI.vbox(16)

	# Top bar: title, who's hosting, leave.
	var top := UI.hbox(16)
	var title_col := UI.vbox(0)
	title_col.add_child(UI.heading("Lobby", 56))
	_info = UI.label("", 15, UI.DIM)
	title_col.add_child(_info)
	top.add_child(title_col)
	var fill := Control.new()
	fill.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(fill)
	var leave := UI.button("Leave", func(): Net.leave())
	leave.size_flags_vertical = SIZE_SHRINK_CENTER
	top.add_child(leave)
	page.add_child(top)

	var cols := UI.hbox(16)
	cols.size_flags_vertical = SIZE_EXPAND_FILL

	# Left: the two seats (cop and robber), the AI picker.
	var left := UI.vbox(12)
	_players_box = UI.vbox(10)
	left.add_child(_players_box)
	_bot_row = UI.hbox(8)
	_bot_row.add_child(UI.caption("AI opponent"))
	_bot_pick = UI.options([["", "Off"], ["easy", "Easy"], ["normal", "Normal"], ["hard", "Hard"],
		["expert", "Expert (drives)"]], Net.bot_difficulty())
	_bot_pick.size_flags_horizontal = SIZE_EXPAND_FILL
	_bot_pick.item_selected.connect(func(_i): Net.set_bot(UI.selected_id(_bot_pick)))
	_bot_row.add_child(_bot_pick)
	left.add_child(_bot_row)
	var left_panel := UI.titled_panel("Players", left)
	left_panel.custom_minimum_size = Vector2(430, 0)
	cols.add_child(left_panel)

	# Middle: match settings.
	var mid_scroll := ScrollContainer.new()
	mid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_grid = GridContainer.new()
	_settings_grid.columns = 2
	_settings_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	_settings_grid.add_theme_constant_override("h_separation", 16)
	_settings_grid.add_theme_constant_override("v_separation", 6)
	mid_scroll.add_child(_settings_grid)
	var mid_panel := UI.titled_panel("Match settings", mid_scroll)
	mid_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	cols.add_child(mid_panel)

	# Right: the custom kit (the last card in the pick before each round).
	var right := UI.vbox(10)
	right.add_child(UI.label("Before every round you get 5 seconds to pick a kit. This one is the \"Custom\" card.", 14, UI.DIM))
	(right.get_child(0) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD
	_kit_preview = UI.hbox(6)
	right.add_child(_kit_preview)
	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_loadout_grid = GridContainer.new()
	_loadout_grid.columns = 2
	_loadout_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	_loadout_grid.add_theme_constant_override("h_separation", 12)
	_loadout_grid.add_theme_constant_override("v_separation", 6)
	right_scroll.add_child(_loadout_grid)
	right.add_child(right_scroll)
	var right_panel := UI.titled_panel("Custom kit", right)
	right_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	cols.add_child(right_panel)
	page.add_child(cols)

	# Bottom bar: ready / start.
	var bottom := UI.hbox(12)
	var fill2 := Control.new()
	fill2.size_flags_horizontal = SIZE_EXPAND_FILL
	bottom.add_child(fill2)
	_ready_btn = UI.button("Ready", func(): Net.set_ready(not _my_ready()))
	_ready_btn.custom_minimum_size = Vector2(220, 52)
	bottom.add_child(_ready_btn)
	_start_btn = UI.lime_button("Start match", func(): MatchManager.start_match())
	_start_btn.custom_minimum_size = Vector2(260, 52)
	bottom.add_child(_start_btn)
	page.add_child(bottom)
	add_child(UI.margins(page, 32))

	Net.players_changed.connect(_refresh_players)
	MatchManager.settings_changed.connect(_on_settings_changed)
	Data.tables_changed.connect(_build_loadout)

	var mine: Dictionary = Settings.custom_kit
	if mine.is_empty():
		mine = Net.players.get(Net.my_id(), {}).get("loadout", {})
	_loadout = mine.duplicate(true) if not mine.is_empty() else Loadout.default_loadout(Data)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dev-nades="):   # automated tests: pick grenades
			_loadout.grenades = {}
			for part in a.trim_prefix("--dev-nades=").split("+"):
				var p := part.split(":")
				_loadout.grenades[p[0]] = int(p[1])
		elif a.begins_with("--dev-guns="):  # automated tests: primary+secondary ids
			var g := a.trim_prefix("--dev-guns=").split("+")
			_loadout.primary = g[0]
			if g.size() > 1:
				_loadout.secondary = g[1]
	Net.set_loadout.call_deferred(_loadout)
	_build_settings()
	_build_loadout()
	_refresh_players()


func _my_ready() -> bool:
	return bool(Net.players.get(Net.my_id(), {}).get("ready", false))


# ---------------------------------------------------------------- players

func _refresh_players() -> void:
	UI.clear(_players_box)
	var ids: Array = Net.players.keys()
	ids.sort()
	for i in 2:
		var side := "cop" if i == 0 else "robber"
		_players_box.add_child(_seat(side, ids[i] if i < ids.size() else 0))

	_ready_btn.text = "NOT READY" if _my_ready() else "READY"
	_ready_btn.theme_type_variation = "" if _my_ready() else "LimeButton"
	_start_btn.visible = Net.is_host()
	# The AI can be added while nobody else has joined (it takes the second seat).
	_bot_row.visible = Net.is_host() and (Net.players.size() < 2 or Net.has_bot())
	for i in _bot_pick.item_count:
		if str(_bot_pick.get_item_metadata(i)) == Net.bot_difficulty():
			_bot_pick.select(i)
	_start_btn.disabled = not MatchManager.can_start()
	_start_btn.text = "START MATCH" if Net.players.size() >= 2 else "START SOLO (TEST)"
	_info.text = "%s  ·  data %s%s  ·  everyone must be ready, then the host starts" % [
		"You are hosting" if Net.is_host() else "Connected to the host",
		Data.fingerprint(), " (host's numbers)" if Data.using_host_tables else ""]


## One seat: role badge, name, ready state and the kit they'll start with.
func _seat(side: String, id: int) -> Control:
	var col := UI.vbox(4)
	var top := UI.hbox(10)
	var badge := UI.label(" %s " % ("COP" if side == "cop" else "ROBBER"), 15, Color.WHITE)
	badge.add_theme_font_override("font", UI.font(700, true))
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(0.2, 0.36, 0.75) if side == "cop" else Color(0.72, 0.22, 0.18)
	bs.content_margin_left = 6
	bs.content_margin_right = 6
	badge.add_theme_stylebox_override("normal", bs)
	top.add_child(badge)
	if id == 0:
		top.add_child(UI.label("Empty seat", 22, UI.DIM))
		col.add_child(top)
		col.add_child(UI.label("Waiting for your opponent to join... or add the AI below.", 14, UI.DIM))
		return UI.panel(col, 12)
	var p: Dictionary = Net.players[id]
	var name_l := UI.heading(str(p.name), 26)
	top.add_child(name_l)
	var tags := []
	if id == 1:
		tags.append("host")
	if id == Net.my_id():
		tags.append("you")
	if Net.is_bot(id):
		tags.append("AI")
	if not tags.is_empty():
		top.add_child(UI.label("(" + ", ".join(tags) + ")", 15, UI.DIM))
	var fill := Control.new()
	fill.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(fill)
	top.add_child(UI.label("READY" if p.ready else "NOT READY", 16, UI.LIME if p.ready else UI.WARN))
	col.add_child(top)
	var sum := UI.label(Loadout.summary(p.get("loadout", {}), Data), 13, UI.DIM)
	sum.autowrap_mode = TextServer.AUTOWRAP_WORD
	col.add_child(sum)
	var pan := UI.panel(col, 12)
	if id == Net.my_id():
		var sb := (pan.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
		sb.border_color = Color(UI.LIME, 0.6)
		sb.border_width_left = 3
		pan.add_theme_stylebox_override("panel", sb)
	return pan


# ---------------------------------------------------------------- settings

func _on_settings_changed() -> void:
	if Net.is_host():
		return   # host's controls already show the new values
	_build_settings()
	# limits may have changed; re-send so the host re-checks our loadout
	Net.set_loadout(_loadout)


func _build_settings() -> void:
	UI.clear(_settings_grid)
	var editable := Net.is_host()
	for entry in Data.match_schema():
		var key: String = entry.key
		var value = MatchManager.settings.get(key)
		_settings_grid.add_child(UI.label(entry.label, 16))
		if not editable:
			_settings_grid.add_child(UI.label(_value_text(entry, value), 16, Color(0.9, 0.9, 0.6)))
			continue
		match str(entry.type):
			"int", "float":
				var s := UI.spin(float(entry.get("min", 0)), float(entry.get("max", 9999)), float(value), float(entry.get("step", 1)))
				s.value_changed.connect(func(v): MatchManager.set_setting(key, v); _revalidate_after_settings())
				_settings_grid.add_child(s)
			"bool":
				var c := CheckBox.new()
				c.button_pressed = bool(value)
				c.toggled.connect(func(on): MatchManager.set_setting(key, on); _revalidate_after_settings())
				_settings_grid.add_child(c)
			"enum":
				var items := []
				for i in entry.options.size():
					items.append([entry.options[i], entry.get("option_labels", entry.options)[i]])
				var o := UI.options(items, str(value))
				o.item_selected.connect(func(_i): MatchManager.set_setting(key, UI.selected_id(o)))
				_settings_grid.add_child(o)


func _value_text(entry: Dictionary, value) -> String:
	match str(entry.type):
		"int":
			return str(int(value))
		"bool":
			return "Yes" if value else "No"
		"enum":
			var idx: int = entry.options.find(value)
			return str(entry.get("option_labels", entry.options)[idx]) if idx >= 0 else str(value)
	return str(value)


func _revalidate_after_settings() -> void:
	# Host changed a limit: re-check both loadouts against it.
	for id in Net.players:
		Net._apply_loadout(id, Net.players[id].get("loadout", {}))


# ---------------------------------------------------------------- loadout

func _build_loadout() -> void:
	_building = true
	UI.clear(_loadout_grid)

	_add_choice("Primary", _weapon_items("primary"), _loadout.primary, func(id):
		_loadout.primary = id
		_loadout.primary_mk = Data.weapon_tiers(id)[0]
		_build_loadout.call_deferred())
	var mk_items := []
	for mk in Data.weapon_tiers(_loadout.primary):
		mk_items.append([str(mk), "Mk%d" % mk])
	_add_choice("Primary tier", mk_items, str(_loadout.primary_mk), func(id): _loadout.primary_mk = int(id))
	_add_choice("Secondary", _weapon_items("secondary"), _loadout.secondary, func(id): _loadout.secondary = id)
	var vests := []
	for id in Data.vest_ids():
		vests.append([id, "%s (%d)" % [Data.display_name("vests", id), int(Data.tables.armor.vests[id].protection)]])
	_add_choice("Vest", vests, _loadout.vest, func(id): _loadout.vest = id)
	var cars := []
	for id in Data.vehicle_ids():
		var v: Dictionary = Data.tables.vehicles.vehicles[id]
		cars.append([id, "%s  (spd %d / acc %d / hnd %d)" % [v.name, v.top_speed, v.acceleration, v.handling]])
	_add_choice("Car", cars, _loadout.vehicle, func(id): _loadout.vehicle = id)

	for id in Data.item_ids():
		_add_count(Data.display_name("items", id), _loadout.items, id)
	for id in Data.grenade_ids():
		_add_count(Data.display_name("grenades", id), _loadout.grenades, id)
	_building = false
	_update_preview()


func _weapon_items(slot: String) -> Array:
	var out := []
	for id in Data.weapon_ids(slot):
		var w: Dictionary = Data.tables.weapons.weapons[id]
		out.append([id, "%s  (%s, %d dmg, %d rpm)" % [w.name, w["class"], int(w.damage), int(w.rpm)]])
	return out


func _add_choice(text: String, items: Array, selected: String, on_pick: Callable) -> void:
	_loadout_grid.add_child(UI.label(text))
	var o := UI.options(items, selected)
	o.item_selected.connect(func(_i):
		on_pick.call(UI.selected_id(o))
		_send_loadout())
	_loadout_grid.add_child(o)


func _add_count(text: String, bucket: Dictionary, id: String) -> void:
	_loadout_grid.add_child(UI.label(text))
	var s := UI.spin(0, 30, int(bucket.get(id, 0)))
	s.value_changed.connect(func(v):
		bucket[id] = int(v)
		_send_loadout())
	_loadout_grid.add_child(s)


func _send_loadout() -> void:
	if not _building:
		Settings.custom_kit = _loadout.duplicate(true)
		Settings.save()
		Net.set_loadout(_loadout)
		_update_preview()


## Tiles for the custom kit: primary, pistol, vest, car.
func _update_preview() -> void:
	if _kit_preview == null:
		return
	UI.clear(_kit_preview)
	var mk := int(_loadout.get("primary_mk", 1))
	var rarity := "legendary" if mk >= 3 else ("rare" if mk == 2 else "common")
	_kit_preview.add_child(UI.tile(Icons.gun(str(_loadout.primary), mk), rarity, Vector2(150, 70)))
	_kit_preview.add_child(UI.tile(Icons.gun(str(_loadout.secondary), 1), rarity, Vector2(90, 70)))
	_kit_preview.add_child(UI.tile(Icons.vest(str(_loadout.vest)), rarity, Vector2(70, 70)))
	_kit_preview.add_child(UI.tile(Icons.car(str(_loadout.vehicle), Net.side_of(Net.my_id()) == "cop"), rarity, Vector2(100, 70)))
