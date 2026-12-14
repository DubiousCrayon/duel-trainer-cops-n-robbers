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


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)

	var cols := UI.hbox(18)
	margin.add_child(cols)

	# Left: players + buttons
	var left := UI.vbox(10)
	left.custom_minimum_size = Vector2(420, 0)
	left.add_child(UI.label("Lobby", 32))
	_info = UI.label("", 14, Color(0.6, 0.6, 0.6))
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	left.add_child(_info)
	_players_box = UI.vbox(8)
	left.add_child(UI.panel(_players_box, 12))
	_ready_btn = UI.button("Ready", func(): Net.set_ready(not _my_ready()))
	left.add_child(_ready_btn)
	_start_btn = UI.button("Start match", func(): MatchManager.start_match())
	left.add_child(_start_btn)
	_bot_row = UI.hbox()
	_bot_row.add_child(UI.label("AI opponent"))
	_bot_pick = UI.options([["", "Off"], ["easy", "Easy"], ["normal", "Normal"], ["hard", "Hard"],
		["expert", "Expert (drives)"]], Net.bot_difficulty())
	_bot_pick.size_flags_horizontal = SIZE_EXPAND_FILL
	_bot_pick.item_selected.connect(func(_i): Net.set_bot(UI.selected_id(_bot_pick)))
	_bot_row.add_child(_bot_pick)
	left.add_child(_bot_row)
	left.add_child(UI.button("Leave", func(): Net.leave()))
	cols.add_child(left)

	# Middle: match settings
	var mid := UI.vbox(10)
	mid.size_flags_horizontal = SIZE_EXPAND_FILL
	mid.add_child(UI.label("Match settings", 24))
	var mid_scroll := ScrollContainer.new()
	mid_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	mid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_grid = GridContainer.new()
	_settings_grid.columns = 2
	_settings_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	_settings_grid.add_theme_constant_override("h_separation", 16)
	mid_scroll.add_child(_settings_grid)
	mid.add_child(mid_scroll)
	cols.add_child(mid)

	# Right: loadout
	var right := UI.vbox(10)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	right.add_child(UI.label("Your loadout", 24))
	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_loadout_grid = GridContainer.new()
	_loadout_grid.columns = 2
	_loadout_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	_loadout_grid.add_theme_constant_override("h_separation", 16)
	right_scroll.add_child(_loadout_grid)
	right.add_child(right_scroll)
	cols.add_child(right)

	Net.players_changed.connect(_refresh_players)
	MatchManager.settings_changed.connect(_on_settings_changed)
	Data.tables_changed.connect(_build_loadout)

	var mine: Dictionary = Net.players.get(Net.my_id(), {}).get("loadout", {})
	_loadout = mine if not mine.is_empty() else Loadout.default_loadout(Data)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dev-nades="):   # automated tests: pick grenades
			_loadout.grenades = {}
			for part in a.trim_prefix("--dev-nades=").split("+"):
				var p := part.split(":")
				_loadout.grenades[p[0]] = int(p[1])
			Net.set_loadout.call_deferred(_loadout)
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
	for id in Net.players:
		var p: Dictionary = Net.players[id]
		var row := UI.vbox(2)
		var tag := " (host)" if id == 1 else ""
		var you := " - you" if id == Net.my_id() else ""
		var ready_txt := "READY" if p.ready else "not ready"
		var col := Color(0.4, 1.0, 0.5) if p.ready else Color(1.0, 0.7, 0.4)
		var top := UI.hbox()
		top.add_child(UI.label("%s%s%s" % [p.name, tag, you], 20))
		top.add_child(UI.label(ready_txt, 16, col))
		row.add_child(top)
		row.add_child(UI.label(Loadout.summary(p.get("loadout", {}), Data), 13, Color(0.75, 0.75, 0.75)))
		_players_box.add_child(row)
	if Net.players.size() < 2:
		_players_box.add_child(UI.label("Waiting for your opponent to join... or add the AI below.", 16, Color(0.6, 0.6, 0.6)))

	_ready_btn.text = "Not ready" if _my_ready() else "Ready"
	_start_btn.visible = Net.is_host()
	# The AI can be added while nobody else has joined (it takes the second seat).
	_bot_row.visible = Net.is_host() and (Net.players.size() < 2 or Net.has_bot())
	for i in _bot_pick.item_count:
		if str(_bot_pick.get_item_metadata(i)) == Net.bot_difficulty():
			_bot_pick.select(i)
	_start_btn.disabled = not MatchManager.can_start()
	_start_btn.text = "Start match" if Net.players.size() >= 2 else "Start solo (test)"
	_info.text = "%s. Data %s%s. Everyone must be ready before the host can start." % [
		"You are hosting" if Net.is_host() else "Connected to host",
		Data.fingerprint(), " (host's numbers)" if Data.using_host_tables else ""]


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
		Net.set_loadout(_loadout)
