class_name PostMatch
extends Control
## After the match: victory / defeat, both players side by side with the final score,
## a stats table (better number in lime) and what happened each round (or each kill in
## Kills mode). The host takes everyone back to the lobby from here.
## Built from the "summary" the host sends with MATCH_END (MatchStats.to_dict()).

const COP_BLUE := Color(0.2, 0.36, 0.75)
const ROBBER_RED := Color(0.72, 0.22, 0.18)
const LOSS_RED := Color(0.95, 0.35, 0.3)

var _sum: Dictionary = {}
var _ids: Array = []          # [left, right]: cop first
var _winner := 0
var _scores: Dictionary = {}  # MatchManager.scores, plus a merged entry per side of several


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var ev: Dictionary = MatchManager.last_event
	_sum = ev.get("summary", {})
	_winner = int(ev.get("winner", 0))
	_scores = MatchManager.scores.duplicate(true)
	var players: Dictionary = _sum.get("players", {})
	for side in ["cop", "robber"]:
		var team := []
		for id in players:
			if str(players[id].get("side", "")) == side:
				team.append(int(id))
		if team.size() > 1:
			_ids.append(_merge_team(side, team, -1 - _ids.size()))
		else:
			_ids.append_array(team)
	for id in players:
		if not _ids.has(int(id)) and str(players[id].get("side", "")) == "":
			_ids.append(int(id))

	var me := Net.my_id()
	var title := "Draw"
	var col := UI.TEXT
	if _winner != 0 and _ids.has(me):
		title = "Victory" if _winner == me else "Defeat"
		col = UI.LIME if _winner == me else LOSS_RED
	elif _winner != 0:
		title = "%s wins" % _name(_winner)
	add_child(UI.backdrop(title))

	var page := UI.vbox(12)
	var head := UI.vbox(0)
	head.add_child(UI.heading(title, 64, col))
	head.add_child(UI.label(_subtitle(), 17, UI.DIM))
	page.add_child(head)

	var body := UI.hbox(16)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	var left := UI.vbox(14)
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.add_child(_score_row())
	var stats_scroll := ScrollContainer.new()
	stats_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	stats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stats_scroll.add_child(_stats_table())
	var stats_panel := UI.titled_panel("Match stats", stats_scroll)
	stats_panel.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(stats_panel)
	body.add_child(left)
	var rounds_mode := str(MatchManager.settings.get("mode", "rounds")) == "rounds"
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(_timeline(rounds_mode))
	var tl := UI.titled_panel("Rounds" if rounds_mode else "Kills", scroll)
	tl.custom_minimum_size = Vector2(520, 0)
	body.add_child(tl)
	page.add_child(body)

	var bottom := UI.hbox(12)
	var fill := Control.new()
	fill.size_flags_horizontal = SIZE_EXPAND_FILL
	bottom.add_child(fill)
	if Net.is_host():
		var back := UI.lime_button("Back to lobby", func(): MatchManager.return_to_lobby())
		back.custom_minimum_size = Vector2(280, 52)
		bottom.add_child(back)
	else:
		var wait := UI.label("The host takes you both back to the lobby.", 16, UI.DIM)
		wait.size_flags_vertical = SIZE_SHRINK_CENTER
		bottom.add_child(wait)
		var leave := UI.button("Leave", func(): Net.leave())
		leave.custom_minimum_size = Vector2(160, 52)
		bottom.add_child(leave)
	page.add_child(bottom)
	add_child(UI.margins(page, 32))


## A side with several people (you against several AIs) is shown as one card and one
## column: its stats added up (longest kill: the longest). Returns its made-up id.
func _merge_team(side: String, team: Array, tid: int) -> int:
	var sum := {"side": side, "name": "", "longest_kill_m": 0.0}
	var sc := {"rounds": 0, "kills": 0, "deaths": 0}
	var first := _p(int(team[0]))
	var bots: Dictionary = Data.tables.get("bots", {}).get("names", {})
	var base := str(first.get("name", "AI")).trim_suffix(" 1")
	sum.name = "%d × %s" % [team.size(), bots.get(str(Net.players.get(int(team[0]), {}).get("bot", "")), base)]
	for id: int in team:
		var p := _p(id)
		for key in p:
			if key == "longest_kill_m":
				sum[key] = maxf(float(sum[key]), float(p[key]))
			elif (p[key] is int or p[key] is float) and key != "side":
				sum[key] = float(sum.get(key, 0)) + float(p[key])
		var ms: Dictionary = MatchManager.scores.get(id, {})
		sc.rounds = maxi(int(sc.rounds), int(ms.get("rounds", 0)))
		sc.kills += int(ms.get("kills", 0))
		sc.deaths += int(ms.get("deaths", 0))
		if id == _winner:
			_winner = tid
	(_sum.players as Dictionary)[tid] = sum
	_scores[tid] = sc
	return tid


func _subtitle() -> String:
	var parts := []
	var scores: Dictionary = _scores
	var rounds_mode := str(MatchManager.settings.get("mode", "rounds")) == "rounds"
	if _ids.size() >= 2:
		var key := "rounds" if rounds_mode else "kills"
		parts.append("%s %d - %d" % ["Rounds" if rounds_mode else "Kills",
			int(scores.get(_ids[0], {}).get(key, 0)), int(scores.get(_ids[1], {}).get(key, 0))])
	parts.append("fought %s" % _clock(float(_sum.get("fight_s", 0.0))))
	parts.append("match %s" % _clock(float(_sum.get("duration_s", 0.0))))
	var map_names := {"gas_station": "Gas station block", "training_yard": "Training yard"}
	parts.append(str(map_names.get(str(MatchManager.settings.get("map", "")), "")))
	return "  •  ".join(parts.filter(func(p): return str(p) != ""))


# ---------------------------------------------------------------- players and score

func _score_row() -> Control:
	var row := UI.hbox(14)
	for i in _ids.size():
		if i == 1:
			var vs := UI.heading("VS", 36, UI.DIM)
			vs.size_flags_vertical = SIZE_SHRINK_CENTER
			row.add_child(vs)
		row.add_child(_player_card(_ids[i], i == 1))
	return row


func _player_card(id: int, mirror: bool) -> Control:
	var p: Dictionary = _p(id)
	var side := str(p.get("side", ""))
	var rounds_mode := str(MatchManager.settings.get("mode", "rounds")) == "rounds"
	var score := int(_scores.get(id, {}).get("rounds" if rounds_mode else "kills", 0))
	var row := UI.hbox(16)
	var info := UI.vbox(2)
	var badge := UI.label(" %s " % side.to_upper(), 15, Color.WHITE)
	badge.add_theme_font_override("font", UI.font(700, true))
	var bs := StyleBoxFlat.new()
	bs.bg_color = COP_BLUE if side == "cop" else ROBBER_RED
	bs.content_margin_left = 6
	bs.content_margin_right = 6
	badge.add_theme_stylebox_override("normal", bs)
	badge.size_flags_horizontal = SIZE_SHRINK_END if mirror else SIZE_SHRINK_BEGIN
	info.add_child(badge)
	var nm := UI.heading(str(p.get("name", "?")), 30, UI.LIME if id == Net.my_id() else UI.TEXT)
	info.add_child(nm)
	var tag := UI.label("WINNER" if id == _winner else "", 15, UI.LIME)
	info.add_child(tag)
	info.size_flags_horizontal = SIZE_EXPAND_FILL
	var big := UI.heading(str(score), 60, UI.LIME if id == _winner else UI.TEXT)
	if mirror:
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(big)
		row.add_child(info)
	else:
		row.add_child(info)
		row.add_child(big)
	var pan := UI.panel(row, 12)
	pan.size_flags_horizontal = SIZE_EXPAND_FILL
	if id == _winner:
		var sb := (pan.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
		sb.border_color = UI.LIME
		for s in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			sb.set_border_width(s, 2)
		pan.add_theme_stylebox_override("panel", sb)
	return pan


# ---------------------------------------------------------------- stats table

func _stats_table() -> Control:
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 24)
	g.add_theme_constant_override("v_separation", 0)
	g.size_flags_horizontal = SIZE_EXPAND_FILL
	var rounds_mode := str(MatchManager.settings.get("mode", "rounds")) == "rounds"
	# [label, key or callable, better: 1 higher / -1 lower / 0 neither, format]
	var rows := []
	if rounds_mode:
		rows.append(["Rounds won", "rounds_won", 1, "%d"])
	rows.append_array([
		["Kills", "kills", 1, "%d"],
		["Deaths", "deaths", -1, "%d"],
		["Damage dealt", "damage_dealt", 1, "%d"],
		["Damage taken", "damage_taken", -1, "%d"],
		["Accuracy", "accuracy", 1, "acc"],
		["Headshots", "headshots", 1, "%d"],
		["Longest kill", "longest_kill_m", 1, "%.0f m"],
		["Shots fired", "shots", 0, "%d"],
		["Healing used", "heals_used", 0, "%d"],
		["Plates used", "plates_used", 0, "%d"],
		["Grenades thrown", "grenades", 0, "%d"],
	])
	var head_l := UI.label(_name(_ids[0]) if _ids.size() > 0 else "", 15, UI.DIM)
	head_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head_l.size_flags_horizontal = SIZE_EXPAND_FILL
	g.add_child(head_l)
	g.add_child(UI.label("", 15))
	var head_r := UI.label(_name(_ids[1]) if _ids.size() > 1 else "", 15, UI.DIM)
	head_r.size_flags_horizontal = SIZE_EXPAND_FILL
	g.add_child(head_r)
	for r in rows:
		var a := _value(_ids[0], r[1]) if _ids.size() > 0 else -1.0
		var b := _value(_ids[1], r[1]) if _ids.size() > 1 else -1.0
		var better := int(r[2])
		var a_best := better != 0 and a != b and ((a > b) == (better > 0))
		var b_best := better != 0 and a != b and not a_best
		var la := UI.heading(_fmt(_ids[0], r[1], r[3], a), 21, UI.LIME if a_best else UI.TEXT)
		la.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		la.size_flags_horizontal = SIZE_EXPAND_FILL
		g.add_child(la)
		var mid := UI.label(str(r[0]).to_upper(), 15, UI.DIM)
		mid.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mid.custom_minimum_size = Vector2(170, 0)
		mid.size_flags_vertical = SIZE_SHRINK_CENTER
		g.add_child(mid)
		var lb := UI.heading(_fmt(_ids[1], r[1], r[3], b) if _ids.size() > 1 else "", 21, UI.LIME if b_best else UI.TEXT)
		lb.size_flags_horizontal = SIZE_EXPAND_FILL
		g.add_child(lb)
	return g


func _value(id: int, key: String) -> float:
	var p := _p(id)
	if key == "accuracy":
		var shots := int(p.get("shots", 0))
		return float(p.get("hits", 0)) / shots if shots > 0 else 0.0
	return float(p.get(key, 0))


func _fmt(id: int, key: String, f: String, v: float) -> String:
	if f == "acc":
		var p := _p(id)
		return "%d%%  (%d/%d)" % [roundi(v * 100.0), int(p.get("hits", 0)), int(p.get("shots", 0))]
	if f == "%d":
		return "%d" % int(v)
	return f % v


# ---------------------------------------------------------------- timeline

func _timeline(rounds_mode: bool) -> Control:
	var col := UI.vbox(8)
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	if rounds_mode:
		for r: Dictionary in _sum.get("rounds", []):
			var winner := int(r.get("winner", 0))
			var how: Dictionary = r.get("how", {})
			var line := "Time up, nobody won" if winner == 0 else "%s won" % _name(winner)
			col.add_child(_line("R%d" % int(r.round), winner, line, _how_text(how, winner), _clock(float(r.duration_s))))
	else:
		for e: Dictionary in _sum.get("events", []):
			var k := int(e.killer)
			var line := "%s killed %s" % [_name(k), _name(int(e.victim))] if k != 0 and k != int(e.victim) else "%s died" % _name(int(e.victim))
			col.add_child(_line("", k, line, _how_text(e, k), ""))
	if col.get_child_count() == 0:
		col.add_child(UI.label("Nothing recorded.", 15, UI.DIM))
	return col


func _line(tag: String, who: int, text: String, detail: String, right: String) -> Control:
	var row := UI.hbox(10)
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(4, 0)
	var side := str(_p(who).get("side", ""))
	bar.color = COP_BLUE if side == "cop" else (ROBBER_RED if side == "robber" else Color(1, 1, 1, 0.2))
	row.add_child(bar)
	if tag != "":
		var t := UI.heading(tag, 24, UI.DIM)
		t.custom_minimum_size = Vector2(44, 0)
		row.add_child(t)
	var mid := UI.vbox(0)
	mid.size_flags_horizontal = SIZE_EXPAND_FILL
	mid.add_child(UI.label(text, 18, UI.LIME if who == Net.my_id() else UI.TEXT))
	if detail != "":
		mid.add_child(UI.label(detail, 14, UI.DIM))
	row.add_child(mid)
	if right != "":
		var r := UI.label(right, 18, UI.DIM)
		r.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(r)
	return UI.panel(row, 10)


func _how_text(e: Dictionary, killer: int) -> String:
	if e.is_empty() or killer == 0:
		return ""
	var parts := []
	var w := str(e.get("weapon", ""))
	if w != "":
		parts.append(w)
	if bool(e.get("headshot", false)):
		parts.append("headshot")
	if float(e.get("distance", 0.0)) > 0.0:
		parts.append("%d m" % roundi(float(e.distance)))
	if e.has("t"):
		parts.append("at %s" % _clock(float(e.t)))
	return "  •  ".join(parts)


# ---------------------------------------------------------------- helpers

func _p(id: int) -> Dictionary:
	var players: Dictionary = _sum.get("players", {})
	return players.get(id, players.get(str(id), {}))


func _name(id: int) -> String:
	var n := str(_p(id).get("name", ""))
	return n if n != "" else Net.player_name(id)


static func _clock(s: float) -> String:
	var t := int(round(s))
	return "%d:%02d" % [t / 60, t % 60]
