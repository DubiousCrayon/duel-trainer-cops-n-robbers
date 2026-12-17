extends Node
## Two-player networking. One player hosts (acts as the server), the other joins
## by IP address (use your Tailscale IP to avoid router setup).
##
## The host is the authority for match state, loadouts and data tables. When the
## other player joins, the host sends its data tables and match settings so both
## games run with identical numbers.

signal session_started              # we are now hosting, or the host accepted us
signal session_ended(reason: String)
signal players_changed

const DEFAULT_PORT := 24565
const PROTOCOL_VERSION := 1
## The AI opponents' ids in `players` (never real network peers: the host runs them):
## BOT_ID, BOT_ID + 1, ... up to MAX_BOTS of them, all on the same side.
const BOT_ID := 900000001
const MAX_BOTS := 5

## peer_id -> {"name": String, "ready": bool, "loadout": Dictionary}
var players: Dictionary = {}
var _pending_name := ""
## Client: our latest pick, kept over the host's copies until the host has it, so our
## own guns never wait for a round trip (pick_seq in players[id] says what the host has).
var _my_pick: Dictionary = {}
var _my_pick_seq := 0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_online() -> bool:
	var p := multiplayer.multiplayer_peer
	return p != null and not (p is OfflineMultiplayerPeer) \
		and p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func is_host() -> bool:
	return is_online() and multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id()


func opponent_id() -> int:
	for id in players:
		if id != my_id():
			return id
	return 0


func is_bot(id: int) -> bool:
	return id >= BOT_ID and id < BOT_ID + MAX_BOTS


func has_bot() -> bool:
	return players.has(BOT_ID)


func bot_ids() -> Array:
	var out := []
	for i in MAX_BOTS:
		if players.has(BOT_ID + i):
			out.append(BOT_ID + i)
	return out


func bot_count() -> int:
	return bot_ids().size()


## Everyone on the other side from id (alive or not).
func enemies_of(id: int) -> Array:
	var side := side_of(id)
	return players.keys().filter(func(o): return o != id and (side == "" or side_of(o) != side))


## The peer that simulates a player or car: the bot runs on the host.
func sim_peer(id: int) -> int:
	return 1 if is_bot(id) else id


## Host, in the lobby: add (or change) the AI opponents. difficulty "" removes them.
## count: how many (1-5; -1 = keep the current number). They all sit on one side.
func set_bot(difficulty: String, count := -1) -> void:
	if not is_host():
		return
	var side := side_of(BOT_ID) if has_bot() else other_side(side_of(1))
	if count < 0:
		count = bot_count() if has_bot() else Settings.bot_count
	count = clampi(count, 1, MAX_BOTS)
	for id in bot_ids():
		players.erase(id)
	if difficulty != "":
		Settings.bot_count = count
		Settings.save()
		var bots: Dictionary = Data.tables.get("bots", {})
		var base := str(bots.get("names", {}).get(difficulty, "Bot"))
		for i in count:
			var p := _new_player(base if count == 1 else "%s %d" % [base, i + 1])
			p.ready = true
			p.bot = difficulty
			p.loadout = Loadout.sanitize(bot_loadout(), Data, MatchManager.settings)
			p.side = side
			players[BOT_ID + i] = p
		_restore_bot_kit()
	_broadcast_players()


## Host: change how many AI opponents there are (same level).
func set_bot_count(count: int) -> void:
	if has_bot():
		set_bot(bot_difficulty(), count)


func bot_difficulty() -> String:
	return str(players.get(BOT_ID, {}).get("bot", ""))


## Host, bot matches only: the AI's kit. "" = a random kit for its side every round,
## else a kit id from data/kits.json for the side it sits on. Remembered per side.
func set_bot_kit(kit: String) -> void:
	if not is_host() or not has_bot():
		return
	var side := side_of(BOT_ID)
	Settings.bot_kit[side] = kit
	Settings.save()
	_restore_bot_kit()
	_broadcast_players()


func bot_kit() -> String:
	return str(players.get(BOT_ID, {}).get("bot_kit", ""))


## Put the remembered kit for the bot's current side on it (after adding it or a seat swap).
func _restore_bot_kit() -> void:
	if not has_bot():
		return
	var side := side_of(BOT_ID)
	var kit := str(Settings.bot_kit.get(side, ""))
	var found := {}
	for k: Dictionary in Data.kits(side):
		if str(k.id) == kit:
			found = k
	for id in bot_ids():
		players[id].bot_kit = kit if not found.is_empty() else ""
		if not found.is_empty():
			players[id].loadout = Loadout.sanitize(Data.kit_loadout(found), Data, MatchManager.settings)


## The bot carries a random main gun each time it's added.
func bot_loadout() -> Dictionary:
	var l := Loadout.default_loadout(Data)
	var prim: Array = Data.weapon_ids("primary")
	if not prim.is_empty():
		l.primary = prim[randi() % prim.size()]
	return l


# ---------------------------------------------------------------- seats (cop / robber)
## players[id].side is "cop", "robber" or "" (a joiner who hasn't clicked a seat yet).
## The host starts in the seat they used last; the AI always takes the free seat.

const SIDES := ["cop", "robber"]


func side_of(id: int) -> String:
	return str(players.get(id, {}).get("side", ""))


static func other_side(side: String) -> String:
	return "robber" if side == "cop" else "cop"


## Who sits in that seat (0 = open). With several AIs on a side, the first one.
func seat_holder(side: String) -> int:
	var ids := players.keys()
	ids.sort()
	for id in ids:
		if side_of(id) == side:
			return id
	return 0


## Seated players, cop side first: the order for spawns, colours and the scoreboard.
func seat_order() -> Array:
	var out := []
	for s in SIDES:
		var ids := players.keys().filter(func(id): return side_of(id) == s)
		ids.sort()
		out.append_array(ids)
	var rest: Array = players.keys().filter(func(id): return not out.has(id))
	rest.sort()
	return out + rest


## Ask to sit in a seat. An open seat is yours; the AI's seat swaps you with the AI;
## another person's seat can't be taken.
func request_side(side: String) -> void:
	if is_host():
		_apply_side(1, side)
	elif is_online():
		_req_side.rpc_id(1, side)


@rpc("any_peer", "reliable")
func _req_side(side: String) -> void:
	if multiplayer.is_server():
		_apply_side(multiplayer.get_remote_sender_id(), side)


func _apply_side(id: int, side: String) -> void:
	if not players.has(id) or not SIDES.has(side) or MatchManager.state != MatchManager.State.LOBBY:
		return
	var holder := seat_holder(side)
	if holder == id:
		return
	var was := side_of(id)
	if holder != 0:
		if not is_bot(holder):
			return
		for b in bot_ids():          # the AIs move together
			players[b].side = was if was != "" else other_side(side)
	players[id].side = side
	players[id].ready = is_bot(id)
	_restore_bot_kit()     # the bot may have changed sides: its kit list is the other side's
	_broadcast_players()


func _side_arg() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--side="):    # test: the host's seat
			return a.trim_prefix("--side=")
	return ""


func player_name(id: int) -> String:
	return str(players.get(id, {}).get("name", "?"))


# ---------------------------------------------------------------- session

func host(port: int, name: String) -> Error:
	_close_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, 1)   # 1 client max: it's a duel
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	Data.restore_local()
	MatchManager.reset_to_lobby_local()
	players = {1: _new_player(name)}
	players[1].loadout = Loadout.default_loadout(Data)
	var side := _side_arg() if _side_arg() != "" else Settings.last_side
	players[1].side = side if SIDES.has(side) else "cop"
	players_changed.emit()
	session_started.emit()
	print("Net: hosting on port %d" % port)
	return OK


func join(address: String, port: int, name: String) -> Error:
	_close_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	_pending_name = name
	print("Net: connecting to %s:%d" % [address, port])
	return OK


func leave(reason := "You left the session") -> void:
	var was_connected := multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
	_close_peer()
	players.clear()
	_my_pick = {}
	Data.restore_local()
	MatchManager.reset_to_lobby_local()
	players_changed.emit()
	if was_connected:
		session_ended.emit(reason)


func _close_peer() -> void:
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


static func _new_player(name: String) -> Dictionary:
	return {"name": name.strip_edges().substr(0, 20) if name.strip_edges() != "" else "Player",
		"ready": false, "loadout": {}, "side": ""}


# ---------------------------------------------------------------- lobby actions

func set_ready(value: bool) -> void:
	if is_host():
		_apply_ready(1, value)
	elif is_online():
		_req_ready.rpc_id(1, value)


func set_loadout(l: Dictionary) -> void:
	if is_host():
		_apply_loadout(1, l)
	elif is_online():
		_my_pick_seq += 1
		_my_pick = Loadout.sanitize(l, Data, MatchManager.settings)
		if players.has(my_id()):
			players[my_id()].loadout = _my_pick.duplicate(true)
			players_changed.emit()
		var lag := 0.0
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--dev-pick-lag="):   # test: the pick reaches the host late
				lag = float(arg.trim_prefix("--dev-pick-lag="))
		if lag > 0.0:
			var seq := _my_pick_seq
			get_tree().create_timer(lag).timeout.connect(func(): _req_loadout.rpc_id(1, l, seq))
		else:
			_req_loadout.rpc_id(1, l, _my_pick_seq)


func all_ready() -> bool:
	if players.is_empty():
		return false
	for id in players:
		if not players[id].ready or side_of(id) == "":
			return false
	return true


func clear_ready() -> void:
	if not is_host():
		return
	for id in players:
		players[id].ready = is_bot(id)       # the AIs are always ready
	_broadcast_players()


# ---------------------------------------------------------------- multiplayer callbacks

func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		print("Net: peer %d connected, waiting for hello" % id)


func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	if players.erase(id):
		print("Net: %d left" % id)
		_broadcast_players()
		MatchManager.on_player_left(id)


func _on_connected_to_server() -> void:
	_hello.rpc_id(1, _pending_name, PROTOCOL_VERSION, str(ProjectSettings.get_setting("application/config/version")))


func _on_connection_failed() -> void:
	leave("Could not connect. Check the address, that the host is hosting, and Tailscale is on.")


func _on_server_disconnected() -> void:
	leave("The host closed the session.")


# ---------------------------------------------------------------- RPCs

@rpc("any_peer", "reliable")
func _hello(name: String, protocol: int, game_version: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var my_version := str(ProjectSettings.get_setting("application/config/version"))
	if protocol != PROTOCOL_VERSION or game_version != my_version:
		_rejected.rpc_id(id, "Version mismatch: host has %s, you have %s. Update both copies." % [my_version, game_version])
		get_tree().create_timer(0.5).timeout.connect(func(): multiplayer.multiplayer_peer.disconnect_peer(id))
		return
	if has_bot():
		_rejected.rpc_id(id, "The host is playing against the AI. Ask them to remove it.")
		get_tree().create_timer(0.5).timeout.connect(func(): multiplayer.multiplayer_peer.disconnect_peer(id))
		return
	if MatchManager.state != MatchManager.State.LOBBY:
		_rejected.rpc_id(id, "A match is in progress.")
		get_tree().create_timer(0.5).timeout.connect(func(): multiplayer.multiplayer_peer.disconnect_peer(id))
		return
	players[id] = _new_player(name)
	players[id].loadout = Loadout.sanitize(Loadout.default_loadout(Data), Data, MatchManager.settings)
	_welcome.rpc_id(id, Data.tables, MatchManager.settings)
	_broadcast_players()
	print("Net: %s joined as peer %d" % [players[id].name, id])


@rpc("authority", "reliable")
func _welcome(host_tables: Dictionary, match_settings: Dictionary) -> void:
	Data.apply_host_tables(host_tables)
	MatchManager.apply_settings_from_host(match_settings)
	print("Net: joined. Data fingerprint %s" % Data.fingerprint())
	session_started.emit()


@rpc("authority", "reliable")
func _rejected(reason: String) -> void:
	leave(reason)


@rpc("any_peer", "reliable")
func _req_ready(value: bool) -> void:
	if multiplayer.is_server():
		_apply_ready(multiplayer.get_remote_sender_id(), value)


@rpc("any_peer", "reliable")
func _req_loadout(l: Dictionary, seq: int) -> void:
	if multiplayer.is_server():
		var id := multiplayer.get_remote_sender_id()
		if players.has(id):
			players[id].pick_seq = seq
		_apply_loadout(id, l)


@rpc("authority", "call_local", "reliable")
func _sync_players(p: Dictionary) -> void:
	players = p
	var me := my_id()
	if not _my_pick.is_empty() and players.has(me):
		if int(players[me].get("pick_seq", 0)) >= _my_pick_seq:
			_my_pick = {}
		else:
			players[me].loadout = _my_pick.duplicate(true)
	players_changed.emit()


func _apply_ready(id: int, value: bool) -> void:
	if players.has(id):
		players[id].ready = value and side_of(id) != ""   # pick a seat first
		_broadcast_players()


func _apply_loadout(id: int, l: Dictionary) -> void:
	if players.has(id):
		players[id].loadout = Loadout.sanitize(l, Data, MatchManager.settings)
		_broadcast_players()


func _broadcast_players() -> void:
	if multiplayer.is_server() and is_online():
		_sync_players.rpc(players)
