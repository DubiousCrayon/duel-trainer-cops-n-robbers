extends Control
## Lobby: who's here, match settings (host edits, joiner sees them), how loadouts work,
## ready/start. Loadouts are chosen in the arena before each round (LoadoutPicker for the
## cop, RobberLoadout for the robber), not here.

var _players_box: VBoxContainer
var _settings_grid: GridContainer
var _ready_btn: Button
var _start_btn: Button
var _bot_row: HBoxContainer
var _bot_pick: OptionButton
var _bot_count_pick: OptionButton
var _bot_kit_row: HBoxContainer
var _bot_kit_pick: OptionButton
var _bot_kit_side := ""          # which side's kits the list holds
var _info: Label
var _loadout: Dictionary = {}
var _my_side := ""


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
	# How many: you against 1-5 AIs, all on the other side.
	var counts := []
	for n in range(1, Net.MAX_BOTS + 1):
		counts.append([str(n), "1 bot" if n == 1 else "%d bots" % n])
	_bot_count_pick = UI.options(counts, str(Settings.bot_count))
	_bot_count_pick.custom_minimum_size = Vector2(100, 0)
	_bot_count_pick.size_flags_horizontal = SIZE_SHRINK_END
	_bot_count_pick.item_selected.connect(func(_i): Net.set_bot_count(int(UI.selected_id(_bot_count_pick))))
	_bot_row.add_child(_bot_count_pick)
	left.add_child(_bot_row)
	# The AI's gear (bot matches only; a real opponent picks their own).
	_bot_kit_row = UI.hbox(8)
	_bot_kit_row.add_child(UI.caption("AI loadout"))
	_bot_kit_pick = OptionButton.new()
	_bot_kit_pick.size_flags_horizontal = SIZE_EXPAND_FILL
	_bot_kit_pick.item_selected.connect(func(i): Net.set_bot_kit(str(_bot_kit_pick.get_item_metadata(i))))
	_bot_kit_row.add_child(_bot_kit_pick)
	left.add_child(_bot_kit_row)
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

	# Right: how picking a loadout works.
	var right := UI.vbox(12)
	right.add_child(_how("Before every round", "You get %s seconds to choose your gear, then the fight starts."))
	right.add_child(_how("Cop", "Picks one of five police kits: Patrol Officer up to Captain. Click a card or press 1-5."))
	right.add_child(_how("Robber", "Builds their own loadout: gun and tier, sidearm, vest, getaway car, healing, plates and grenades, or one-click presets."))
	right.add_child(_how("Between rounds", "Your last pick or build is kept, so you can just wait for the timer."))
	var right_panel := UI.titled_panel("Loadouts", right)
	right_panel.custom_minimum_size = Vector2(340, 0)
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

	_my_side = Net.side_of(Net.my_id())
	_send_start_loadout()
	_build_settings()
	_refresh_players()


func _my_ready() -> bool:
	return bool(Net.players.get(Net.my_id(), {}).get("ready", false))


# ---------------------------------------------------------------- players

func _refresh_players() -> void:
	# Changed seats: start with that side's gear until the first round's pick.
	var side := Net.side_of(Net.my_id())
	if side != _my_side and Net.players.has(Net.my_id()):
		_my_side = side
		if Net.is_host() and side != "":
			Settings.last_side = side
			Settings.save()
		_send_start_loadout()
	UI.clear(_players_box)
	for s in Net.SIDES:
		_players_box.add_child(_seat(s, Net.seat_holder(s)))
	var unseated: Array = Net.players.keys().filter(func(id): return Net.side_of(id) == "")
	for id in unseated:
		var who := "You haven't" if id == Net.my_id() else "%s hasn't" % Net.player_name(id)
		_players_box.add_child(UI.label("%s picked a side yet: click an open seat." % who, 15, UI.WARN))

	var seated := side != ""
	_ready_btn.disabled = not seated
	_ready_btn.text = "PICK A SIDE" if not seated else ("NOT READY" if _my_ready() else "READY")
	_ready_btn.theme_type_variation = "" if _my_ready() or not seated else "LimeButton"
	_start_btn.visible = Net.is_host()
	# The AI can be added while nobody else has joined (it takes the open seat).
	_bot_row.visible = Net.is_host() and (Net.players.size() < 2 or Net.has_bot())
	for i in _bot_pick.item_count:
		if str(_bot_pick.get_item_metadata(i)) == Net.bot_difficulty():
			_bot_pick.select(i)
	_bot_count_pick.visible = Net.has_bot()
	for i in _bot_count_pick.item_count:
		if int(_bot_count_pick.get_item_metadata(i)) == maxi(1, Net.bot_count()):
			_bot_count_pick.select(i)
	_refresh_bot_kit()
	_start_btn.disabled = not MatchManager.can_start()
	_start_btn.text = "START MATCH" if Net.players.size() >= 2 else "START SOLO (TEST)"
	_info.text = "%s  ·  data %s%s  ·  pick a side, get ready, then the host starts" % [
		"You are hosting" if Net.is_host() else "Connected to the host",
		Data.fingerprint(), " (host's numbers)" if Data.using_host_tables else ""]


## The AI loadout list: "Random each round" plus the kits for the AI's side.
func _refresh_bot_kit() -> void:
	_bot_kit_row.visible = Net.is_host() and Net.has_bot()
	if not _bot_kit_row.visible:
		return
	var side := Net.side_of(Net.BOT_ID)
	if side != _bot_kit_side:
		_bot_kit_side = side
		_bot_kit_pick.clear()
		_bot_kit_pick.add_item("Random kit each round")
		_bot_kit_pick.set_item_metadata(0, "")
		for k: Dictionary in Data.kits(side):
			var tier := {"common": "", "rare": "  (rare)", "legendary": "  (legendary)"}
			_bot_kit_pick.add_item("%s%s" % [k.name, tier.get(str(k.get("rarity", "")), "")])
			_bot_kit_pick.set_item_metadata(_bot_kit_pick.item_count - 1, str(k.id))
	for i in _bot_kit_pick.item_count:
		if str(_bot_kit_pick.get_item_metadata(i)) == Net.bot_kit():
			_bot_kit_pick.select(i)


## Until the first round's pick: the cop's last police kit, or the robber's saved build.
func _send_start_loadout() -> void:
	var mine: Dictionary = Settings.custom_kit
	if Net.side_of(Net.my_id()) == "cop":
		mine = {}
		for k: Dictionary in Data.kits("cop"):
			if str(k.id) == str(Settings.last_kit.get("cop", "")) or mine.is_empty():
				mine = Data.kit_loadout(k)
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


## One seat: role badge, then who's in it (name, ready, kit) or an open seat to click.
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
	var fill := Control.new()
	fill.size_flags_horizontal = SIZE_EXPAND_FILL
	var mine := Net.side_of(Net.my_id()) == side
	var can_click := not mine and (id == 0 or Net.is_bot(id))
	if id == 0:
		top.add_child(UI.label("Open seat", 22, UI.DIM))
		top.add_child(fill)
		top.add_child(UI.lime_button("Play as %s" % side, func(): Net.request_side(side)))
		col.add_child(top)
		var hint := "Click to take it." if Net.side_of(Net.my_id()) == "" else "Click to switch to this side."
		if Net.players.size() < 2:
			hint += " Your opponent joins and takes the other seat, or add the AI below."
		col.add_child(UI.label(hint, 14, UI.DIM))
	else:
		var p: Dictionary = Net.players[id]
		var title := str(p.name)
		if Net.is_bot(id) and Net.bot_count() > 1:
			title = "%d × %s" % [Net.bot_count(), Data.tables.get("bots", {}).get("names", {}).get(str(p.get("bot", "")), "Bot")]
		top.add_child(UI.heading(title, 26))
		var tags := []
		if id == 1:
			tags.append("host")
		if id == Net.my_id():
			tags.append("you")
		if Net.is_bot(id):
			tags.append("AI")
		if not tags.is_empty():
			top.add_child(UI.label("(" + ", ".join(tags) + ")", 15, UI.DIM))
		top.add_child(fill)
		if can_click:
			top.add_child(UI.button("Swap sides", func(): Net.request_side(side)))
		top.add_child(UI.label("READY" if p.ready else "NOT READY", 16, UI.LIME if p.ready else UI.WARN))
		col.add_child(top)
		var sum := UI.label(Loadout.summary(p.get("loadout", {}), Data), 13, UI.DIM)
		sum.autowrap_mode = TextServer.AUTOWRAP_WORD
		col.add_child(sum)
	var pan := UI.panel(col, 12)
	if can_click:
		pan.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		pan.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				Net.request_side(side))
	if id != 0 and id == Net.my_id():
		var sb := (pan.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
		sb.border_color = Color(UI.LIME, 0.6)
		sb.border_width_left = 3
		pan.add_theme_stylebox_override("panel", sb)
	return pan


# ---------------------------------------------------------------- settings

func _on_settings_changed() -> void:
	_update_how()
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


# ---------------------------------------------------------------- loadouts

var _how_labels: Array[Label] = []


func _how(title: String, body: String) -> Control:
	var v := UI.vbox(2)
	v.add_child(UI.heading(title, 20, UI.LIME))
	var l := UI.label(body, 15, UI.DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.set_meta("template", body)
	_how_labels.append(l)
	v.add_child(l)
	_update_how()
	return v


func _update_how() -> void:
	for l in _how_labels:
		var t: String = l.get_meta("template")
		l.text = t % int(MatchManager.settings.get("pre_round_countdown_s", 10)) if "%s" in t else t
