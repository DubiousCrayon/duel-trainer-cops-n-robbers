extends Node3D
## The match scene: world + both players + HUD + pause menu.
## Reacts to MatchManager: places players at spawns each round, freezes during countdown.

const Yard := preload("res://scripts/game/training_yard.gd")
const GasStation := preload("res://scripts/game/gas_station.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Combat := preload("res://scripts/game/combat.gd")
const Grenades := preload("res://scripts/game/grenades.gd")
const COLORS := [Color(0.25, 0.45, 0.9), Color(0.85, 0.3, 0.25)]
## First player (the host) dresses as the cop, the second as the robber.
const OUTFITS := ["cop", "robber"]

var world: WorldKit
var combat: Node
var effects: Effects
var audio: GameAudio
var grenades: Node
var players: Dictionary = {}     # peer_id -> Player
var sound_cues: SoundCues        # where noises are, for the HUD's sound indicators
var cars: Dictionary = {}        # owner peer_id -> Car
var _car_holder: Node3D
var local_player: Player          # you (the AI is never this)
var nav: BotNav                  # walkable map for the AI (only when there is one)
var _hud: Control
var _pause: Control
var _picker: Control            # LoadoutPicker (cop) or RobberLoadout, during the countdown
var _ui: CanvasLayer
var _last_state := -1
## A pick can reach the host a moment after the round starts (lag). Until then, and
## while that player is unhurt and their car is parked, the late kit still applies.
const LATE_PICK_GRACE_S := 5.0
var _active_at_ms := -1
var _kit_at_start: Dictionary = {}   # peer_id -> loadout their vest/items were set from
var _car_spots: Dictionary = {}      # peer_id -> where their car parks this round
var _replaced_cars: Array = []       # filled by _sync_cars


func _ready() -> void:
	world = Yard.new() if str(MatchManager.settings.get("map", "gas_station")) == "training_yard" else GasStation.new()
	world.name = "World"
	add_child(world)
	effects = Effects.new()
	add_child(effects)
	audio = GameAudio.new()
	audio.arena = self
	add_child(audio)
	combat = Combat.new()
	combat.arena = self
	add_child(combat)
	audio.connect_combat(combat)
	grenades = Grenades.new()
	grenades.arena = self
	grenades.combat = combat
	add_child(grenades)
	sound_cues = SoundCues.new()
	sound_cues.name = "SoundCues"
	add_child(sound_cues)
	var ids: Array = Net.seat_order()   # cop first
	var holder := Node3D.new()
	holder.name = "Players"
	add_child(holder)
	if (Net.has_bot() and Net.is_host()) or _dev_arg("dev-self-bot") != "":
		nav = BotNav.new()
		nav.name = "BotNav"
		add_child(nav)
		nav.bake(world)
	for i in ids.size():
		var id: int = ids[i]
		var p := Player.new()
		holder.add_child(p)
		var brain: BotBrain = null
		var self_bot := _dev_arg("dev-self-bot")    # test: an AI plays your own character too
		if (Net.is_bot(id) and Net.is_host()) or (id == Net.my_id() and self_bot != ""):
			brain = BotBrain.new()
			brain.difficulty = Net.bot_difficulty() if Net.is_bot(id) else self_bot
			brain.arena = self
		var side: String = Net.side_of(id) if Net.side_of(id) != "" else OUTFITS[i % OUTFITS.size()]
		p.setup(id, id == Net.my_id() or brain != null, Net.player_name(id), COLORS[OUTFITS.find(side)], brain, side)

		p.combat = combat
		p.grenades = grenades
		p.arena = self
		players[id] = p
		if id == Net.my_id():
			local_player = p
	# Your camera is the one on screen (the AI's own camera is only for its aim).
	if local_player and local_player.cam:
		local_player.cam.camera.make_current()

	_car_holder = Node3D.new()
	_car_holder.name = "Cars"
	add_child(_car_holder)
	_sync_cars()

	var ui := CanvasLayer.new()
	_ui = ui
	add_child(ui)
	_hud = Hud.new()
	_hud.player = local_player
	_hud.combat = combat
	_hud.sounds = sound_cues
	ui.add_child(_hud)
	_pause = _build_pause()
	ui.add_child(_pause)

	MatchManager.state_changed.connect(_on_state)
	MatchManager.respawn_due.connect(_on_respawn_due)
	Net.players_changed.connect(_on_players_changed)
	_on_state(MatchManager.state)
	if _picker == null:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_tell_host_loaded.call_deferred()


## After the first frames (shaders and kit icons) the host may start the countdown.
func _tell_host_loaded() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	MatchManager.arena_loaded()


## Nameplates hide when smoke or a bush is between you and the other player.
func _process(_delta: float) -> void:
	if local_player == null or local_player.cam == null:
		return
	# Judge from your character's head, not the camera (which sits behind you).
	var eye: Vector3 = local_player.global_position + Vector3(0, local_player.current_height() - 0.2, 0)
	world.update_local_view(eye)
	for p in players.values():
		if p != local_player:
			var head: Vector3 = p.global_position + Vector3(0, p.current_height() - 0.2, 0)
			p.set_nameplate_hidden(grenades.blocks_view(eye, head) or world.hides_nameplate(eye, head))


static func _dev_arg(key: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.split("=", true, 1)[1]
	return ""


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_state(s: int) -> void:
	var prev := _last_state
	_last_state = s
	_close_picker()
	if s == MatchManager.State.ACTIVE and prev == MatchManager.State.COUNTDOWN:
		# The kits picked during the countdown: weapons and items here, health and the
		# vest on the host.
		for p in players.values():
			if (p as Player).is_local:
				(p as Player).reset_loadout()
		for id in players:
			combat.reset_health(id)
		_active_at_ms = Time.get_ticks_msec()
		_kit_at_start.clear()
		for id in players:
			_kit_at_start[id] = Net.players.get(id, {}).get("loadout", {}).duplicate(true)
	if s == MatchManager.State.COUNTDOWN:
		_open_picker()
		_bot_picks_kit()
		grenades.clear_all()
		world.reset_round()
		_sync_cars()
		_place_all()
		for p in players.values():
			if (p as Player).is_local:
				(p as Player).reset_loadout()
		for id in players:
			combat.reset_health(id)
	for p in players.values():
		p.frozen = s == MatchManager.State.COUNTDOWN


## A kit was picked (or arrived late from the other game): swap the car now, and on the
## host give that player the new vest and items if the round has only just started.
func _on_players_changed() -> void:
	var st := MatchManager.state
	var late := st == MatchManager.State.ACTIVE and _active_at_ms >= 0 \
		and Time.get_ticks_msec() - _active_at_ms < LATE_PICK_GRACE_S * 1000.0
	if st != MatchManager.State.COUNTDOWN and not late:
		return
	_sync_cars(late)
	for id in _replaced_cars:
		if _car_spots.has(id):
			(cars[id] as Car).park(_car_spots[id])
			if st == MatchManager.State.COUNTDOWN and bool(MatchManager.settings.get("start_in_vehicle", false)):
				_enter(id, id)
	if not late or not Net.is_host():
		return
	for id in players:
		var lo: Dictionary = Net.players.get(id, {}).get("loadout", {})
		if lo == _kit_at_start.get(id, {}):
			continue
		var hs: HealthState = combat.health.get(id)
		if hs and hs.hp == hs.max_hp and hs.armor == hs.armor_max:
			combat.reset_health(id)
			_kit_at_start[id] = lo.duplicate(true)
			print("Arena: late kit for %d applied" % id)


func _place_all() -> void:
	var ids: Array = Net.seat_order().filter(func(id): return players.has(id))
	var spawns: Array = world.spawns
	if "--dev-close" in OS.get_cmdline_user_args() and world is Yard:
		# Test: 20 m apart in the open, facing each other; the cars line up head-on.
		spawns = [Transform3D(Basis(Vector3.UP, PI), Vector3(-53.6, 0.1, 40)), Transform3D(Basis.IDENTITY, Vector3(-60, 0.1, 60))]
	var dev_spawn := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dev-spawn="):      # test: x,z,yaw_deg for this game's player
			dev_spawn = arg.trim_prefix("--dev-spawn=")
	# One spawn per side; extra people on a side (several AIs) fan out beside and a little
	# ahead of it, each with room for their car.
	var side_spawn := {}
	var side_n := {}
	for i in ids.size():
		var p: Player = players[ids[i]]
		var side := Net.side_of(ids[i])
		if side == "" or not side_spawn.has(side):
			side_spawn[side if side != "" else str(i)] = side_spawn.size()
		var key := side if side != "" else str(i)
		var k := int(side_n.get(key, 0))
		side_n[key] = k + 1
		var sp: Transform3D = spawns[int(side_spawn[key]) % spawns.size()]
		if k > 0:
			var row := (k + 1) / 2
			var lr := -1.0 if k % 2 == 1 else 1.0
			sp.origin += sp.basis.x * lr * 6.5 * row - sp.basis.z * 4.0 * row
		if dev_spawn != "" and p.is_local:
			var v := dev_spawn.split_floats(",")
			sp = Transform3D(Basis(Vector3.UP, deg_to_rad(v[2])), Vector3(v[0], 0.1, v[1]))
		if p.is_local:
			p.place(sp)
		# Each player's car waits 3.2 m to their right (door ~1.8 m away), same heading (both games do this).
		_car_spots[ids[i]] = Transform3D(sp.basis, sp.origin + sp.basis.x * 3.2 + Vector3(0, 0.05, 0))
		var c: Car = cars.get(ids[i])
		if c:
			c.park(_car_spots[ids[i]])
	# Both games seat everyone themselves (no message needed, same settings on both).
	if bool(MatchManager.settings.get("start_in_vehicle", false)):
		for id in ids:
			if cars.has(id):
				_enter(id, id)


## Make sure each player has their chosen car (it can change between rounds).
## only_parked: leave cars someone is driving alone. Replaced owners go in _replaced_cars.
func _sync_cars(only_parked := false) -> void:
	_replaced_cars.clear()
	var ids: Array = Net.seat_order().filter(func(id): return players.has(id))
	for i in ids.size():
		var id: int = ids[i]
		var vid := str(Net.players.get(id, {}).get("loadout", {}).get("vehicle", "fukurou_spark"))
		var c: Car = cars.get(id)
		if c and (c.vehicle_id == vid or (only_parked and c.driver != 0)):
			continue
		_replaced_cars.append(id)
		if c:
			_car_holder.remove_child(c)
			c.queue_free()
		c = Car.new()
		var side: String = Net.side_of(id) if Net.side_of(id) != "" else OUTFITS[i % OUTFITS.size()]
		c.setup(id, vid, COLORS[OUTFITS.find(side)].lerp(Color(0.85, 0.85, 0.85), 0.35), side == "cop")
		c.arena = self
		_car_holder.add_child(c)
		cars[id] = c


# ---------------------------------------------------------------- getting in / out (host decides)

func request_enter(c: Car, who: int = 0) -> void:
	if Net.is_host():
		_req_enter_host(who if who != 0 else Net.my_id(), c.owner_id)
	else:
		_req_enter.rpc_id(1, c.owner_id)


@rpc("any_peer", "reliable")
func _req_enter(car_owner: int) -> void:
	if multiplayer.is_server():
		_req_enter_host(multiplayer.get_remote_sender_id(), car_owner)


func _req_enter_host(peer: int, car_owner: int) -> void:
	var c: Car = cars.get(car_owner)
	if c == null or c.driver != 0 or combat.is_dead(peer) or not MatchManager.is_fighting():
		return
	_enter.rpc(car_owner, peer)


@rpc("authority", "call_local", "reliable")
func _enter(car_owner: int, peer: int) -> void:
	var c: Car = cars.get(car_owner)
	if c == null:
		return
	c.set_driver(peer)
	var p: Player = players.get(peer)
	if p and p.is_local:
		p.enter_car(c)


func request_exit(c: Car) -> void:
	c.driver = 0
	if Net.is_host():
		_exit.rpc(c.owner_id)
	else:
		_req_exit.rpc_id(1, c.owner_id)


@rpc("any_peer", "reliable")
func _req_exit(car_owner: int) -> void:
	if multiplayer.is_server():
		var c: Car = cars.get(car_owner)
		if c and c.driver == multiplayer.get_remote_sender_id():
			_exit.rpc(car_owner)


@rpc("authority", "call_local", "reliable")
func _exit(car_owner: int) -> void:
	var c: Car = cars.get(car_owner)
	if c:
		c.driver = 0


## Host: Kills mode, someone's respawn timer finished.
func _on_respawn_due(id: int) -> void:
	combat.reset_health(id)
	var p: Player = players.get(id)
	if p and p.is_local:
		_respawn_player(p)
	else:
		_respawn.rpc_id(id)


@rpc("authority", "reliable")
func _respawn() -> void:
	_respawn_player(local_player)


## Back in at the spawn farthest from the nearest enemy.
func _respawn_player(me: Player) -> void:
	var foes: Array = Net.enemies_of(me.peer_id).filter(func(id): return players.has(id))
	var best: Transform3D = world.spawns[0]
	var best_d := -1.0
	for sp in world.spawns:
		var d := INF if not foes.is_empty() else 0.0
		for id in foes:
			d = minf(d, (sp as Transform3D).origin.distance_to((players[id] as Player).global_position))
		if d > best_d:
			best_d = d
			best = sp
	me.place(best)
	me.reset_loadout()


# ---------------------------------------------------------------- equipment pick

## Before each round (if the match allows changing kit): the "Select equipment" cards.
func _open_picker() -> void:
	if local_player == null or MatchManager.time_left <= 0.0:
		return
	if MatchManager.round_number > 1 and not bool(MatchManager.settings.get("loadout_change_between_rounds", true)):
		return
	if Net.side_of(Net.my_id()) == "cop":
		var lp := LoadoutPicker.new()
		lp.side = "cop"
		_picker = lp
	else:
		_picker = RobberLoadout.new()
	_ui.add_child(_picker)
	_ui.move_child(_picker, _pause.get_index())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_picker() -> void:
	if _picker == null:
		return
	_picker.queue_free()
	_picker = null
	if not _pause.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Host: the AI takes a random kit from its side's list each round.
func _bot_picks_kit() -> void:
	if not Net.is_host():
		return
	for id in players:
		if Net.is_bot(id):
			var kits := Data.kits(Net.side_of(id))
			var chosen := Net.bot_kit()     # the host picked one in the lobby
			for k: Dictionary in kits:
				if str(k.id) == chosen:
					Net._apply_loadout(id, Data.kit_loadout(k))
					return
			if not kits.is_empty():
				Net._apply_loadout(id, Data.kit_loadout(kits[randi() % kits.size()]))


# ---------------------------------------------------------------- pause menu

func _build_pause() -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.theme()
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.03, 0.04, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var col := UI.vbox(10)
	col.custom_minimum_size = Vector2(380, 0)
	col.add_child(UI.heading("Paused", 48))
	col.add_child(UI.label("The match keeps running.", 15, UI.DIM))
	col.add_child(UI.lime_button("Resume", _toggle_pause))
	col.add_child(UI.button("Settings & keybinds", _open_settings))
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


func _open_settings() -> void:
	var sm := preload("res://scripts/ui/settings_menu.gd").new()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.85)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(dim)
	_pause.add_child(sm)
	sm.closed.connect(func(): sm.queue_free(); dim.queue_free())


func _toggle_pause() -> void:
	_pause.visible = not _pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible or _picker else Input.MOUSE_MODE_CAPTURED
	if local_player:
		local_player.input_blocked = _pause.visible


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F5:
		if MatchManager.is_fighting():
			MatchManager.report_my_death(Net.opponent_id())
	elif event is InputEventMouseButton and event.pressed and not _pause.visible and _picker == null:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
