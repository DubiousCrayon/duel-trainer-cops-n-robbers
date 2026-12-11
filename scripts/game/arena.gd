extends Node3D
## The match scene: world + both players + HUD + pause menu.
## Reacts to MatchManager: places players at spawns each round, freezes during countdown.

const World := preload("res://scripts/game/training_yard.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const COLORS := [Color(0.25, 0.45, 0.9), Color(0.85, 0.3, 0.25)]

var world: Node3D
var players: Dictionary = {}     # peer_id -> Player
var local_player: Player
var _hud: Control
var _pause: Control


func _ready() -> void:
	world = World.new()
	add_child(world)
	var ids: Array = Net.players.keys()
	ids.sort()
	var holder := Node3D.new()
	holder.name = "Players"
	add_child(holder)
	for i in ids.size():
		var id: int = ids[i]
		var p := Player.new()
		holder.add_child(p)
		p.setup(id, id == Net.my_id(), Net.player_name(id), COLORS[i % COLORS.size()])
		players[id] = p
		if p.is_local:
			local_player = p

	var ui := CanvasLayer.new()
	add_child(ui)
	_hud = Hud.new()
	_hud.player = local_player
	ui.add_child(_hud)
	_pause = _build_pause()
	ui.add_child(_pause)

	MatchManager.state_changed.connect(_on_state)
	MatchManager.respawn_due.connect(_on_respawn_due)
	_on_state(MatchManager.state)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_state(s: int) -> void:
	if s == MatchManager.State.COUNTDOWN:
		_place_all()
	for p in players.values():
		p.frozen = s == MatchManager.State.COUNTDOWN


func _place_all() -> void:
	var ids: Array = players.keys()
	ids.sort()
	for i in ids.size():
		var p: Player = players[ids[i]]
		if p.is_local:
			p.place(world.spawns[i % world.spawns.size()])


func _on_respawn_due(_id: int) -> void:
	pass   # Kills-mode respawns arrive with the health/combat step.


# ---------------------------------------------------------------- pause menu

func _build_pause() -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.theme()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var col := UI.vbox(10)
	col.custom_minimum_size = Vector2(320, 0)
	col.add_child(UI.label("Paused", 28))
	col.add_child(UI.label("The match keeps running.", 14, Color(0.7, 0.7, 0.7)))
	col.add_child(UI.button("Resume", _toggle_pause))
	var fps := CheckBox.new()
	fps.text = "Show FPS + speed"
	fps.button_pressed = Settings.show_fps
	fps.toggled.connect(func(on): Settings.show_fps = on; Settings.save())
	col.add_child(fps)
	if Net.is_host():
		col.add_child(UI.button("End match (back to lobby)", func(): MatchManager.return_to_lobby()))
	col.add_child(UI.button("Leave session", func(): Net.leave()))
	root.add_child(UI.centered(UI.panel(col, 20)))
	root.visible = false
	return root


func _toggle_pause() -> void:
	_pause.visible = not _pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible else Input.MOUSE_MODE_CAPTURED
	if local_player:
		local_player.input_blocked = _pause.visible


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F5:
		if MatchManager.is_fighting():
			MatchManager.report_my_death(Net.opponent_id())
	elif event is InputEventMouseButton and event.pressed and not _pause.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
