extends Node
## Per-player settings (not shared with the other player): keybinds, mouse
## sensitivity, name, last address. Saved to user://settings.cfg, which on Windows is
## %APPDATA%\Godot\app_userdata\Duel Trainer\settings.cfg - kept between sessions.

signal changed

const PATH := "user://settings.cfg"

## action -> [label, default binding]. Bindings are "key:<physical keycode>" or "mouse:<button index>".
const ACTIONS := {
	"move_forward":     ["Move forward", "key:%d" % KEY_W],
	"move_back":        ["Move back", "key:%d" % KEY_S],
	"move_left":        ["Move left", "key:%d" % KEY_A],
	"move_right":       ["Move right", "key:%d" % KEY_D],
	"sprint":           ["Sprint", "key:%d" % KEY_SHIFT],
	"crouch":           ["Crouch", "key:%d" % KEY_C],
	"jump":             ["Jump / handbrake", "key:%d" % KEY_SPACE],
	"interact":         ["Enter / exit car", "key:%d" % KEY_E],
	"fire":             ["Shoot", "mouse:%d" % MOUSE_BUTTON_LEFT],
	"aim":              ["Aim", "mouse:%d" % MOUSE_BUTTON_RIGHT],
	"first_person_aim": ["First-person sights (while aiming)", "key:%d" % KEY_B],
	"shoulder_swap":    ["Swap shoulder", "key:%d" % KEY_X],
	"holster":          ["Holster weapon", "key:%d" % KEY_Z],
	"reload":           ["Reload", "key:%d" % KEY_R],
	"weapon_primary":   ["Primary weapon", "key:%d" % KEY_1],
	"weapon_secondary": ["Secondary weapon", "key:%d" % KEY_2],
	"slot_heal":        ["Healing item", "key:%d" % KEY_3],
	"slot_plate":       ["Steel plate", "key:%d" % KEY_4],
	"slot_grenade":     ["Grenade", "key:%d" % KEY_5],
	"cycle_heal":       ["Next healing item", "key:%d" % KEY_T],
	"cycle_grenade":    ["Next grenade", "key:%d" % KEY_G],
	"scoreboard":       ["Scoreboard", "key:%d" % KEY_TAB],
	"menu":             ["Menu", "key:%d" % KEY_ESCAPE],
}

var player_name := "Player"
var last_address := "127.0.0.1"
var last_port := 24565
var mouse_sensitivity := 0.15      # degrees per mouse pixel
var ads_sensitivity_mult := 0.8
var mouse_dpi := 800
var invert_y := false
var crouch_hold := false          # false = press to toggle, true = hold to crouch
var fov := 90.0                    # HORIZONTAL degrees (measured game default: 90)
var master_volume := 0.8
var show_fps := false
var binds: Dictionary = {}         # action -> binding string
var custom_kit: Dictionary = {}    # the kit you build in the lobby ("Custom" card)
var last_kit: Dictionary = {}      # side ("cop"/"robber") -> kit id you picked last
var last_side := "cop"             # the seat you take when you host
var bot_kit: Dictionary = {}       # AI's side -> kit id you chose for it ("" = random each round)
var bot_count := 1                 # how many AI opponents (1-5), all on the other side


func _ready() -> void:
	for action in ACTIONS:
		binds[action] = ACTIONS[action][1]
	_load()
	_apply_binds()


func rebind(action: String, event: InputEvent) -> void:
	var b := event_to_binding(event)
	if b == "" or not ACTIONS.has(action):
		return
	binds[action] = b
	_apply_binds()
	save()


func reset_binds() -> void:
	for action in ACTIONS:
		binds[action] = ACTIONS[action][1]
	_apply_binds()
	save()


func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("player", "name", player_name)
	cf.set_value("net", "address", last_address)
	cf.set_value("net", "port", last_port)
	cf.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	cf.set_value("input", "ads_sensitivity_mult", ads_sensitivity_mult)
	cf.set_value("input", "invert_y", invert_y)
	cf.set_value("input", "crouch_hold", crouch_hold)
	cf.set_value("input", "mouse_dpi", mouse_dpi)
	cf.set_value("video", "fov_h", fov)
	cf.set_value("video", "show_fps", show_fps)
	cf.set_value("audio", "master_volume", master_volume)
	for action in binds:
		cf.set_value("binds", action, binds[action])
	cf.set_value("kits", "custom", custom_kit)
	cf.set_value("kits", "last", last_kit)
	cf.set_value("kits", "side", last_side)
	cf.set_value("kits", "bot", bot_kit)
	cf.set_value("kits", "bot_count", bot_count)
	cf.save(PATH)
	_apply_audio()
	changed.emit()


func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	player_name = cf.get_value("player", "name", player_name)
	custom_kit = cf.get_value("kits", "custom", {})
	last_kit = cf.get_value("kits", "last", {})
	last_side = str(cf.get_value("kits", "side", "cop"))
	bot_kit = cf.get_value("kits", "bot", {})
	bot_count = clampi(int(cf.get_value("kits", "bot_count", 1)), 1, 5)
	last_address = cf.get_value("net", "address", last_address)
	last_port = cf.get_value("net", "port", last_port)
	mouse_sensitivity = cf.get_value("input", "mouse_sensitivity", mouse_sensitivity)
	ads_sensitivity_mult = cf.get_value("input", "ads_sensitivity_mult", ads_sensitivity_mult)
	invert_y = cf.get_value("input", "invert_y", invert_y)
	crouch_hold = cf.get_value("input", "crouch_hold", crouch_hold)
	mouse_dpi = cf.get_value("input", "mouse_dpi", mouse_dpi)
	fov = cf.get_value("video", "fov_h", fov)
	show_fps = cf.get_value("video", "show_fps", show_fps)
	master_volume = cf.get_value("audio", "master_volume", master_volume)
	for action in ACTIONS:
		binds[action] = cf.get_value("binds", action, binds[action])
	_apply_audio()


func _apply_binds() -> void:
	for action in ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		InputMap.action_erase_events(action)
		var ev := binding_to_event(str(binds[action]))
		if ev:
			InputMap.action_add_event(action, ev)


func _apply_audio() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))


static func event_to_binding(event: InputEvent) -> String:
	if event is InputEventKey:
		var k := event as InputEventKey
		var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		return "key:%d" % code
	if event is InputEventMouseButton:
		return "mouse:%d" % (event as InputEventMouseButton).button_index
	return ""


static func binding_to_event(b: String) -> InputEvent:
	var parts := b.split(":")
	if parts.size() != 2:
		return null
	if parts[0] == "key":
		var k := InputEventKey.new()
		k.physical_keycode = int(parts[1]) as Key
		return k
	if parts[0] == "mouse":
		var m := InputEventMouseButton.new()
		m.button_index = int(parts[1]) as MouseButton
		return m
	return null


static func binding_label(b: String) -> String:
	var parts := b.split(":")
	if parts.size() != 2:
		return "?"
	if parts[0] == "key":
		return OS.get_keycode_string(int(parts[1]))
	match int(parts[1]):
		MOUSE_BUTTON_LEFT: return "Left mouse"
		MOUSE_BUTTON_RIGHT: return "Right mouse"
		MOUSE_BUTTON_MIDDLE: return "Middle mouse"
		MOUSE_BUTTON_WHEEL_UP: return "Wheel up"
		MOUSE_BUTTON_WHEEL_DOWN: return "Wheel down"
		MOUSE_BUTTON_XBUTTON1: return "Mouse 4"
		MOUSE_BUTTON_XBUTTON2: return "Mouse 5"
	return "Mouse %s" % parts[1]
