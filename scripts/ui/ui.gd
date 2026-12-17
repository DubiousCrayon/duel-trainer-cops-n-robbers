class_name UI
extends RefCounted
## The look of every screen, and small helpers for building menus in code (keeps .tscn
## files minimal and diff-friendly).
##
## Style: dark see-through panels, bold slanted condensed headings (Oswald, OFL), square
## item tiles tinted by rarity (green common, purple rare, gold legendary, red mythic) and lime for
## the selected thing and the main button.

const FONT_PATH := "res://assets/fonts/Oswald.ttf"

const LIME := Color(0.78, 0.95, 0.2)
const TEXT := Color(0.93, 0.93, 0.9)
const DIM := Color(0.62, 0.62, 0.6)
const FAINT := Color(1, 1, 1, 0.05)
const PANEL := Color(0.11, 0.11, 0.12, 0.93)
const PANEL_EDGE := Color(1, 1, 1, 0.07)
const TILE := Color(0.19, 0.19, 0.2, 0.92)
const FIELD := Color(0.06, 0.06, 0.07, 0.95)
const WARN := Color(1.0, 0.75, 0.4)
const ARMOR_BLUE := Color(0.23, 0.62, 0.91)

## Rarity tile colours: [centre, edge].
const RARITY := {
	"common": [Color(0.27, 0.42, 0.2), Color(0.13, 0.23, 0.11)],
	"rare": [Color(0.42, 0.24, 0.5), Color(0.21, 0.11, 0.27)],
	"legendary": [Color(0.78, 0.64, 0.17), Color(0.47, 0.37, 0.08)],
	"mythic": [Color(0.66, 0.15, 0.13), Color(0.36, 0.06, 0.05)],
	"none": [Color(0.22, 0.22, 0.23), Color(0.14, 0.14, 0.15)],
}

static var _theme: Theme
static var _fonts := {}
static var _tile_tex := {}


## The variable Oswald font at a weight (200-700), optionally slanted like the headings.
static func font(weight := 500, slanted := false) -> Font:
	var key := "%d/%s" % [weight, slanted]
	if _fonts.has(key):
		return _fonts[key]
	if not ResourceLoader.exists(FONT_PATH):
		return ThemeDB.fallback_font
	var f := FontVariation.new()
	f.base_font = load(FONT_PATH)
	f.variation_opentype = {"wght": weight}
	if slanted:
		f.variation_transform = Transform2D(Vector2(1, 0.2), Vector2(0, 1), Vector2.ZERO)
	_fonts[key] = f
	return f


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)

	# Buttons: square, dark; hover lighter; pressed lime.
	t.set_stylebox("normal", "Button", _box(Color(0.21, 0.21, 0.22, 0.95), 14, 8))
	t.set_stylebox("hover", "Button", _box(Color(0.3, 0.3, 0.31, 0.97), 14, 8))
	t.set_stylebox("pressed", "Button", _box(LIME, 14, 8))
	t.set_stylebox("disabled", "Button", _box(Color(0.15, 0.15, 0.16, 0.8), 14, 8))
	t.set_stylebox("focus", "Button", _outline(LIME))
	t.set_font("font", "Button", font(600))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color(0.05, 0.05, 0.05))
	t.set_color("font_hover_pressed_color", "Button", Color(0.05, 0.05, 0.05))
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.3))

	# The main action on a screen: lime with dark text, white on hover (like CONFIRM).
	t.add_type("LimeButton")
	t.set_type_variation("LimeButton", "Button")
	t.set_stylebox("normal", "LimeButton", _box(LIME, 16, 10))
	t.set_stylebox("hover", "LimeButton", _box(Color(0.97, 0.97, 0.95), 16, 10))
	t.set_stylebox("pressed", "LimeButton", _box(Color(0.6, 0.75, 0.12), 16, 10))
	t.set_stylebox("disabled", "LimeButton", _box(Color(0.3, 0.35, 0.15, 0.6), 16, 10))
	t.set_font("font", "LimeButton", font(700))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "LimeButton", Color(0.05, 0.05, 0.05))
	t.set_color("font_disabled_color", "LimeButton", Color(0, 0, 0, 0.5))

	# Big menu entries: left-aligned, slanted, a lime bar on hover.
	t.add_type("MenuButton2")
	t.set_type_variation("MenuButton2", "Button")
	var menu_normal := _box(Color(0, 0, 0, 0), 18, 6)
	var menu_hover := _box(Color(1, 1, 1, 0.07), 18, 6)
	menu_hover.border_width_left = 4
	menu_hover.border_color = LIME
	t.set_stylebox("normal", "MenuButton2", menu_normal)
	t.set_stylebox("hover", "MenuButton2", menu_hover)
	t.set_stylebox("pressed", "MenuButton2", menu_hover)
	t.set_stylebox("focus", "MenuButton2", StyleBoxEmpty.new())
	t.set_font("font", "MenuButton2", font(700, true))
	t.set_font_size("font_size", "MenuButton2", 30)
	t.set_constant("align", "MenuButton2", HORIZONTAL_ALIGNMENT_LEFT)
	t.set_color("font_hover_color", "MenuButton2", LIME)
	t.set_color("font_pressed_color", "MenuButton2", LIME)

	t.set_stylebox("panel", "PanelContainer", _panel_box())
	t.set_stylebox("panel", "Panel", _panel_box())

	# Text fields.
	var field := _box(FIELD, 10, 6)
	field.border_width_bottom = 2
	field.border_color = Color(1, 1, 1, 0.15)
	var field_focus := field.duplicate() as StyleBoxFlat
	field_focus.border_color = LIME
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field_focus)
	t.set_stylebox("read_only", "LineEdit", field)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", LIME)
	t.set_color("selection_color", "LineEdit", Color(LIME, 0.35))
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.3))

	# Drop-downs and their lists.
	for s in ["normal", "hover", "pressed", "disabled"]:
		var b := t.get_stylebox(s, "Button").duplicate() as StyleBoxFlat
		if s == "pressed":
			b.bg_color = Color(0.3, 0.3, 0.31)
		t.set_stylebox(s, "OptionButton", b)
	t.set_color("font_pressed_color", "OptionButton", TEXT)
	t.set_font("font", "OptionButton", font(500))
	var popup := _box(Color(0.1, 0.1, 0.11, 0.98), 4, 4)
	popup.border_width_left = 1
	popup.border_width_right = 1
	popup.border_width_top = 1
	popup.border_width_bottom = 1
	popup.border_color = Color(1, 1, 1, 0.12)
	t.set_stylebox("panel", "PopupMenu", popup)
	t.set_stylebox("hover", "PopupMenu", _box(LIME, 4, 2))
	t.set_color("font_hover_color", "PopupMenu", Color(0.05, 0.05, 0.05))
	t.set_color("font_color", "PopupMenu", TEXT)

	# Tick boxes: our own square icons.
	t.set_icon("checked", "CheckBox", _check_icon(true))
	t.set_icon("unchecked", "CheckBox", _check_icon(false))
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_color("font_pressed_color", "CheckBox", TEXT)
	t.set_color("font_hover_pressed_color", "CheckBox", Color.WHITE)
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		t.set_stylebox(s, "CheckBox", StyleBoxEmpty.new())

	# Thin scroll bars.
	var grab := _box(Color(1, 1, 1, 0.22), 0, 0)
	var grab_hi := _box(Color(LIME, 0.8), 0, 0)
	for sb in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sb, _box(Color(0, 0, 0, 0.25), 3, 3))
		t.set_stylebox("grabber", sb, grab)
		t.set_stylebox("grabber_highlight", sb, grab_hi)
		t.set_stylebox("grabber_pressed", sb, grab_hi)

	var sep := StyleBoxLine.new()
	sep.color = Color(1, 1, 1, 0.1)
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 12)

	# Sliders: a thin track, lime fill and knob.
	var track := _box(Color(1, 1, 1, 0.12), 0, 2)
	var filled := _box(LIME, 0, 2)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	t.set_icon("grabber", "HSlider", _knob(Color.WHITE))
	t.set_icon("grabber_highlight", "HSlider", _knob(LIME))

	t.set_stylebox("panel", "TooltipPanel", _box(Color(0.06, 0.06, 0.07, 0.97), 8, 5))
	t.set_color("font_color", "TooltipLabel", TEXT)
	_theme = t
	return t


static func _box(bg: Color, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.content_margin_left = pad_x
	b.content_margin_right = pad_x
	b.content_margin_top = pad_y
	b.content_margin_bottom = pad_y
	return b


static func _outline(c: Color) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.draw_center = false
	b.border_color = c
	for side in ["left", "right", "top", "bottom"]:
		b.set("border_width_" + side, 2)
	return b


static func _panel_box() -> StyleBoxFlat:
	var b := _box(PANEL, 0, 0)
	b.border_color = PANEL_EDGE
	b.border_width_top = 1
	b.border_width_bottom = 1
	b.border_width_left = 1
	b.border_width_right = 1
	return b


static func _check_icon(on: bool) -> ImageTexture:
	var s := 22
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in s:
		for x in s:
			var edge := x < 2 or y < 2 or x >= s - 2 or y >= s - 2
			if edge:
				img.set_pixel(x, y, Color(1, 1, 1, 0.45) if not on else LIME)
			elif on and x >= 5 and y >= 5 and x < s - 5 and y < s - 5:
				img.set_pixel(x, y, LIME)
			else:
				img.set_pixel(x, y, FIELD)
	return ImageTexture.create_from_image(img)


static func _knob(c: Color) -> ImageTexture:
	var s := 16
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in s:
		for x in s:
			var d := Vector2(x + 0.5 - s * 0.5, y + 0.5 - s * 0.5).length()
			if d < s * 0.5 - 1.0:
				img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


## A square-ish tile background shaded from the centre out, in a rarity's colours.
## Tile colour for a vest by its plates: 1-2 green, 3 purple, 4 gold, Bastion (5) red.
static func vest_rarity(id: String) -> String:
	match id:
		"none", "":
			return "none"
		"bastion":
			return "mythic"
		"heavy":
			return "legendary"
		"assault":
			return "rare"
	return "common"


static func tile_texture(rarity: String) -> Texture2D:
	if _tile_tex.has(rarity):
		return _tile_tex[rarity]
	var cols: Array = RARITY.get(rarity, RARITY.none)
	var g := Gradient.new()
	g.set_color(0, cols[0])
	g.set_color(1, cols[1])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.45)
	tex.fill_to = Vector2(1.15, 1.15)
	tex.width = 128
	tex.height = 128
	_tile_tex[rarity] = tex
	return tex


# ---------------------------------------------------------------- builders

static func label(text: String, size := 18, color := Color(0, 0, 0, 0)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	if color.a > 0.0:
		l.add_theme_color_override("font_color", color)
	return l


## Bold slanted upper-case heading, like "SELECT EQUIPMENT".
static func heading(text: String, size := 40, color := TEXT) -> Label:
	var l := label(text.to_upper(), size, color)
	l.add_theme_font_override("font", font(700, true))
	return l


## Small upper-case caption over a group ("MATCH SETTINGS").
static func caption(text: String, size := 15) -> Label:
	var l := label(text.to_upper(), size, DIM)
	l.add_theme_font_override("font", font(600))
	return l


static func button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.custom_minimum_size = Vector2(0, 40)
	b.pressed.connect(on_press)
	return b


## The screen's main action (lime).
static func lime_button(text: String, on_press: Callable) -> Button:
	var b := button(text, on_press)
	b.theme_type_variation = "LimeButton"
	b.custom_minimum_size = Vector2(0, 46)
	return b


## A big left-aligned menu entry for the title screen.
static func menu_button(text: String, on_press: Callable) -> Button:
	var b := button(text, on_press)
	b.theme_type_variation = "MenuButton2"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 54)
	return b


static func vbox(sep := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func panel(child: Control, pad := 16) -> PanelContainer:
	var p := PanelContainer.new()
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, pad)
	m.add_child(child)
	p.add_child(m)
	return p


## A panel with a slanted title over its content.
static func titled_panel(title: String, child: Control, pad := 18) -> PanelContainer:
	var col := vbox(12)
	col.add_child(heading(title, 26))
	child.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(child)
	return panel(col, pad)


static func centered(child: Control) -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.add_child(child)
	return c


static func margins(child: Control, m: int) -> MarginContainer:
	var mc := MarginContainer.new()
	mc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		mc.add_theme_constant_override("margin_" + side, m)
	mc.add_child(child)
	return mc


static func spin(min_v: float, max_v: float, value: float, step := 1.0) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(110, 0)
	return s


## items: Array of [id, label]
static func options(items: Array, selected_id: String) -> OptionButton:
	var o := OptionButton.new()
	for i in items.size():
		o.add_item(str(items[i][1]), i)
		o.set_item_metadata(i, items[i][0])
		if str(items[i][0]) == selected_id:
			o.select(i)
	o.custom_minimum_size = Vector2(200, 0)
	o.fit_to_longest_item = false
	o.clip_text = true
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return o


static func selected_id(o: OptionButton) -> String:
	if o.selected < 0:
		return ""
	return str(o.get_item_metadata(o.selected))


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


## An item tile: rarity background, a picture, and an optional count bottom-right.
## An empty tile (no texture, no text) shows a faint cross, like an empty slot.
static func tile(tex: Texture2D, rarity: String, size: Vector2, count_text := "", text := "") -> Control:
	var t := Tile.new()
	t.tex = tex
	t.rarity = rarity
	t.count_text = count_text
	t.text = text
	t.custom_minimum_size = size
	return t


## The menus' background: dark with a huge faint slanted word behind everything.
static func backdrop(word: String) -> Control:
	var b := Backdrop.new()
	b.word = word
	b.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


class Tile extends Control:
	var tex: Texture2D
	var rarity := "none"
	var count_text := ""
	var text := ""
	var selected := false
	var ammo := false                # count is a magazine: draw a little cartridge after it
	var bar := Vector2(-1, 0)        # armour: x = filled segments, y = total (shown under)
	var key := ""                    # the key it's on (pouch slots 3-6): a badge top left

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		_draw_body(r)
		if key != "":
			var bs := 20.0 if size.y > 60 else 16.0
			draw_rect(Rect2(0, 0, bs, bs), Color(0, 0, 0, 0.6))
			draw_string(UI.font(700, true), Vector2(0, bs * 0.78), key, HORIZONTAL_ALIGNMENT_CENTER, bs, int(bs * 0.75), Color.WHITE)

	func _draw_body(r: Rect2) -> void:
		if tex == null and text == "" and rarity == "none":
			draw_rect(r, Color(0.16, 0.16, 0.17, 0.85))
			var c := size * 0.5
			var d := minf(size.x, size.y) * 0.17
			var col := Color(1, 1, 1, 0.22)
			draw_line(c - Vector2(d, d), c + Vector2(d, d), col, 1.5)
			draw_line(c + Vector2(-d, d), c + Vector2(d, -d), col, 1.5)
			return
		draw_texture_rect(UI.tile_texture(rarity), r, false)
		if tex:
			var ts := tex.get_size()
			if ts.x > 0 and ts.y > 0:
				var pad := size * 0.08
				var avail := size - pad * 2.0
				avail.y -= 8.0 if bar.x >= 0 else 0.0
				var s := minf(avail.x / ts.x, avail.y / ts.y)
				var ds := ts * s
				draw_texture_rect(tex, Rect2(pad + (avail - ds) * 0.5, ds), false)
		if text != "":
			var f := UI.font(600)
			var tx := 26.0 if key != "" else 6.0
			draw_string(f, Vector2(tx, 18), text, HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 13, Color(1, 1, 1, 0.85))
		if count_text != "":
			var f2 := UI.font(600)
			var fs := 15 if size.y > 60 else 13
			var right := size.x - 6.0
			if ammo:
				# Three little cartridges, like a magazine count.
				for k in 3:
					draw_rect(Rect2(right - 3.0 - k * 4.0, size.y - 6.0 - fs * 0.7, 2.5, fs * 0.7), Color.WHITE)
				right -= 16.0
			draw_string_outline(f2, Vector2(0, size.y - 6), count_text, HORIZONTAL_ALIGNMENT_RIGHT, right, fs, 3, Color(0, 0, 0, 0.5))
			draw_string(f2, Vector2(0, size.y - 6), count_text, HORIZONTAL_ALIGNMENT_RIGHT, right, fs, Color.WHITE)
		if bar.x >= 0 and bar.y > 0:
			var n := int(bar.y)
			var w := size.x * 0.7
			var gap := 3.0
			var sw := (w - gap * (n - 1)) / n
			var x0 := (size.x - w) * 0.5
			for i in n:
				var col2 := UI.ARMOR_BLUE if i < int(bar.x) else Color(0, 0, 0, 0.4)
				draw_rect(Rect2(x0 + i * (sw + gap), size.y - 9, sw, 3), col2)
		if selected:
			draw_rect(r, UI.LIME, false, 3.0)


class Backdrop extends Control:
	var word := ""

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.075, 0.075, 0.08))
		# A soft lighter band from the top-left, like light on a wall.
		var pts := PackedVector2Array([Vector2(0, 0), Vector2(size.x * 0.65, 0), Vector2(size.x * 0.35, size.y), Vector2(0, size.y)])
		draw_colored_polygon(pts, Color(1, 1, 1, 0.025))
		if word != "":
			var f := UI.font(700, true)
			var fs := int(size.y * 0.34)
			draw_string(f, Vector2(-size.x * 0.03, size.y * 0.48), word.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.035))
