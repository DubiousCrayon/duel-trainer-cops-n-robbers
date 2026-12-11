extends Node3D
## TEMPORARY stand-in for the real arena. It exists so the match flow (countdown,
## rounds, scoring, rematch) can be tested end to end before gameplay is built.
## The real arena, player, cars and guns get built after the gameplay video review.
##
## Dev key: F5 = "I died" (gives the point to your opponent).

var _hud: Label
var _center: Label
var _end_box: HBoxContainer


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.45, 0.6, 0.75)
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.32, 0.3)
	ground.material_override = mat
	add_child(ground)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 40, 60)
	cam.rotation_degrees = Vector3(-35, 0, 0)
	add_child(cam)

	var ui := CanvasLayer.new()
	add_child(ui)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)
	_hud = UI.label("", 20)
	_hud.position = Vector2(24, 16)
	root.add_child(_hud)
	var col := UI.vbox(16)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	_center = UI.label("", 40)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_center)
	var note := UI.label("Placeholder arena - gameplay is built after the video review.  F5 = 'I died' (test)  |  Esc = leave", 14, Color(0.9, 0.9, 0.9))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(note)
	_end_box = UI.hbox()
	_end_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_end_box.add_child(UI.button("Back to lobby", func(): MatchManager.return_to_lobby()))
	col.add_child(_end_box)
	var center := UI.centered(col)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)


func _process(_delta: float) -> void:
	var lines := []
	lines.append("Round %d  -  %s" % [MatchManager.round_number, MatchManager.state_label()])
	if MatchManager.time_left >= 0.0:
		lines.append("Time: %d s" % int(ceil(MatchManager.time_left)))
	var mode: String = MatchManager.settings.get("mode", "rounds")
	for id in MatchManager.scores:
		var s: Dictionary = MatchManager.scores[id]
		var main_score: int = s.rounds if mode == "rounds" else s.kills
		lines.append("%s: %d" % [Net.player_name(id), main_score])
	_hud.text = "\n".join(lines)

	var ev: Dictionary = MatchManager.last_event
	match MatchManager.state:
		MatchManager.State.COUNTDOWN:
			_center.text = "Get ready... %d" % int(ceil(MatchManager.time_left))
		MatchManager.State.ACTIVE:
			_center.text = ""
		MatchManager.State.ROUND_END:
			_center.text = _winner_text(ev, "wins the round") if ev.get("winner", 0) != 0 else "Round draw"
		MatchManager.State.MATCH_END:
			_center.text = _winner_text(ev, "WINS THE MATCH") if ev.get("winner", 0) != 0 else "Match draw"
	_end_box.visible = MatchManager.state == MatchManager.State.MATCH_END and Net.is_host()


func _winner_text(ev: Dictionary, suffix: String) -> String:
	return "%s %s" % [Net.player_name(int(ev.winner)), suffix]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F5 and MatchManager.is_fighting():
			MatchManager.report_my_death(Net.opponent_id())
		elif event.is_action("menu"):
			Net.leave()
