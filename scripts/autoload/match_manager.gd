extends Node
## Match flow, run by the host and mirrored on the other player:
##   LOBBY -> COUNTDOWN -> ACTIVE -> ROUND_END -> COUNTDOWN ... -> MATCH_END -> LOBBY
## Only the host changes state; every change is broadcast so both screens agree.
## Gameplay code reports deaths with report_kill() (host) / report_my_death() (anyone).

signal state_changed(new_state: int)
signal settings_changed
signal score_changed
signal player_killed(event: Dictionary)   # {"killer", "victim", "credited", ...}
signal respawn_due(peer_id: int)           # Kills mode: host tells arena to respawn someone

enum State { LOBBY, COUNTDOWN, ACTIVE, ROUND_END, MATCH_END }
const STATE_LABELS := ["Lobby", "Get ready", "Fight!", "Round over", "Match over"]

var settings: Dictionary = {}
var state: int = State.LOBBY
var time_left := -1.0            # seconds; negative = no timer
var round_number := 0
var scores: Dictionary = {}      # copy of rules.scores, synced to both players
var last_event: Dictionary = {}
var rules := MatchRules.new()
var stats := MatchStats.new()     # host: what happened, for the post-match summary
var _respawns: Dictionary = {}   # host only: peer_id -> seconds until respawn
## Host: players whose game is still loading the map. The first countdown waits for
## them (up to LOAD_WAIT_MAX_S) so they get the full time to pick their kit.
var _loading: Dictionary = {}
var _load_wait := 0.0
const LOAD_WAIT_MAX_S := 15.0
const MAX_TIMER_STEP_S := 0.25   # host: a long frame (loading) doesn't eat the countdown


func _ready() -> void:
	settings = Data.match_settings_defaults()


func state_label() -> String:
	return STATE_LABELS[state]


func is_fighting() -> bool:
	return state == State.ACTIVE


# ---------------------------------------------------------------- settings

func set_setting(key: String, value) -> void:
	if not Net.is_host() or state != State.LOBBY:
		return
	settings[key] = _clamp_setting(key, value)
	_sync_settings.rpc(settings)


func apply_settings_from_host(s: Dictionary) -> void:
	settings = s.duplicate(true)
	settings_changed.emit()


func _clamp_setting(key: String, value):
	for entry in Data.match_schema():
		if entry.key != key:
			continue
		match str(entry.type):
			"int":
				return clampi(int(value), int(entry.get("min", 0)), int(entry.get("max", 999999)))
			"float":
				return clampf(float(value), float(entry.get("min", 0.0)), float(entry.get("max", 999999.0)))
			"bool":
				if value is String:   # from --set=key:true on the command line
					return ["true", "1", "yes", "on"].has((value as String).to_lower())
				return bool(value)
			"enum":
				return value if entry.options.has(value) else entry.options[0]
	return value


@rpc("authority", "call_local", "reliable")
func _sync_settings(s: Dictionary) -> void:
	settings = s
	settings_changed.emit()


# ---------------------------------------------------------------- flow (host)

func can_start() -> bool:
	return Net.is_host() and state == State.LOBBY and Net.all_ready()


func start_match() -> void:
	if not can_start():
		return
	var sides := {}
	for id in Net.players:
		sides[id] = Net.side_of(id)
	rules.setup(settings, Net.players.keys(), sides)
	var who := {}
	for id in Net.players:
		who[id] = {"name": Net.player_name(id), "side": Net.side_of(id)}
	stats.begin(who, now_s())
	round_number = 0
	_respawns.clear()
	print("Match: starting (%s)" % settings.mode)
	_loading.clear()
	_load_wait = 0.0
	for id in multiplayer.get_peers():
		_loading[id] = true
	_next_round()


## The arena has loaded on this game (the countdown waits for the other player's).
func arena_loaded() -> void:
	if not Net.is_host() and Net.is_online():
		_report_loaded.rpc_id(1)


@rpc("any_peer", "reliable")
func _report_loaded() -> void:
	if multiplayer.is_server() and _loading.has(multiplayer.get_remote_sender_id()):
		_loading.erase(multiplayer.get_remote_sender_id())
		if _loading.is_empty():
			_restart_countdown()


func _restart_countdown() -> void:
	_loading.clear()
	if state == State.COUNTDOWN:
		_set_state(State.COUNTDOWN, float(settings.pre_round_countdown_s))


func return_to_lobby(event: Dictionary = {}) -> void:
	if not Net.is_host():
		return
	Net.clear_ready()
	_set_state(State.LOBBY, -1.0, event)


## Seconds on this game's clock (for the match stats).
func now_s() -> float:
	return Time.get_ticks_msec() / 1000.0


## Host only. killer may be 0 or == victim for self-kills.
func report_kill(killer: int, victim: int) -> void:
	if not Net.is_host() or state != State.ACTIVE:
		return
	stats.kill(killer, victim, round_number, now_s())
	var res := rules.on_kill(killer, victim)
	_handle_result(res)


## Anyone: "I just died" (used by self-kills and the dev F5 key).
func report_my_death(killer: int = 0) -> void:
	if Net.is_host():
		report_kill(killer, Net.my_id())
	else:
		_req_my_death.rpc_id(1, killer)


@rpc("any_peer", "reliable")
func _req_my_death(killer: int) -> void:
	if multiplayer.is_server():
		report_kill(killer, multiplayer.get_remote_sender_id())


func on_player_left(_id: int) -> void:
	if state != State.LOBBY:
		return_to_lobby({"type": "opponent_left"})


func _next_round() -> void:
	round_number += 1
	rules.new_round()
	_set_state(State.COUNTDOWN, float(settings.pre_round_countdown_s))


func _fight_time_limit() -> float:
	var t := float(settings.match_time_limit_s if settings.mode == "kills" else settings.round_time_limit_s)
	return t if t > 0.0 else -1.0


func _handle_result(res: Dictionary) -> void:
	var rounds_mode := str(settings.get("mode", "rounds")) == "rounds"
	if res.round_over and rounds_mode:
		stats.round_over(round_number, int(res.get("winner", 0)), now_s())
	if res.match_over:
		stats.match_over(now_s(), rounds_mode)
		res = res.duplicate()
		res.summary = stats.to_dict(now_s())
		_set_state(State.MATCH_END, -1.0, res)
	elif res.round_over:
		_set_state(State.ROUND_END, float(settings.round_end_delay_s), res)
	else:
		if not rounds_mode:          # Rounds mode: one life; you're out until the next round
			_respawns[res.victim] = float(settings.respawn_delay_s)
		_set_state(state, time_left, res)


func _process(delta: float) -> void:
	var waiting := Net.is_host() and state == State.COUNTDOWN and not _loading.is_empty()
	if waiting:
		_load_wait += delta
		if _load_wait > LOAD_WAIT_MAX_S:
			_restart_countdown()
	elif time_left > 0.0:
		time_left = maxf(0.0, time_left - (minf(delta, MAX_TIMER_STEP_S) if Net.is_host() else delta))
	if not Net.is_host():
		return
	for id in _respawns.keys():
		_respawns[id] -= delta
		if _respawns[id] <= 0.0:
			_respawns.erase(id)
			respawn_due.emit(id)
	match state:
		State.COUNTDOWN:
			if time_left <= 0.0:
				stats.round_started(now_s())
				_set_state(State.ACTIVE, _fight_time_limit())
		State.ACTIVE:
			if time_left == 0.0:
				_handle_result(rules.on_time_up())
		State.ROUND_END:
			if time_left <= 0.0:
				_next_round()


func _set_state(s: int, t: float, event: Dictionary = {}) -> void:
	_sync_state.rpc(s, t, round_number, rules.scores, event)


@rpc("authority", "call_local", "reliable")
func _sync_state(s: int, t: float, round_no: int, score: Dictionary, event: Dictionary) -> void:
	var changed := s != state
	state = s
	time_left = t
	round_number = round_no
	scores = score.duplicate(true)
	last_event = event
	if event.get("type", "") == "kill":
		player_killed.emit(event)
	score_changed.emit()
	if changed:
		print("Match: %s (round %d) %s" % [state_label(), round_number, JSON.stringify(event)])
		state_changed.emit(state)


## Local reset without networking (used when leaving a session).
func reset_to_lobby_local() -> void:
	var changed := state != State.LOBBY
	state = State.LOBBY
	time_left = -1.0
	_loading.clear()
	round_number = 0
	scores.clear()
	last_event = {}
	_respawns.clear()
	settings = Data.match_settings_defaults()
	settings_changed.emit()
	if changed:
		state_changed.emit(state)
