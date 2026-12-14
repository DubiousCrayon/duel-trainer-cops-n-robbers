class_name LoadoutPicker
extends Control
## "Select equipment": shown during the countdown before each round. One card per kit
## for your side (data/kits.json) plus your Custom kit from the lobby. Each card shows
## the primary and pistol (with magazine size), the vest (armour segments), the car and
## up to four items with counts, tinted by rarity. Click a card or its CONFIRM button,
## or press 1-6. When the countdown ends you fight with the selected card; your pick is
## remembered for the next round and the next match.

const CARD_W := 232.0
const LOCK_BEFORE_END_S := 0.35   # last moment a pick still reaches the host in time

var side := "cop"
var _cards: Array[Dictionary] = []    # {id, name, rarity, loadout}
var _card_nodes: Array[Control] = []
var _buttons: Array[Button] = []
var _selected := ""
var _dev_kit := ""        # --dev-kit=<id>: picked at the last moment (lag test)
var _timer_label: Label
var _bar: ColorRect
var _total := 5.0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	mouse_filter = MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.05, 0.06, 0.78)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	dim.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(dim)
	var word := UI.heading("ROUND %d" % maxi(1, MatchManager.round_number), 300, Color(1, 1, 1, 0.04))
	word.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
	word.position = Vector2(40, -260)
	word.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(word)

	var col := UI.vbox(18)
	var head := UI.hbox(24)
	var title_col := UI.vbox(0)
	title_col.add_child(UI.heading("Select equipment", 52))
	var sub := UI.label("%s  •  click a card or press 1-%d" % ["Police" if side == "cop" else "Robbers", 0], 17, UI.DIM)
	title_col.add_child(sub)
	head.add_child(title_col)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(spacer)
	_timer_label = UI.heading("5", 64, UI.LIME)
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

	var row := UI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_build_cards()
	for i in _cards.size():
		var card := _card(i)
		row.add_child(card)
		_card_nodes.append(card)
	col.add_child(row)
	sub.text = "%s  •  click a card or press 1-%d  •  fight with the highlighted kit when the timer ends" % [
		"Police" if side == "cop" else "Robbers", _cards.size()]
	add_child(UI.margins(col, 44))
	_total = maxf(0.5, float(MatchManager.settings.get("pre_round_countdown_s", 5)))
	_choose_initial()


func _build_cards() -> void:
	for k: Dictionary in Data.kits(side):
		_cards.append({id = str(k.id), name = str(k.name), rarity = str(k.get("rarity", "common")), loadout = Data.kit_loadout(k)})
	var custom: Dictionary = Settings.custom_kit
	if custom.is_empty():
		custom = Net.players.get(Net.my_id(), {}).get("loadout", {})
	if custom.is_empty():
		custom = Loadout.default_loadout(Data)
	var mk := int(custom.get("primary_mk", 1))
	_cards.append({id = "custom", name = "Custom", rarity = "legendary" if mk >= 3 else ("rare" if mk == 2 else "common"), loadout = custom})


## Start on the kit you picked last time (else the first card). In automated tests that
## set guns on the command line, keep the lobby's kit.
func _choose_initial() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dev-kit="):
			_dev_kit = a.trim_prefix("--dev-kit=")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dev-guns=") or a.begins_with("--dev-nades="):
			_highlight("custom")
			return
	var last := str(Settings.last_kit.get(side, ""))
	for c in _cards:
		if c.id == last:
			_pick(last, false)
			return
	_pick(_cards[0].id, false)


func _process(_delta: float) -> void:
	var t := maxf(0.0, MatchManager.time_left)
	_timer_label.text = str(int(ceil(t)))
	_bar.size.x = (_bar.get_parent() as Control).size.x * clampf(t / _total, 0.0, 1.0)
	var locked := t <= LOCK_BEFORE_END_S
	if _dev_kit != "" and t <= LOCK_BEFORE_END_S + 0.1:   # test: pick just before the lock
		_pick(_dev_kit, false)
		_dev_kit = ""
	for b in _buttons:
		b.disabled = locked


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var n: int = (event as InputEventKey).physical_keycode - KEY_1
		if n >= 0 and n < _cards.size():
			_pick(_cards[n].id, true)
			get_viewport().set_input_as_handled()


func _pick(id: String, remember: bool) -> void:
	if MatchManager.time_left <= LOCK_BEFORE_END_S and MatchManager.time_left >= 0.0 and remember:
		return
	for c in _cards:
		if c.id == id:
			Net.set_loadout(c.loadout)
	_highlight(id)
	if remember:
		Settings.last_kit[side] = id
		Settings.save()


func _highlight(id: String) -> void:
	_selected = id
	for i in _cards.size():
		var on: bool = _cards[i].id == id
		var b := _buttons[i]
		b.text = "SELECTED" if on else "CONFIRM"
		b.theme_type_variation = "LimeButton"
		var style_owner := _card_nodes[i] as PanelContainer
		var sb := (style_owner.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
		sb.border_color = UI.LIME if on else UI.PANEL_EDGE
		var w := 3 if on else 1
		sb.border_width_left = w
		sb.border_width_right = w
		sb.border_width_top = w
		sb.border_width_bottom = w
		style_owner.add_theme_stylebox_override("panel", sb)
		if on:
			b.add_theme_stylebox_override("normal", UI._box(Color(0.97, 0.97, 0.95), 16, 10))
		else:
			b.remove_theme_stylebox_override("normal")


# ---------------------------------------------------------------- one card

func _card(i: int) -> Control:
	var c: Dictionary = _cards[i]
	var lo: Dictionary = c.loadout
	var rarity: String = c.rarity
	var col := UI.vbox(8)
	var title := UI.heading(c.name, 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var w := CARD_W - 16.0
	# Primary and pistol, with magazine size.
	var pid := str(lo.get("primary", ""))
	var mk := int(lo.get("primary_mk", 1))
	var pstats: Dictionary = Data.weapon(pid, mk) if pid != "" else {}
	var prim := UI.tile(Icons.gun(pid, mk), rarity, Vector2(w, 104), str(int(pstats.get("mag", 0))), _weapon_label(pid, mk))
	(prim as UI.Tile).ammo = true
	prim.tooltip_text = _weapon_tip(pstats)
	col.add_child(prim)
	var sid := str(lo.get("secondary", ""))
	var sstats: Dictionary = Data.weapon(sid, 1) if sid != "" else {}
	var sec := UI.tile(Icons.gun(sid, 1), rarity, Vector2(w, 84), str(int(sstats.get("mag", 0))), Data.display_name("weapons", sid))
	(sec as UI.Tile).ammo = true
	sec.tooltip_text = _weapon_tip(sstats)
	col.add_child(sec)
	# Vest and car.
	var pair := UI.hbox(8)
	var vid := str(lo.get("vest", "none"))
	var prot := int(Data.tables.armor.vests.get(vid, {}).get("protection", 0))
	var vest := UI.tile(Icons.vest(vid), rarity if vid != "none" else "none", Vector2((w - 8) * 0.5, 104), "", Data.display_name("vests", vid)) as UI.Tile
	vest.bar = Vector2(prot / 25, maxi(1, prot / 25)) if prot > 0 else Vector2(-1, 0)
	vest.tooltip_text = "%s vest: %d armour" % [Data.display_name("vests", vid), prot]
	pair.add_child(vest)
	var car_id := str(lo.get("vehicle", ""))
	var car := UI.tile(Icons.car(car_id, side == "cop"), rarity, Vector2((w - 8) * 0.5, 104), "", "")
	var v: Dictionary = Data.tables.vehicles.vehicles.get(car_id, {})
	car.tooltip_text = "%s\nspeed %s  accel %s  handling %s" % [v.get("name", car_id), v.get("top_speed", "?"), v.get("acceleration", "?"), v.get("handling", "?")]
	pair.add_child(car)
	col.add_child(pair)
	# Items: up to four tiles with counts (heals and plates first, then grenades).
	var items := UI.hbox(6)
	var entries := []
	for id in lo.get("items", {}):
		if int(lo.items[id]) > 0:
			entries.append(["items", id, int(lo.items[id])])
	for id in lo.get("grenades", {}):
		if int(lo.grenades[id]) > 0:
			entries.append(["grenades", id, int(lo.grenades[id])])
	var tw := (w - 18) / 4.0
	for k in 4:
		if k < entries.size():
			var e: Array = entries[k]
			var t := UI.tile(Icons.item(e[1]), _item_rarity(e[1], rarity), Vector2(tw, tw), str(e[2]))
			t.tooltip_text = "%s x%d" % [Data.display_name(e[0], e[1]), e[2]]
			items.add_child(t)
		else:
			items.add_child(UI.tile(null, "none", Vector2(tw, tw)))
	col.add_child(items)
	if entries.size() > 4:
		col.add_child(UI.label("+ " + ", ".join(entries.slice(4).map(func(e): return "%s x%d" % [Data.display_name(e[0], e[1]), e[2]])), 13, UI.DIM))
	var price := UI.label("Free" if c.id != "custom" else "Your lobby kit", 16, UI.TEXT)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(price)
	var key := UI.label("[%d]" % (i + 1), 13, UI.DIM)
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var btn := UI.lime_button("Confirm", func(): _pick(c.id, true))
	_buttons.append(btn)
	col.add_child(btn)
	col.add_child(key)
	var p := UI.panel(col, 8)
	p.custom_minimum_size = Vector2(CARD_W, 0)
	p.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_pick(c.id, true))
	return p


func _weapon_label(id: String, mk: int) -> String:
	if id == "":
		return ""
	var tiers := Data.weapon_tiers(id)
	return Data.display_name("weapons", id) + ("  Mk%d" % mk if tiers.size() > 1 else "")


func _weapon_tip(st: Dictionary) -> String:
	if st.is_empty():
		return ""
	return "%s (%s)\n%d damage, %d rpm, %d round magazine" % [st.get("name", ""), st.get("class", ""), int(st.get("damage", 0)), int(st.get("rpm", 0)), int(st.get("mag", 0))]


func _item_rarity(id: String, card: String) -> String:
	if id.ends_with("_legendary"):
		return "legendary"
	if id.ends_with("_epic"):
		return "rare"
	return card if card == "common" else "common"
