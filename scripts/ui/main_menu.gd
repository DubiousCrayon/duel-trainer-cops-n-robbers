extends Control
## Title screen: name, host, join, settings.

signal open_settings

var status_message := ""
var _name: LineEdit
var _host_port: SpinBox
var _address: LineEdit
var _join_port: SpinBox
var _status: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	var col := UI.vbox(14)
	col.custom_minimum_size = Vector2(520, 0)
	col.add_child(UI.label("DUEL TRAINER", 44))
	col.add_child(UI.label("Private 1v1 vehicle-combat practice", 16, Color(0.7, 0.7, 0.7)))

	var name_row := UI.hbox()
	name_row.add_child(UI.label("Your name"))
	_name = LineEdit.new()
	_name.text = Settings.player_name
	_name.max_length = 20
	_name.size_flags_horizontal = SIZE_EXPAND_FILL
	name_row.add_child(_name)
	col.add_child(name_row)

	col.add_child(HSeparator.new())
	var host_row := UI.hbox()
	host_row.add_child(UI.label("Port"))
	_host_port = UI.spin(1024, 65535, Settings.last_port)
	host_row.add_child(_host_port)
	var host_btn := UI.button("Host a duel", _on_host)
	host_btn.size_flags_horizontal = SIZE_EXPAND_FILL
	host_row.add_child(host_btn)
	col.add_child(host_row)

	var join_row := UI.hbox()
	_address = LineEdit.new()
	_address.text = Settings.last_address
	_address.placeholder_text = "Host's Tailscale IP, e.g. 100.x.y.z"
	_address.size_flags_horizontal = SIZE_EXPAND_FILL
	join_row.add_child(_address)
	_join_port = UI.spin(1024, 65535, Settings.last_port)
	join_row.add_child(_join_port)
	join_row.add_child(UI.button("Join", _on_join))
	col.add_child(join_row)

	col.add_child(HSeparator.new())
	var ai_row := UI.hbox()
	ai_row.add_child(UI.label("No opponent online?"))
	var ai_btn := UI.button("Practice vs AI", _on_practice)
	ai_btn.size_flags_horizontal = SIZE_EXPAND_FILL
	ai_row.add_child(ai_btn)
	col.add_child(ai_row)

	col.add_child(HSeparator.new())
	var bottom := UI.hbox()
	bottom.add_child(UI.button("Settings & keybinds", func(): open_settings.emit()))
	bottom.add_child(UI.button("Quit", func(): get_tree().quit()))
	col.add_child(bottom)

	_status = UI.label(status_message, 16, Color(1.0, 0.75, 0.4))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	col.add_child(_status)
	col.add_child(UI.label("Data %s  |  v%s" % [Data.fingerprint(), ProjectSettings.get_setting("application/config/version")], 12, Color(0.5, 0.5, 0.5)))

	add_child(UI.centered(UI.panel(col, 28)))


func _remember() -> void:
	Settings.player_name = _name.text.strip_edges() if _name.text.strip_edges() != "" else "Player"
	Settings.last_address = _address.text.strip_edges()
	Settings.save()


func _on_host() -> void:
	Settings.last_port = int(_host_port.value)
	_remember()
	var err := Net.host(int(_host_port.value), Settings.player_name)
	if err != OK:
		_status.text = "Couldn't host on port %d (%s). Is another copy already hosting?" % [int(_host_port.value), error_string(err)]


## Host a session with the AI opponent in it (Normal; change it in the lobby).
func _on_practice() -> void:
	_on_host()
	if Net.is_host():
		Net.set_bot("normal")


func _on_join() -> void:
	Settings.last_port = int(_join_port.value)
	_remember()
	if Settings.last_address == "":
		_status.text = "Enter the host's IP address."
		return
	var err := Net.join(Settings.last_address, int(_join_port.value), Settings.player_name)
	_status.text = "Connecting..." if err == OK else "Couldn't start connecting: %s" % error_string(err)
