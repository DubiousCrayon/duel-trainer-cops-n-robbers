extends Control
## Personal settings: sensitivity, FOV, volume, and rebindable keys.

signal closed

var _waiting_action := ""
var _bind_buttons: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	var root := UI.vbox(12)
	root.custom_minimum_size = Vector2(760, 0)
	root.add_child(UI.label("Settings", 32))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	_add_slider(grid, "Mouse sensitivity", 0.02, 1.0, 0.01, Settings.mouse_sensitivity, func(v): Settings.mouse_sensitivity = v)
	_add_slider(grid, "Aim (ADS) sensitivity multiplier", 0.1, 2.0, 0.05, Settings.ads_sensitivity_mult, func(v): Settings.ads_sensitivity_mult = v)
	_add_slider(grid, "Field of view (horizontal, game default 90)", 70.0, 110.0, 1.0, Settings.fov, func(v): Settings.fov = v)
	_add_slider(grid, "Volume", 0.0, 1.0, 0.05, Settings.master_volume, func(v): Settings.master_volume = v)
	var inv := CheckBox.new()
	inv.button_pressed = Settings.invert_y
	inv.toggled.connect(func(on): Settings.invert_y = on)
	grid.add_child(UI.label("Invert mouse Y"))
	grid.add_child(inv)
	root.add_child(grid)

	root.add_child(HSeparator.new())
	var head := UI.hbox()
	head.add_child(UI.label("Keybinds  (click, then press a key or mouse button; Esc cancels)", 18))
	root.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 360)
	var binds := GridContainer.new()
	binds.columns = 2
	binds.add_theme_constant_override("h_separation", 24)
	binds.size_flags_horizontal = SIZE_EXPAND_FILL
	for action in Settings.ACTIONS:
		var l := UI.label(Settings.ACTIONS[action][0])
		l.size_flags_horizontal = SIZE_EXPAND_FILL
		binds.add_child(l)
		var b := Button.new()
		b.custom_minimum_size = Vector2(200, 34)
		b.pressed.connect(_start_rebind.bind(action))
		_bind_buttons[action] = b
		binds.add_child(b)
	scroll.add_child(binds)
	root.add_child(scroll)
	_refresh_binds()

	var bottom := UI.hbox()
	bottom.add_child(UI.button("Reset keybinds", func(): Settings.reset_binds(); _refresh_binds()))
	bottom.add_child(UI.button("Save & back", _close))
	root.add_child(bottom)
	add_child(UI.centered(UI.panel(root, 24)))


func _add_slider(grid: GridContainer, text: String, lo: float, hi: float, step: float, value: float, setter: Callable) -> void:
	grid.add_child(UI.label(text))
	var row := UI.hbox()
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(260, 0)
	var v := UI.label(str(value))
	s.value_changed.connect(func(x): setter.call(x); v.text = str(snappedf(x, step)))
	row.add_child(s)
	row.add_child(v)
	grid.add_child(row)


func _refresh_binds() -> void:
	for action in _bind_buttons:
		_bind_buttons[action].text = Settings.binding_label(str(Settings.binds[action]))


func _start_rebind(action: String) -> void:
	_waiting_action = action
	_bind_buttons[action].text = "Press a key..."


func _input(event: InputEvent) -> void:
	if _waiting_action == "":
		return
	var is_key: bool = event is InputEventKey and event.pressed and not event.echo
	var is_mouse: bool = event is InputEventMouseButton and event.pressed
	if not (is_key or is_mouse):
		return
	get_viewport().set_input_as_handled()
	if is_key and (event as InputEventKey).physical_keycode == KEY_ESCAPE and _waiting_action != "menu":
		_waiting_action = ""
		_refresh_binds()
		return
	Settings.rebind(_waiting_action, event)
	_waiting_action = ""
	_refresh_binds()


func _close() -> void:
	Settings.save()
	closed.emit()
