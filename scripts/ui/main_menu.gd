extends Control
## Title screen. Left: the game's name, your name, and what you can do: practise
## against the AI, host a duel for your opponent, join theirs, settings, quit. Right:
## the cop and the robber by their cars (MenuStage).

signal open_settings

var status_message := ""
var _name: LineEdit
var _ai_level: OptionButton
var _ai_count: OptionButton
var _host_port: SpinBox
var _address: LineEdit
var _join_port: SpinBox
var _join_box: Control
var _host_box: Control
var _status: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	add_child(UI.backdrop(""))
	var stage := MenuStage.new()
	stage.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(stage)
	# Darken the left side so the menu reads over the picture.
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.05, 0.05, 0.06, 0.96))
	g.set_color(1, Color(0.05, 0.05, 0.06, 0.0))
	g.add_point(0.45, Color(0.05, 0.05, 0.06, 0.88))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
	shade.anchor_right = 0.62
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)

	var col := UI.vbox(6)
	col.custom_minimum_size = Vector2(480, 0)
	col.size_flags_horizontal = SIZE_SHRINK_BEGIN
	col.size_flags_vertical = SIZE_SHRINK_BEGIN
	var title := UI.vbox(-22)
	title.add_child(UI.heading("Cops & Robbers", 80))
	title.add_child(UI.heading("Combat Trainer", 40, UI.LIME))
	col.add_child(title)
	col.add_child(_gap(14))
	col.add_child(_modes_tag())
	col.add_child(_gap(18))

	col.add_child(UI.caption("Your name"))
	_name = LineEdit.new()
	_name.text = Settings.player_name
	_name.max_length = 20
	_name.custom_minimum_size = Vector2(0, 40)
	_name.text_changed.connect(func(_t): _remember())
	col.add_child(_name)
	col.add_child(_gap(14))

	# Practice: the main button, with the AI's difficulty next to it.
	var ai_row := UI.hbox(8)
	var practice := UI.lime_button("Practice vs AI", _on_practice)
	practice.size_flags_horizontal = SIZE_EXPAND_FILL
	practice.custom_minimum_size = Vector2(0, 54)
	practice.add_theme_font_size_override("font_size", 24)
	ai_row.add_child(practice)
	_ai_level = UI.options([["easy", "Easy"], ["normal", "Normal"], ["hard", "Hard"], ["expert", "Expert"]], "normal")
	_ai_level.custom_minimum_size = Vector2(150, 54)
	_ai_level.size_flags_horizontal = SIZE_SHRINK_END
	_ai_level.tooltip_text = "How good the AI is at shooting and driving. Every level drives and rams; higher levels predict your dodges better."
	ai_row.add_child(_ai_level)
	var counts := []
	for n in range(1, Net.MAX_BOTS + 1):
		counts.append([str(n), "1 bot" if n == 1 else "%d bots" % n])
	_ai_count = UI.options(counts, str(Settings.bot_count))
	_ai_count.custom_minimum_size = Vector2(110, 54)
	_ai_count.size_flags_horizontal = SIZE_SHRINK_END
	_ai_count.tooltip_text = "How many AIs you fight at once (all on the other side)."
	ai_row.add_child(_ai_count)
	col.add_child(ai_row)
	col.add_child(_gap(8))

	col.add_child(UI.menu_button("Host a duel", func(): _toggle(_host_box)))
	_host_box = _host_panel()
	col.add_child(_host_box)
	col.add_child(UI.menu_button("Join a duel", func(): _toggle(_join_box)))
	_join_box = _join_panel()
	col.add_child(_join_box)
	col.add_child(UI.menu_button("Settings & keys", func(): open_settings.emit()))
	col.add_child(UI.menu_button("Quit", func(): get_tree().quit()))

	_status = UI.label(status_message, 16, UI.WARN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	col.add_child(_status)

	var holder := UI.margins(col, 0)
	holder.add_theme_constant_override("margin_left", 72)
	holder.add_theme_constant_override("margin_top", 56)
	add_child(holder)
	var foot := UI.label("v%s  ·  data %s  ·  a private trainer: original art, no store, everything free" % [
		ProjectSettings.get_setting("application/config/version"), Data.fingerprint()], 13, Color(1, 1, 1, 0.35))
	foot.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
	foot.position = Vector2(72, -36)
	add_child(foot)


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _toggle(box: Control) -> void:
	var show := not box.visible
	_host_box.visible = false
	_join_box.visible = false
	box.visible = show


func _host_panel() -> Control:
	var v := UI.vbox(8)
	v.add_child(UI.label("Your opponent joins with your IP address (e.g. your Tailscale IP) and this port.", 15, UI.DIM))
	var row := UI.hbox(8)
	row.add_child(UI.caption("Port"))
	_host_port = UI.spin(1024, 65535, Settings.last_port)
	row.add_child(_host_port)
	var go := UI.lime_button("Host", _on_host)
	go.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(go)
	v.add_child(row)
	var p := UI.panel(v, 14)
	p.visible = false
	return p


func _join_panel() -> Control:
	var v := UI.vbox(8)
	v.add_child(UI.caption("Host's address"))
	var row := UI.hbox(8)
	_address = LineEdit.new()
	_address.text = Settings.last_address
	_address.placeholder_text = "e.g. 100.x.y.z"
	_address.size_flags_horizontal = SIZE_EXPAND_FILL
	_address.text_submitted.connect(func(_t): _on_join())
	row.add_child(_address)
	_join_port = UI.spin(1024, 65535, Settings.last_port)
	row.add_child(_join_port)
	v.add_child(row)
	v.add_child(UI.lime_button("Connect", _on_join))
	var p := UI.panel(v, 14)
	p.visible = false
	return p


func _remember() -> void:
	Settings.player_name = _name.text.strip_edges() if _name.text.strip_edges() != "" else "Player"
	Settings.last_address = _address.text.strip_edges() if _address else Settings.last_address
	Settings.save()


func _on_host() -> void:
	Settings.last_port = int(_host_port.value)
	_remember()
	var err := Net.host(int(_host_port.value), Settings.player_name)
	if err != OK:
		_status.text = "Couldn't host on port %d (%s). Is another copy already hosting?" % [int(_host_port.value), error_string(err)]


## Host a session with the AI opponent in it (level from the menu; change it in the lobby).
func _on_practice() -> void:
	_on_host()
	if Net.is_host():
		Net.set_bot(UI.selected_id(_ai_level), int(UI.selected_id(_ai_count)))


func _on_join() -> void:
	Settings.last_port = int(_join_port.value)
	_remember()
	if Settings.last_address == "":
		_status.text = "Enter the host's IP address."
		return
	var err := Net.join(Settings.last_address, int(_join_port.value), Settings.player_name)
	_status.text = "Connecting..." if err == OK else "Couldn't start connecting: %s" % error_string(err)


## The two ways to play, stacked: ONLINE 1V1, a lime "//" rule, then VS AI set in a
## little, like a slash cutting between them.
func _modes_tag() -> Control:
	var box := UI.vbox(-10)
	box.add_child(UI.heading("Online 1v1", 30))
	var rule := UI.hbox(8)
	rule.alignment = BoxContainer.ALIGNMENT_BEGIN
	var left := ColorRect.new()
	left.color = UI.LIME
	left.custom_minimum_size = Vector2(28, 3)
	left.size_flags_vertical = SIZE_SHRINK_CENTER
	rule.add_child(left)
	var slash := UI.heading("//", 26, UI.LIME)
	rule.add_child(slash)
	var right := ColorRect.new()
	right.color = Color(UI.LIME, 0.35)
	right.custom_minimum_size = Vector2(150, 1)
	right.size_flags_vertical = SIZE_SHRINK_CENTER
	rule.add_child(right)
	box.add_child(rule)
	var ai := UI.heading("vs AI", 30)
	var ai_pad := MarginContainer.new()
	ai_pad.add_theme_constant_override("margin_left", 36)
	ai_pad.add_child(ai)
	box.add_child(ai_pad)
	return box
