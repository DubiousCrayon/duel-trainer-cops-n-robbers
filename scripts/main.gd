extends Node
## Root scene: swaps between menu, settings, lobby and arena based on network
## and match state. Also handles dev command-line options (see README).

const MainMenu := preload("res://scripts/ui/main_menu.gd")
const SettingsMenu := preload("res://scripts/ui/settings_menu.gd")
const Lobby := preload("res://scripts/ui/lobby.gd")
const Arena := preload("res://scripts/game/arena.gd")
const SUMMARY_DELAY_S := 3.5        # VICTORY / DEFEAT banner, then the post-match summary

var _current: Node
var _current_kind := ""
var _dev := {}


func _ready() -> void:
	# The project stays "Duel Trainer" (its old name) so saved settings keep their folder; the window shows the full name.
	get_window().title = "Cops & Robbers Combat Trainer"
	GameAudio.add_limiter()
	Net.session_started.connect(func(): _go("lobby"))
	Net.session_ended.connect(func(reason): _go("menu", reason))
	MatchManager.state_changed.connect(_on_match_state)
	_go("menu")
	_parse_dev_args()


func _go(kind: String, message := "") -> void:
	if _current:
		_current.name = "_old"
		_current.queue_free()
	_current_kind = kind
	match kind:
		"menu":
			var m := MainMenu.new()
			m.status_message = message
			m.open_settings.connect(func(): _go("settings"))
			_current = m
		"settings":
			var s := SettingsMenu.new()
			s.closed.connect(func(): _go("menu"))
			_current = s
		"lobby":
			_current = Lobby.new()
		"arena":
			_current = Arena.new()
		"summary":
			_current = PostMatch.new()
	# Fixed names so node paths (used by RPCs) match on both players' games.
	_current.name = kind.capitalize()
	add_child(_current)


func _on_match_state(s: int) -> void:
	if not Net.is_online():
		return
	if s == MatchManager.State.LOBBY:
		if _current_kind != "lobby":
			_go("lobby")
	elif s == MatchManager.State.MATCH_END:
		# Let the VICTORY / DEFEAT banner show, then the post-match summary.
		get_tree().create_timer(SUMMARY_DELAY_S).timeout.connect(func():
			if MatchManager.state == MatchManager.State.MATCH_END and _current_kind == "arena":
				_go("summary"))
	elif _current_kind != "arena":
		_go("arena")


# ---------------------------------------------------------------- dev / automated testing
# Usage:  godot --path . -- --host --name=A --auto-ready --auto-start
#         godot --path . -- --join=127.0.0.1 --name=B --auto-ready
# Extra:  --dev-move=move_forward+sprint (hold actions once the fight starts)
#         --port=N  --set=key:value,key:value (host match settings)
#         --die-every=SECONDS (report own death that long into each fight)
#         --quit-on-match-end
#         --dev-nades=gas:2+smoke:1  (grenades in your kit; read by the lobby)
#         --dev-guns=harris500+lbr44  (primary+secondary ids; read by the lobby)
#         --dev-cam=x,y,z:tx,ty,tz  (screenshots: a fixed camera looking at a point)
#         --screenshot=out.png --screenshot-delay=S [--screenshot-state=1] (delay counted from that match state)
#         --dev-kit=<kit id> --dev-pick-lag=S  (pick at the last moment / send the pick late)
#         --dev-hurt=N[:gas]  take N damage when the fight starts (gas ignores armor)
#         --dev-press=action@seconds[~hold],... (press actions that long into the fight)
#         --dev-blast=kind:metres@seconds[:side],...  (host: set off a frag/flash/smoke/gas that far
#             ahead of you (side: metres to the right) that long into the fight)
#         --dev-hand-log  (print what the local player holds whenever it changes)
#         --dev-front-cam[=prefix]  (a camera facing you; with a prefix, frames of a plate going on, slowed down)
#         --bot=easy|normal|hard|expert  (host: add the AI opponent)  --bots=N  (1-5 of them)
#         --side=cop|robber  (host: your seat; a joiner with --auto-ready takes the open one)
#         --bot-kit=<kit id>|random  (host: the AI's loadout)

func _parse_dev_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_dev[kv[0]] = kv[1] if kv.size() > 1 else "true"
	if _dev.is_empty():
		return
	if _dev.has("dev-open"):            # screenshots: open the settings screen directly
		if str(_dev["dev-open"]) == "summary":
			_fake_summary()
		_go(str(_dev["dev-open"]))
	var port := int(_dev.get("port", Net.DEFAULT_PORT))
	var name := str(_dev.get("name", Settings.player_name))
	if _dev.has("host"):
		Net.host(port, name)
		if _dev.has("set"):
			for pair in str(_dev.set).split(","):
				var p := pair.split(":")
				if p.size() == 2:
					MatchManager.set_setting(p[0], p[1] if not p[1].is_valid_float() else float(p[1]))
		if _dev.has("bot"):
			Net.set_bot(str(_dev.bot), int(_dev.get("bots", 1)))
			if _dev.has("bot-kit"):         # the AI's kit id ("random" = a new one each round)
				Net.set_bot_kit("" if str(_dev["bot-kit"]) == "random" else str(_dev["bot-kit"]))
	elif _dev.has("join"):
		Net.join(str(_dev.join), port, name)
	if _dev.has("auto-ready"):
		Net.session_started.connect(func(): Net.set_ready.call_deferred(true))
		Net.players_changed.connect(_dev_ready_again)
		if Net.is_host():
			Net.set_ready(true)
	if _dev.has("auto-start"):
		Net.players_changed.connect(_dev_try_start)
		_dev_try_start.call_deferred()     # vs the AI nobody else joins to trigger it
	if _dev.has("dev-track"):
		# Test only: keep the crosshair on the opponent's chest as shown on THIS screen.
		get_tree().physics_frame.connect(func():
			if not (_current is Node3D) or _current.get("local_player") == null:
				return
			var me: Player = _current.local_player
			var opp: Player = _current.players.get(Net.opponent_id())
			if opp == null or me.cam == null:
				return
			var from: Vector3 = me.cam.camera.global_position
			var to: Vector3 = opp.global_position + Vector3(0, opp.current_height() * 0.72, 0) + opp.velocity * 0.035
			var d := (to - from).normalized()
			me.cam.yaw = atan2(-d.x, -d.z) - me.cam.recoil.x
			me.cam.pitch = asin(d.y) - me.cam.recoil.y)
	if _dev.has("dev-pitch"):
		MatchManager.state_changed.connect(func(s):
			if s == MatchManager.State.ACTIVE and _current.get("local_player"):
				_current.local_player.cam.pitch = deg_to_rad(float(_dev["dev-pitch"])))
	if _dev.has("dev-dodger"):
		var dd := DevDodger.new()
		dd.style = str(_dev["dev-dodger"])
		dd.run_s = float(_dev.get("dev-dodger-time", "90"))
		dd.main = self
		dd.seed_n = int(_dev.get("dev-dodger-seed", "7"))
		dd.watch = _dev.has("dev-dodger-watch")
		if _dev.has("dev-dodger-home"):
			var hv := str(_dev["dev-dodger-home"]).split_floats(",")
			dd.home = Vector3(hv[0], 0, hv[1])
		add_child(dd)
	if _dev.has("dev-move"):
		MatchManager.state_changed.connect(func(s):
			if s == MatchManager.State.ACTIVE:
				for a in str(_dev["dev-move"]).split("+"):
					Input.action_press(a))
	if _dev.has("dev-hurt") or _dev.has("dev-press") or _dev.has("dev-blast"):
		MatchManager.state_changed.connect(_dev_script)
	if _dev.has("dev-cam"):
		MatchManager.state_changed.connect(func(st):
			if st == MatchManager.State.ACTIVE and _current is Node3D:
				var parts := str(_dev["dev-cam"]).split(":")
				var a := parts[0].split_floats(",")
				var b := parts[1].split_floats(",")
				var cam := Camera3D.new()
				cam.fov = 60
				cam.far = 800
				_current.add_child(cam)
				cam.global_position = Vector3(a[0], a[1], a[2])
				cam.look_at(Vector3(b[0], b[1], b[2]))
				cam.current = true)
	if _dev.has("log-speed"):
		var t := Timer.new()
		t.wait_time = 0.5
		t.autostart = true
		add_child(t)
		t.timeout.connect(func():
			if _current is Node3D and _current.get("local_player"):
				var p: Player = _current.local_player
				print("DEV: pos %s  speed %.2f m/s  floor %s" % [p.global_position.snappedf(0.01), Vector2(p.velocity.x, p.velocity.z).length(), p.is_on_floor()])
				for other in _current.players.values():
					if other != p:
						print("DEV: remote %s at %s" % [other.display_name, other.global_position.snappedf(0.01)])
				for c in _current.cars.values():
					print("DEV: car %s at %s  %.1f km/h  driver %d  sim %s" % [c.name, c.global_position.snappedf(0.01), c.speed_kmh(), c.driver, c.is_sim()]))
	if _dev.has("die-every"):
		MatchManager.state_changed.connect(_dev_die_later)
	if _dev.has("quit-on-match-end"):
		MatchManager.state_changed.connect(func(s):
			if s == MatchManager.State.MATCH_END:
				print("DEV: match over, scores %s" % JSON.stringify(MatchManager.scores))
				print("DEV: summary %s" % JSON.stringify(MatchManager.last_event.get("summary", {})))
				get_tree().create_timer(1.0).timeout.connect(func(): get_tree().quit()))
	Net.session_ended.connect(func(reason): print("DEV: session ended: %s" % reason))
	if _dev.has("screenshot"):
		var shoot := func():
			get_tree().create_timer(float(_dev.get("screenshot-delay", 3.0))).timeout.connect(func():
				get_viewport().get_texture().get_image().save_png(str(_dev.screenshot))
				get_tree().quit())
		if _dev.has("screenshot-state"):     # count the delay from entering this match state (1 = countdown)
			var want := int(_dev["screenshot-state"])
			var done := [false]
			MatchManager.state_changed.connect(func(st):
				if st == want and not done[0]:
					done[0] = true
					shoot.call())
		else:
			shoot.call()


## --dev-open=summary: a made-up 3-1 match, to look at the post-match screen.
## --dev-team=N: against N AIs instead of one person.
func _fake_summary() -> void:
	var st := MatchStats.new()
	var me := Net.my_id()
	var team := int(_dev.get("dev-team", 0))
	var foes := [2] if team <= 0 else range(Net.BOT_ID, Net.BOT_ID + team)
	var who := {me: {"name": "You", "side": "cop"}}
	for i in foes.size():
		who[foes[i]] = {"name": "Brother" if team <= 0 else "Bot (Hard) %d" % (i + 1), "side": "robber"}
	st.begin(who, 0.0)
	var t := 10.0
	var f := func(i: int) -> int: return int(foes[i % foes.size()])
	for r in [[me, f.call(0), "AP Scalar", true, 18.0], [f.call(1), me, "KL-545", false, 31.0], [me, f.call(2), "AP Scalar", false, 9.0], [me, f.call(3), "DP-9", true, 6.5]]:
		st.round_started(t)
		for i in 30:
			st.shot(r[0], 1)
			st.shot(r[1], 1)
		for i in 14:
			st.hit(r[0], i < 2)
		for i in 6:
			st.hit(r[1], false)
		st.damage(r[1], r[0], 70, "", false, 0.0)
		st.damage(r[0], r[1], 180, r[2], r[3], r[4])
		st.item_used(r[1], "plate")
		st.grenade(r[0])
		t += 40.0 + r[4]
		st.kill(r[0], r[1], st.rounds.size() + 1, t)
		st.round_over(st.rounds.size() + 1, r[0], t)
		t += 15.0
	MatchManager.scores = {me: {"rounds": 3, "kills": 3, "deaths": 1}}
	for id in foes:
		MatchManager.scores[id] = {"rounds": 1, "kills": 1 if id == f.call(1) else 0, "deaths": 1}
	MatchManager.last_event = {"type": "kill", "winner": me, "summary": st.to_dict(t)}


func _dev_script(s: int) -> void:
	if s != MatchManager.State.ACTIVE or not (_current is Node3D):
		return
	var combat: Node = _current.combat
	await get_tree().create_timer(0.3).timeout
	if _dev.has("dev-hurt"):
		for part in str(_dev["dev-hurt"]).split("+"):
			var p := part.split(":")
			combat.request_self_damage(int(p[0]), p.size() > 1 and p[1] == "gas")
	if _dev.has("dev-blast"):
		_dev_blasts()
	if not _dev.has("dev-press"):
		return
	var t0 := Time.get_ticks_msec() / 1000.0
	var steps := []
	for e in str(_dev["dev-press"]).split(","):
		var p := e.split("@")
		var tt := p[1].split("~")
		steps.append([float(tt[0]), p[0], float(tt[1]) if tt.size() > 1 else 0.0])
	steps.sort_custom(func(a, b): return a[0] < b[0])
	for st in steps:
		var wait: float = float(st[0]) - (Time.get_ticks_msec() / 1000.0 - t0)
		if wait > 0.0:
			await get_tree().create_timer(wait).timeout
		print("DEV: press %s" % st[1])
		var ev := InputEventAction.new()
		ev.action = st[1]
		ev.pressed = true
		Input.parse_input_event(ev)
		var action: String = st[1]
		var release := func():
			var up := InputEventAction.new()
			up.action = action
			Input.parse_input_event(up)
		if float(st[2]) > 0.0:
			get_tree().create_timer(float(st[2])).timeout.connect(release)
		else:
			await get_tree().process_frame
			release.call()


func _dev_blasts() -> void:
	for e in str(_dev["dev-blast"]).split(","):
		var p := e.split("@")
		var what := p[0].split(":")
		var when := p[1].split(":")
		get_tree().create_timer(float(when[0])).timeout.connect(func():
			var me: Player = _current.players.get(Net.my_id()) if _current is Node3D else null
			if me == null or not Net.is_host():
				return
			var fwd: Vector3 = me.cam.forward_flat()
			var right := fwd.cross(Vector3.UP)
			var at := me.global_position + fwd * float(what[1]) + right * (float(when[1]) if when.size() > 1 else 0.0)
			print("DEV: %s at %.1f m" % [what[0], float(what[1])])
			_current.grenades._detonate.rpc(0, what[0], Net.my_id(), at))


func _dev_ready_again() -> void:
	if MatchManager.state == MatchManager.State.LOBBY and Net.players.has(Net.my_id()) and not Net.players[Net.my_id()].ready:
		if Net.side_of(Net.my_id()) == "":          # take the open seat first
			for s in Net.SIDES:
				if Net.seat_holder(s) == 0:
					Net.request_side(s)
					return
		Net.set_ready(true)


func _dev_try_start() -> void:
	if Net.players.size() >= 2 and MatchManager.can_start():
		MatchManager.start_match.call_deferred()


func _dev_die_later(s: int) -> void:
	if s != MatchManager.State.ACTIVE:
		return
	var r := MatchManager.round_number
	while true:
		await get_tree().create_timer(float(_dev["die-every"])).timeout
		if not MatchManager.is_fighting() or MatchManager.round_number != r:
			return
		print("DEV: reporting my death in round %d" % r)
		MatchManager.report_my_death(Net.opponent_id())
