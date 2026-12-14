extends Control
## Personal settings: sensitivity, FOV, volume, and rebindable keys.

signal closed

var _waiting_action := ""
var _cm360: Label
var _dpi: SpinBox
var _bind_buttons: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	add_child(UI.backdrop("Settings"))
	var root := UI.vbox(16)
	root.add_child(UI.heading("Settings", 56))
	var cols := UI.hbox(16)
	cols.size_flags_vertical = SIZE_EXPAND_FILL

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	_add_slider(grid, "Mouse sensitivity (degrees per mouse dot)", 0.001, 1.0, 0.0001, Settings.mouse_sensitivity, func(v): Settings.mouse_sensitivity = v, true)
	grid.add_child(UI.label("Your mouse DPI (for the readout only)", 16, UI.DIM))
	var dpi_row := UI.hbox()
	_dpi = UI.spin(100, 32000, Settings.mouse_dpi, 50)
	_dpi.value_changed.connect(func(v): Settings.mouse_dpi = int(v); _refresh_cm360())
	dpi_row.add_child(_dpi)
	_cm360 = UI.label("", 14, UI.LIME)
	dpi_row.add_child(_cm360)
	grid.add_child(dpi_row)
	_add_slider(grid, "Aim (ADS) sensitivity multiplier", 0.1, 2.0, 0.05, Settings.ads_sensitivity_mult, func(v): Settings.ads_sensitivity_mult = v)
	_add_slider(grid, "Field of view (horizontal, game default 90)", 70.0, 110.0, 1.0, Settings.fov, func(v): Settings.fov = v)
	_add_slider(grid, "Volume", 0.0, 1.0, 0.05, Settings.master_volume, func(v): Settings.master_volume = v)
	var inv := CheckBox.new()
	inv.button_pressed = Settings.invert_y
	inv.toggled.connect(func(on): Settings.invert_y = on)
	grid.add_child(UI.label("Invert mouse Y"))
	grid.add_child(inv)
	var ch := OptionButton.new()
	ch.add_item("Toggle (press)")
	ch.add_item("Hold")
	ch.selected = 1 if Settings.crouch_hold else 0
	ch.item_selected.connect(func(i): Settings.crouch_hold = i == 1)
	grid.add_child(UI.label("Crouch"))
	grid.add_child(ch)
	grid.add_theme_constant_override("v_separation", 10)
	var left_panel := UI.titled_panel("Mouse, view & sound", grid)
	left_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	cols.add_child(left_panel)
	_refresh_cm360()

	var keys_col := UI.vbox(8)
	keys_col.add_child(UI.label("Click a key, then press the new key or mouse button. Esc cancels.", 14, UI.DIM))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var binds := GridContainer.new()
	binds.columns = 2
	binds.add_theme_constant_override("h_separation", 24)
	binds.size_flags_horizontal = SIZE_EXPAND_FILL
	for action in Settings.ACTIONS:
		var l := UI.label(Settings.ACTIONS[action][0])
		l.size_flags_horizontal = SIZE_EXPAND_FILL
		binds.add_child(l)
		var b := Button.new()
		b.custom_minimum_size = Vector2(180, 34)
		b.pressed.connect(_start_rebind.bind(action))
		_bind_buttons[action] = b
		binds.add_child(b)
	scroll.add_child(binds)
	keys_col.add_child(scroll)
	var right_panel := UI.titled_panel("Keybinds", keys_col)
	right_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	cols.add_child(right_panel)
	root.add_child(cols)
	_refresh_binds()

	var bottom := UI.hbox(12)
	var fill := Control.new()
	fill.size_flags_horizontal = SIZE_EXPAND_FILL
	bottom.add_child(fill)
	var reset := UI.button("Reset keybinds", func(): Settings.reset_binds(); _refresh_binds())
	reset.custom_minimum_size = Vector2(220, 50)
	bottom.add_child(reset)
	var back := UI.lime_button("Save & back", _close)
	back.custom_minimum_size = Vector2(240, 50)
	bottom.add_child(back)
	root.add_child(bottom)
	add_child(UI.margins(root, 32))


func _add_slider(grid: GridContainer, text: String, lo: float, hi: float, step: float, value: float, setter: Callable, logarithmic := false) -> void:
	grid.add_child(UI.label(text))
	var row := UI.hbox()
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.exp_edit = logarithmic
	s.value = value
	s.custom_minimum_size = Vector2(260, 0)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var box := UI.spin(lo, hi, value, step)
	box.custom_minimum_size = Vector2(130, 0)
	var syncing := [false]
	s.value_changed.connect(func(x):
		if syncing[0]: return
		syncing[0] = true
		setter.call(x)
		box.value = x
		syncing[0] = false
		_refresh_cm360())
	box.value_changed.connect(func(x):
		if syncing[0]: return
		syncing[0] = true
		setter.call(x)
		s.value = x
		syncing[0] = false
		_refresh_cm360())
	row.add_child(s)
	row.add_child(box)
	grid.add_child(row)


func _refresh_cm360() -> void:
	if _cm360 == null:
		return
	var dots_per_360 := 360.0 / maxf(0.00001, Settings.mouse_sensitivity)
	_cm360.text = "= %.1f cm of mouse movement per full turn at %d DPI" % [dots_per_360 / float(_dpi.value) * 2.54, int(_dpi.value)]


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
