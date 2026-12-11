extends Control
## In-match HUD: reticle (dot + 4 ticks, gap from measured spread), match
## timer/score, centre messages, speed readout for tuning.

var player: Player
var _gap_deg := 2.6
var _top: Label
var _center: Label
var _debug: Label
var _cfg: Dictionary


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = UI.theme()
	_cfg = Data.tables.tuning.camera.get("reticle", {})
	_top = UI.label("", 20)
	_top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_top.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	_top.position.y = 12
	_top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_top)
	_center = UI.label("", 40)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.set_anchors_and_offsets_preset(PRESET_CENTER)
	_center.position.y -= 140
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_center)
	_debug = UI.label("", 14, Color(1, 1, 1, 0.7))
	_debug.position = Vector2(16, 160)
	add_child(_debug)


func _process(delta: float) -> void:
	# Reticle gap eases toward the state's value (measured: hip 2.6, moving ~3.4, aimed 0.7 deg).
	var target := float(_cfg.get("hip_gap_deg", 2.6))
	if player:
		if player.aiming:
			target = float(_cfg.get("ads_gap_deg", 0.7))
		elif player.moving or not player.is_on_floor():
			target = float(_cfg.get("moving_gap_deg", 3.4))
	_gap_deg = lerpf(_gap_deg, target, clampf(delta * 3.0 / maxf(0.05, float(_cfg.get("settle_s", 0.6))), 0.0, 1.0))
	queue_redraw()

	var lines := []
	var mode: String = MatchManager.settings.get("mode", "rounds")
	var parts := []
	for id in MatchManager.scores:
		var s: Dictionary = MatchManager.scores[id]
		parts.append("%s  %d" % [Net.player_name(id), int(s.rounds if mode == "rounds" else s.kills)])
	lines.append("   |   ".join(parts))
	var t := ""
	if MatchManager.time_left >= 0.0:
		var secs := int(ceil(MatchManager.time_left))
		t = "%d:%02d" % [secs / 60, secs % 60]
	lines.append("Round %d   %s" % [MatchManager.round_number, t] if mode == "rounds" else t)
	_top.text = "\n".join(lines)

	var ev: Dictionary = MatchManager.last_event
	match MatchManager.state:
		MatchManager.State.COUNTDOWN:
			_center.text = "Get ready  %d" % int(ceil(MatchManager.time_left))
		MatchManager.State.ACTIVE:
			_center.text = ""
		MatchManager.State.ROUND_END:
			_center.text = ("%s wins the round" % Net.player_name(int(ev.winner))) if int(ev.get("winner", 0)) != 0 else "Round draw"
		MatchManager.State.MATCH_END:
			_center.text = ("%s WINS" % Net.player_name(int(ev.winner))) if int(ev.get("winner", 0)) != 0 else "Draw"
		_:
			_center.text = ""

	if player and Settings.show_fps:
		var hv := Vector2(player.velocity.x, player.velocity.z).length()
		_debug.text = "%d fps\n%.2f m/s%s%s%s" % [Engine.get_frames_per_second(), hv,
			"  sprint" if player.sprinting else "", "  crouch" if player.crouching else "", "  aim" if player.aiming else ""]
	else:
		_debug.text = ""


func _draw() -> void:
	if player == null or player.cam == null or player.holding != "weapon":
		return
	var vp := get_viewport_rect().size
	var c := vp * 0.5
	var half_v := deg_to_rad(player.cam.camera.fov) * 0.5
	var gap := tan(deg_to_rad(_gap_deg)) / tan(half_v) * (vp.y * 0.5)
	var tick := 10.0 * vp.y / 720.0
	var w := maxf(2.0, 2.0 * vp.y / 720.0)
	var col := Color(1, 1, 1, 0.95)
	var shadow := Color(0, 0, 0, 0.5)
	for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var a: Vector2 = c + d * gap
		var b: Vector2 = c + d * (gap + tick)
		draw_line(a + Vector2(1, 1), b + Vector2(1, 1), shadow, w)
		draw_line(a, b, col, w)
	if player.aiming:
		draw_circle(c, w, col)
