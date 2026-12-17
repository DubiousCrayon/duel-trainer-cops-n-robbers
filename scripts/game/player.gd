class_name Player
extends CharacterBody3D
## On-foot character. The local player simulates itself (no input delay) and
## broadcasts its state ~60x/s; the other player's copy interpolates ~100 ms behind.
## Movement numbers come from data/tuning.json "player" (measured from clips).

const STAND_HEIGHT := 1.85
const CROUCH_HEIGHT := 1.25
const RADIUS := 0.35
const INTERP_DELAY := 0.1
const SEATED_HEIGHT := 1.0
const DOWN_HEIGHT := 0.6

var peer_id := 1
var is_local := false               # simulated by this game (you, or the AI on the host)
var is_bot := false
var brain: Node = null             # BotBrain: presses this player's buttons instead of a person
var display_name := ""
var frozen := true                 # countdown etc.
var input_blocked := false         # pause menu open
var dead := false
var cam: PlayerCamera
var combat: Node                   # arena's Combat node
var grenades: Node                 # arena's Grenades node

# replicated state
var aiming := false
var crouching := false
var sprinting := false
var holding := "weapon"            # weapon | empty | consumable | plate (sets sprint speed)
var equipped := "primary"          # primary | secondary | "" (holstered)
var body_yaw := 0.0
var aim_yaw := 0.0
var aim_pitch := 0.0
var moving := false
var airborne := false
var in_vehicle := false
var knocked := false               # rammed: on the ground, no control
var car: Car                       # local player: the car we're driving
var arena: Node
var exit_hold := 0.0               # 0..1 hold-E ring while driving
var _exit_after := -1.0
var _knock_left := 0.0
var blind_left := 0.0              # flashed: seconds of white-out left (players this game runs)
var blind_total := 0.0

# weapons (local player only)
var weapons: Dictionary = {}       # "primary"/"secondary" -> WeaponState
var _last_equipped := "primary"
var _aim_t := 0.0                  # 0..1 how settled the aim is (aim_time)
var selected_heal := ""            # healing item on slot 3 (T cycles)
var grenade_counts: Dictionary = {}
var selected_grenade := ""         # slot 5 (G cycles)
var grenade_ready := false         # grenade in hand, left mouse throws
var held_item := ""                # healing item or plate in hand (keys 3-6), left mouse uses it
var _held_slot := -1               # pouch slot (0-3) the item or grenade in hand came from
var _held: Node3D                  # the item or grenade drawn in the right hand
var _held_id := ""
var _remote_hand_slot := -1        # remote players: pouch slot of what's in their hand
var _stuffing := false             # both hands putting a plate into the vest
var _snap_seen: Dictionary = {}    # the last item-use snapshot seen, and when (plate timing)
var _snap_t := 0.0
var _snap_left := 0.0
var _clock := 0.0                       # game time, for the plate move
## --dev-front-cam[=prefix]: a camera in front of you (to look at your hands); with a
## prefix, saves frames through the first plate going on (prefix_0.png .. prefix_5.png).
var _dev_front := ""
var _dev_cam: Camera3D
var _dev_shot_n := 0
var _arc: MeshInstance3D
var _fire_needs_release := false   # after a throw, don't start shooting until LMB is let go
var _was_busy := false

var _p: Dictionary                 # tuning.player
var _crouch_t := 0.0
var _jump_cd := 0.0
var _was_on_floor := true
var _jumped_this_frame := false
var _climb_left := 0.0
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _visual: Node3D
var rig: CharacterRig                # animated person (null if the model files are missing)
var reloading := false
var _was_reloading := false
var _was_busy_anim := false
var _gun: Node3D
var _gun_model: GunModel
var _gun_model_id := ""
var _flash: Node3D
var _flash_left := 0.0
var _step_left := 0.0               # metres until the next footstep sound
var _step_last := Vector3.ZERO
var _snd_air := false
var _snd_reloading := false
var _snd_in_vehicle := false
var _nameplate: Label3D
var _snapshots: Array = []
var _rng := RandomNumberGenerator.new()


func setup(id: int, local: bool, name_text: String, color: Color, bot_brain: Node = null, outfit := "robber") -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dev-front-cam"):
			_dev_front = a.split("=", true, 1)[1] if "=" in a else "true"
	peer_id = id
	is_local = local
	is_bot = bot_brain != null
	display_name = name_text
	name = "P%d" % id
	set_multiplayer_authority(Net.sim_peer(id))
	_p = Data.tables.tuning.player
	add_to_group(SoundCues.GROUP)
	_build_body(color, outfit)
	_rng.randomize()
	if is_local:
		cam = PlayerCamera.new()
		add_child(cam)
		cam.setup(Data.tables.tuning.camera, self, self)
		if is_bot:
			cam.camera.current = false     # the AI aims with it; your screen keeps yours
	if is_bot:
		brain = bot_brain
		brain.set("player", self)
		add_child(brain)


## A gun's numbers for this match: the match setting "Fire rate %" slows every gun's rpm
## (fewer bullets per second = longer time to kill; damage per bullet is unchanged).
static func match_stats(st: Dictionary) -> Dictionary:
	var s := st.duplicate(true)
	if s.has("rpm"):
		s.rpm = maxf(1.0, float(s.rpm) * float(MatchManager.settings.get("fire_rate_pct", 100)) / 100.0)
	return s


## Fresh guns and full mags from the loadout (start of round / respawn).
func reset_loadout() -> void:
	var lo: Dictionary = Net.players.get(peer_id, {}).get("loadout", {})
	if lo.is_empty():
		lo = Loadout.default_loadout(Data)
	var spare := int(MatchManager.settings.get("spare_magazines", 4))
	var inf := bool(MatchManager.settings.get("infinite_ammo", false))
	weapons.clear()
	var pw := WeaponState.new()
	pw.setup(match_stats(Data.weapon(str(lo.primary), int(lo.get("primary_mk", 1)))), spare, inf)
	weapons["primary"] = pw
	var sw := WeaponState.new()
	sw.setup(match_stats(Data.weapon(str(lo.secondary), 1)), spare, inf)
	weapons["secondary"] = sw
	_equip("primary")
	selected_heal = ""
	_pick_heal(0)
	grenade_counts = lo.get("grenades", {}).duplicate()
	grenade_ready = false
	held_item = ""
	_held_slot = -1
	selected_grenade = ""
	_pick_grenade(0)


func _pick_grenade(step: int) -> void:
	var ids := []
	for id in Data.grenade_ids():
		if int(grenade_counts.get(id, 0)) > 0:
			ids.append(id)
	if ids.is_empty():
		selected_grenade = ""
		grenade_ready = false
		return
	var i := ids.find(selected_grenade)
	selected_grenade = ids[0] if i < 0 else ids[(i + step) % ids.size()]


## Healing item ids you carry (not plates), in table order.
func heal_ids() -> Array:
	var out := []
	var counts: Dictionary = _item_counts()
	for id in Data.item_ids():
		if str(Data.tables.consumables.items[id].kind) != "plate" and int(counts.get(id, 0)) > 0:
			out.append(id)
	return out


## Plate to use: the legendary one first if you have it.
func plate_id() -> String:
	var counts: Dictionary = _item_counts()
	for id in ["plate_legendary", "plate"]:
		if int(counts.get(id, 0)) > 0:
			return id
	return ""


func _item_counts() -> Dictionary:
	if combat and combat.items_of(peer_id).has("counts"):
		return combat.items_of(peer_id).counts
	return Net.players.get(peer_id, {}).get("loadout", {}).get("items", {})


## step 0: keep the current pick if still available; 1: next one.
func _pick_heal(step: int) -> void:
	var ids := heal_ids()
	if ids.is_empty():
		selected_heal = ""
		return
	var i := ids.find(selected_heal)
	if i < 0:
		selected_heal = ids[0]
	else:
		selected_heal = ids[(i + step) % ids.size()]


func items_busy() -> bool:
	return combat != null and combat.is_busy(peer_id)


func place(xform: Transform3D) -> void:
	if car:
		_leave_car(false)
	knocked = false
	_knock_left = 0.0
	blind_left = 0.0
	global_position = xform.origin
	velocity = Vector3.ZERO
	var fwd := -xform.basis.z
	body_yaw = atan2(-fwd.x, -fwd.z)
	dead = false
	crouching = false
	if cam:
		cam.yaw = body_yaw
		cam.pitch = 0.0
		cam.recoil = Vector2.ZERO
	_snapshots.clear()


func current_weapon() -> WeaponState:
	return weapons.get(equipped)


func current_height() -> float:
	if in_vehicle:
		return SEATED_HEIGHT
	if knocked:
		return DOWN_HEIGHT
	return lerpf(STAND_HEIGHT, CROUCH_HEIGHT, smoothstep(0.0, 1.0, _crouch_t))


func head_height() -> float:
	return float(Data.tables.tuning.camera.get("pivot_height_m", 1.62)) - (STAND_HEIGHT - current_height())


# ---------------------------------------------------------------- body

func _build_body(color: Color, outfit: String) -> void:
	collision_layer = 2
	collision_mask = 1 | 2 | 4     # world, players, cars
	_capsule = CapsuleShape3D.new()
	_capsule.radius = RADIUS
	_capsule.height = STAND_HEIGHT
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.position.y = STAND_HEIGHT * 0.5
	add_child(_shape)

	_visual = Node3D.new()
	add_child(_visual)
	if CharacterRig.available():
		rig = CharacterRig.new(color, outfit)
		_visual.add_child(rig)
	else:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		var body := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.3
		cm.height = 1.5
		body.mesh = cm
		body.position.y = 0.75
		body.material_override = mat
		_visual.add_child(body)
		var head := MeshInstance3D.new()
		var hm := SphereMesh.new()
		hm.radius = 0.16
		hm.height = 0.32
		head.mesh = hm
		head.position.y = STAND_HEIGHT - 0.17
		var skin := StandardMaterial3D.new()
		skin.albedo_color = Color(0.85, 0.7, 0.55)
		head.material_override = skin
		_visual.add_child(head)
	_gun = Node3D.new()
	_gun.name = "GunHolder"
	if rig:
		rig.hand_r.add_child(_gun)
	else:
		_visual.add_child(_gun)
	_flash = Effects.make_muzzle_flash()
	_gun.add_child(_flash)
	_held = Node3D.new()
	_held.name = "HeldItem"
	_held.visible = false
	if rig:
		rig.hand_r.add_child(_held)
	else:
		_visual.add_child(_held)
	_gun_model_id = ""

	_nameplate = Label3D.new()
	_nameplate.text = display_name
	_nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_nameplate.no_depth_test = true
	_nameplate.font_size = 48
	_nameplate.pixel_size = 0.004
	_nameplate.modulate = Color(1, 1, 1, 0.9)
	_nameplate.visible = peer_id != Net.my_id()
	add_child(_nameplate)


func set_nameplate_hidden(hidden: bool) -> void:
	_nameplate.visible = not hidden and peer_id != Net.my_id()


## From the wrist bone to the palm, in the gun's own frame (x right, y up, -z forward).
const GUN_GRIP_OFFSET := Vector3(-0.02, -0.03, -0.07)
## Where the butt sits from the right shoulder joint, in the gun's frame: a little in
## toward the chest and down.
## Same for a handgun held by the pistol clips' own right hand.
const PISTOL_GRIP_OFFSET := Vector3(-0.015, 0.015, -0.045)
const SHOULDER_POCKET := Vector3(-0.06, -0.05, -0.03)
const LEFT_WRIST_OFFSET := Vector3(-0.04, -0.04, 0.07)
## Left hand under the foregrip in the gun's frame: fingers forward and a little
## right (bone +Y), palm up and a little right (+X), thumb along the left side (+Z).
var LEFT_HAND_TURN := _hand_basis(Vector3(0.45, 0.1, -1.0), Vector3(0.5, 1.0, 0.0))
## Right hand on the pistol grip: fingers forward and down, palm facing left
## (the bone's +X is the back of the hand, so it points right).
var RIGHT_HAND_TURN := _hand_basis(Vector3(-0.15, -0.45, -1.0), Vector3(1.0, 0.0, 0.0))


## Driving: wrists at ten-to-two on the car's steering wheel, elbows down and out.
## The rig stands on the seat facing the car's way, so the wheel is a fixed offset.
func _hands_on_wheel() -> void:
	var b := Basis(Vector3.UP, body_yaw)
	var tilt := Basis(Vector3.RIGHT, -CarShape.STEERING_TILT)
	var centre := global_position + b * CarShape.WHEEL_FROM_SEAT
	var r := CarShape.STEERING_RADIUS
	for side in [-1.0, 1.0]:
		var grip := centre + b * (tilt * Vector3(side * r * 0.85, r * 0.5, 0.0)) + b * Vector3(0, 0, 0.04)
		var pole := grip + b * Vector3(side * 0.35, -0.6, 0.35)
		if side < 0.0:
			rig.left_target.global_position = grip
			rig.left_pole.global_position = pole
		else:
			rig.right_target.global_position = grip
			rig.right_pole.global_position = pole


func _update_rig(delta: float) -> void:
	_visual.rotation = Vector3(0, body_yaw, 0)
	_visual.position = Vector3.ZERO
	var flat := Vector2(velocity.x, velocity.z)
	var facing := Vector2(-sin(body_yaw), -cos(body_yaw))
	var busy := items_busy()
	rig.update(delta, {
		"speed": flat.length() if not in_vehicle else 0.0,
		"backwards": flat.length() > 0.3 and flat.normalized().dot(facing) < -0.3,
		"crouch": smoothstep(0.0, 1.0, _crouch_t),
		"airborne": airborne and not in_vehicle,
		"holding": (holding == "weapon" or (_held.visible and not _is_plate(_held_id))) and not in_vehicle,
		"aiming": aiming,
		"pitch": aim_pitch,
		"driving": in_vehicle,
		"dead": dead,
		"knocked": knocked,
		"two_hand": _gun.visible and _gun_model != null and _gun_model.foregrip != null,
		"wheel": in_vehicle,
		"stuff": _stuffing,
	})
	if in_vehicle:
		_hands_on_wheel()
	if reloading and not _was_reloading:
		rig.play_action("reload")
	_was_reloading = reloading
	if busy and not _was_busy_anim and combat.busy_kind(peer_id) != "plate":
		rig.play_action("heal")             # plates get their own two-hand move (_stuff_plate)
	_was_busy_anim = busy


static func _hand_basis(fingers: Vector3, palm: Vector3) -> Basis:
	var y := fingers.normalized()
	var x := (palm - y * palm.dot(y)).normalized()
	return Basis(x, y, x.cross(y))


## The gun sits in the right hand and points where the player aims (lowered
## a little when not aiming), so it lines up with the shot whatever the clip.
func _place_gun_in_hand() -> void:
	if not _gun.visible:
		return
	_gun.top_level = true
	var yaw := aim_yaw if aiming else body_yaw
	var one_hand := _gun_model == null or _gun_model.foregrip == null
	var pitch := aim_pitch if aiming else (-0.6 if sprinting else (-0.12 if one_hand else -0.3))
	var b := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	if one_hand:
		_gun.global_transform = Transform3D(b, rig.hand_r.global_position + b * PISTOL_GRIP_OFFSET)
		return
	# Long gun: stock in the right shoulder pocket, both hands brought to it.
	var shoulder := rig.shoulder_r.global_position
	_gun.global_transform = Transform3D(b, shoulder + b * SHOULDER_POCKET - b * _gun_model.butt.position)
	var grip := _gun.global_position
	rig.right_target.global_position = grip - b * GUN_GRIP_OFFSET
	rig.right_pole.global_position = grip + b * Vector3(0.4, -0.6, 0.3)
	var fg := _gun_model.foregrip.global_position
	rig.left_target.global_position = fg + b * LEFT_WRIST_OFFSET
	rig.left_pole.global_position = fg + b * Vector3(-0.35, -0.6, 0.25)
	rig.left_hand_basis = b * LEFT_HAND_TURN
	rig.right_hand_basis = b * RIGHT_HAND_TURN


## Footsteps, landing, reload and car doors, for this player as every game sees them.
func _sounds() -> void:
	var audio: GameAudio = arena.audio if arena else null
	var pos := global_position
	var flat := Vector2(pos.x - _step_last.x, pos.z - _step_last.z).length()
	_step_last = pos
	if audio == null:
		return
	var src: Dictionary = Data.tables.get("sounds", {}).get("sources", {}).get("footsteps", {})
	var cfg: Dictionary = Data.tables.get("sounds", {}).get("audio", {}).get("footsteps", {})
	var loud := float(cfg.get("own_db", -6.0)) if is_local and not is_bot else 0.0
	var on_foot := not dead and not in_vehicle
	if on_foot and _snd_air and not airborne:
		audio.footstep(pos, float(src.get("land_m", 16.0)), loud + 3.0)
		_step_left = 0.4
	_snd_air = airborne
	if on_foot and not airborne and flat < 1.0 and flat > 0.0005:
		var stride := float(cfg.get("walk_stride_m", 1.5))
		var radius := float(src.get("walk_m", 14.0))
		if sprinting:
			stride = float(cfg.get("sprint_stride_m", 1.9))
			radius = float(src.get("sprint_m", 24.0))
		elif crouching:
			stride = float(cfg.get("crouch_stride_m", 1.1))
			radius = float(src.get("crouch_m", 5.0))
		_step_left -= flat
		if _step_left <= 0.0:
			_step_left += stride * 0.5          # a sound per foot
			audio.footstep(pos, radius, loud)
	if reloading and not _snd_reloading:
		var st := _shown_gun_stats()
		if not st.is_empty():
			audio.reload(self, st)
	_snd_reloading = reloading
	if in_vehicle != _snd_in_vehicle:
		audio.door(pos + Vector3(0, 1.0, 0), in_vehicle)
	_snd_in_vehicle = in_vehicle


## Grenade thrown (both games call this).
## Caught by a flash: blinded for blind_s, ears ringing for deafen_s.
func flash(blind_s: float, deafen_s: float) -> void:
	if blind_s > blind_left:
		blind_left = blind_s
		blind_total = blind_s
	if OS.get_cmdline_user_args().size() > 0:
		print("Flash: %s blinded %.1f s, deaf %.1f s" % [display_name, blind_s, deafen_s])
	if not is_bot and arena and arena.audio and deafen_s > 0.0:
		arena.audio.deafen(deafen_s)


## Too flashed to see anything (the last half second the picture is coming back).
func is_blind() -> bool:
	return blind_left > 0.5


func on_throw() -> void:
	if rig:
		rig.play_action("throw")


## Stats of the gun in hand: our own weapon state, or the other player's
## loadout for the slot their state says they hold.
func _shown_gun_stats() -> Dictionary:
	var w = current_weapon()
	if w:
		return w.stats
	var lo: Dictionary = Net.players.get(peer_id, {}).get("loadout", {})
	if lo.is_empty():
		lo = Loadout.default_loadout(Data)
	var id := str(lo.get(equipped, lo.get("primary", "")))
	if id == "" or not Data.tables.weapons.weapons.has(id):
		return {}
	return Data.weapon(id, int(lo.get("primary_mk", 1)) if equipped == "primary" else 1)


func _refresh_gun_model() -> void:
	var stats := _shown_gun_stats()
	var id := str(stats.get("id", ""))
	if id == _gun_model_id:
		return
	_gun_model_id = id
	if _gun_model:
		_gun_model.queue_free()
	_gun_model = GunModel.new(stats)
	_gun.add_child(_gun_model)
	_flash.position = _gun_model.muzzle.position


func show_muzzle_flash() -> void:
	Effects.flicker(_flash, _rng)
	_flash.visible = true
	_flash_left = 0.05


## Where the barrel tip is in the world (for tracers); a guess if no gun is shown.
func muzzle_world() -> Vector3:
	if _gun and _gun.visible and _gun.is_inside_tree():
		return _flash.global_position
	return global_position + Vector3(0, current_height() - 0.4, 0) + Basis(Vector3.UP, body_yaw) * Vector3(0.2, 0, -0.6)


# ---------------------------------------------------------------- local control

## The buttons a person can press, in the order they're checked. util_1-4 are the pouch
## (keys 3-6): whatever you put in that utility slot. The AI also presses slot_heal,
## slot_plate, cycle_heal, cycle_grenade and slot_grenade (by kind, not by slot).
const ACTIONS := ["interact", "shoulder_swap", "crouch", "util_1", "util_2", "util_3", "util_4",
	"fire", "holster", "weapon_primary", "weapon_secondary", "reload", "first_person_aim"]
const UTIL_ACTIONS := ["util_1", "util_2", "util_3", "util_4"]


## The item in utility slot k (0-3: keys 3-6), or "".
func util_slot(k: int) -> String:
	var slots: Array = Net.players.get(peer_id, {}).get("loadout", {}).get("slots", [])
	return str(slots[k]) if k < slots.size() else ""


## How many of an item or grenade you have left.
func util_count(id: String) -> int:
	if Loadout.utility_kind(id, Data) == "grenades":
		return int(grenade_counts.get(id, 0))
	return int(_item_counts().get(id, 0))


func _unhandled_input(event: InputEvent) -> void:
	if not is_local or is_bot or input_blocked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam.look(event.relative.x, event.relative.y)
		return
	var hit: Array = []
	for a in ACTIONS:
		if event.is_action_pressed(a):
			hit.append(a)
	if not hit.is_empty():
		press(hit)


## Held buttons: from the keyboard and mouse, or from the AI's brain.
func _pressed(action: String) -> bool:
	if brain:
		return brain.pressed(action)
	return Input.is_action_pressed(action)


func _just_pressed(action: String) -> bool:
	if brain:
		return brain.just_pressed(action)
	return Input.is_action_just_pressed(action)


func _move_input() -> Vector2:
	if brain:
		return brain.move
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")


func _crouch_hold() -> bool:
	return brain != null or Settings.crouch_hold


func _deny(reason: String) -> void:
	if not is_bot:
		combat.item_denied.emit(reason)


## One button press (several if they share a key). The AI calls this too.
func press(a: Array) -> void:
	if dead:
		return
	if a.has("interact") and car == null and not knocked and not frozen:
		var c := nearest_enterable_car()
		if c:
			arena.request_enter(c, peer_id)
		return
	var util := -1
	for k in UTIL_ACTIONS.size():
		if a.has(UTIL_ACTIONS[k]):
			util = k
	if car:
		# In a car: only healing and plates work.
		var item_slot := util >= 0 and Loadout.utility_kind(util_slot(util), Data) == "items"
		if not (item_slot or a.has("slot_heal") or a.has("slot_plate") or a.has("cycle_heal")):
			return
	if util >= 0:
		_use_util(util)
	elif a.has("shoulder_swap"):
		cam.swap_shoulder()
	elif a.has("crouch") and not frozen and not _crouch_hold():
		crouching = not crouching
	elif a.has("slot_heal"):
		_pick_heal(0)
		if selected_heal != "":
			combat.request_item(selected_heal, peer_id)
		else:
			_deny("No healing items")
	elif a.has("slot_plate"):
		if plate_id() != "":
			combat.request_item(plate_id(), peer_id)
		else:
			_deny("No plates")
	elif a.has("cycle_heal"):
		_pick_heal(1)
	elif a.has("cycle_grenade"):
		_pick_grenade(1)
	elif a.has("slot_grenade") and not items_busy():
		_pick_grenade(0)
		if selected_grenade == "":
			_deny("No grenades")
		else:
			grenade_ready = not grenade_ready
			if current_weapon():
				current_weapon().cancel_reload()
	elif held_item != "" and a.has("fire"):
		if not items_busy() and not frozen:
			combat.request_item(held_item, peer_id)
	elif grenade_ready and a.has("fire"):
		_throw_grenade()
	elif (held_item != "" or grenade_ready) and (a.has("holster") or a.has("weapon_primary") or a.has("weapon_secondary")):
		if items_busy():
			combat.request_item_cancel(peer_id)
		held_item = ""
		grenade_ready = false
		_held_slot = -1
		_back_to_gun("primary" if a.has("weapon_primary") else ("secondary" if a.has("weapon_secondary") else _last_equipped))
	elif held_item != "" and a.has("reload"):
		pass                                   # the gun is put away
	elif items_busy() and (a.has("holster") or a.has("weapon_primary") or a.has("weapon_secondary") \
			or a.has("fire") or a.has("reload")):
		# Any weapon action puts the item away.
		combat.request_item_cancel(peer_id)
	elif a.has("holster"):
		_equip("" if equipped != "" else _last_equipped)
	elif a.has("weapon_primary"):
		_equip("primary")
	elif a.has("weapon_secondary"):
		_equip("secondary")
	elif a.has("reload") and current_weapon():
		current_weapon().start_reload()
	elif a.has("first_person_aim") and aiming and current_weapon() \
			and bool(current_weapon().stats.get("first_person_ads", false)):
		cam.first_person = not cam.first_person


## Keys 3-6: take the item or grenade in that pouch slot out into your hand (left mouse
## uses or throws it; the same key again puts it away). Driving, there's no hand free:
## healing items and plates are used straight away.
func _use_util(k: int) -> void:
	var id := util_slot(k)
	if id == "":
		_deny("Slot %d is empty" % (k + 3))
		return
	var kind := Loadout.utility_kind(id, Data)
	if util_count(id) <= 0:
		_deny("No %s left" % Data.display_name(kind, id))
		return
	if car:
		if kind == "items":
			combat.request_item(id, peer_id)
		return
	if items_busy():
		return
	if _held_slot == k and (held_item != "" or grenade_ready):
		held_item = ""
		grenade_ready = false
		_held_slot = -1
		_back_to_gun(_last_equipped)
		return
	_hold_slot(k)


## Hold the item or grenade in pouch slot k (0-3).
func _hold_slot(k: int) -> void:
	var id := util_slot(k)
	if current_weapon():
		current_weapon().cancel_reload()
	_held_slot = k
	if Loadout.utility_kind(id, Data) == "grenades":
		held_item = ""
		selected_grenade = id
		grenade_ready = true
	else:
		held_item = id
		grenade_ready = false


## The last one in the hand is used up: move on to the next slot that has something,
## 1 -> 2 -> 3 -> 4 -> 5 -> 6 -> 1 (1-2 the guns, 3-6 the pouch).
func _advance_from(k: int) -> void:
	held_item = ""
	grenade_ready = false
	_held_slot = -1
	for step in range(1, 7):
		var s := (k + 2 + step) % 6
		if s < 2:
			var slot := "primary" if s == 0 else "secondary"
			if weapons.has(slot):
				_back_to_gun(slot)
				return
		else:
			var id := util_slot(s - 2)
			if id != "" and util_count(id) > 0:
				_hold_slot(s - 2)
				return
	_back_to_gun(_last_equipped)


## Put the item away and bring out a gun (drawing it again if it's the one equipped).
func _back_to_gun(slot: String) -> void:
	if slot == equipped and current_weapon():
		current_weapon().on_draw()
	else:
		_equip(slot)


func _equip(slot: String) -> void:
	if slot == equipped and current_weapon():
		return
	if current_weapon():
		current_weapon().cancel_reload()
	equipped = slot if weapons.has(slot) else ""
	if equipped != "":
		_last_equipped = equipped
		current_weapon().on_draw()
	holding = "weapon" if equipped != "" else "empty"
	if cam:
		cam.first_person = false


func _physics_process(delta: float) -> void:
	blind_left = maxf(0.0, blind_left - delta)
	if is_local:
		# The heal slot follows what you carry (it changes when a new kit arrives).
		if not heal_ids().has(selected_heal) and not items_busy():
			_pick_heal(0)
		_local_move(delta)
		_local_shoot(delta)
		_update_arc()
		_send_state.rpc(global_position, velocity, body_yaw, cam.yaw + cam.recoil.x, cam.pitch + cam.recoil.y, _flags())
	else:
		_interpolate()
	_update_visuals(delta)


func _update_holding() -> void:
	var busy := items_busy()
	var kind: String = combat.busy_kind(peer_id) if busy else ""
	if busy:
		holding = kind
		grenade_ready = false
		if current_weapon():
			current_weapon().cancel_reload()
	elif held_item != "" and _held_slot >= 0 and util_count(held_item) <= 0:
		_advance_from(_held_slot)            # that was the last one
		holding = "empty" if held_item != "" or grenade_ready else ("weapon" if equipped != "" else "empty")
	elif held_item != "" or grenade_ready:
		holding = "empty"
	else:
		holding = "weapon" if equipped != "" else "empty"
		if _was_busy and current_weapon():
			current_weapon().on_draw()   # gun comes back out
	_was_busy = busy


func _local_move(delta: float) -> void:
	_update_holding()
	if car:
		_drive(delta)
		return
	if knocked:
		_knock_left -= delta
		if _knock_left <= 0.0:
			knocked = false
	var can_act := not frozen and not input_blocked and not dead and not knocked
	var input := _move_input() if can_act else Vector2.ZERO
	aiming = can_act and holding == "weapon" and _pressed("aim")
	if not aiming:
		cam.first_person = false
	var firing := can_act and holding == "weapon" and _pressed("fire")
	moving = input.length() > 0.1
	if _crouch_hold() and car == null:
		crouching = can_act and _pressed("crouch")
	sprinting = moving and _pressed("sprint") and not crouching and not firing \
		and not (aiming and bool(_p.get("ads_blocks_sprint", true)))

	var speed := float(_p.walk_speed)
	if sprinting:
		speed = float(_p.sprint_speed.get(holding, _p.sprint_speed.weapon))
	elif crouching:
		speed = float(_p.crouch_walk_speed)
	if aiming:
		speed = minf(speed, float(_p.walk_speed)) * float(_p.ads_speed_mult)

	var dir := Basis(Vector3.UP, cam.yaw) * Vector3(input.x, 0.0, input.y)
	var target := Vector2(dir.x, dir.z) * speed
	var cur := Vector2(velocity.x, velocity.z)
	var sprint_ref := float(_p.sprint_speed.weapon)
	var rate := sprint_ref / maxf(0.01, float(_p.accel_time_s if target.length() >= cur.length() else _p.decel_time_s))
	if knocked:
		# Tumbling after a ram: slide to a stop instead of the normal quick stop.
		if is_on_floor():
			cur = cur.move_toward(Vector2.ZERO, 7.0 * delta)
	elif is_on_floor():
		cur = cur.move_toward(target, rate * delta)
	else:
		# Normal air control is weak; while climbing onto something you keep full control.
		cur = cur.move_toward(target, rate * (1.0 if _climb_left > 0.0 else float(_p.air_control)) * delta)
	velocity.x = cur.x
	velocity.z = cur.y

	_jumped_this_frame = false
	_jump_cd = maxf(0.0, _jump_cd - delta)
	_climb_left = maxf(0.0, _climb_left - delta)
	if is_on_floor():
		if not _was_on_floor:
			_jump_cd = float(_p.bunny_hop_cooldown_s)
		if can_act and _just_pressed("jump") and _jump_cd <= 0.0:
			if crouching:
				crouching = false
			else:
				velocity.y = float(_p.jump_velocity)
				# Climb assist: jumping at a car (hood ~0.9 m) or a low ledge lifts you onto it.
				var ledge := _ledge_ahead(dir if dir.length() > 0.1 else cam.forward_flat())
				if ledge > 0.0:
					velocity.y = maxf(velocity.y, sqrt(2.0 * float(_p.gravity) * (ledge + 0.35)))
					_climb_left = 0.6
				_jumped_this_frame = true
	_was_on_floor = is_on_floor()
	velocity.y -= float(_p.gravity) * delta
	move_and_slide()
	airborne = not is_on_floor()

	# Facing: turn toward movement; lock to the camera while aiming or shooting.
	var turn := deg_to_rad(float(_p.body_turn_rate_deg_s)) * delta
	if aiming or firing:
		body_yaw = rotate_toward(body_yaw, cam.yaw, turn * 2.0)
	elif cur.length() > 0.5:
		body_yaw = rotate_toward(body_yaw, atan2(-cur.x, -cur.y), turn)
	aim_yaw = cam.yaw
	aim_pitch = cam.pitch
	cam.aiming = aiming
	_crouch_t = move_toward(_crouch_t, 1.0 if crouching else 0.0, delta / maxf(0.01, float(_p.crouch_transition_s)))
	cam.head_height = head_height()
	cam.fp_eye = global_position + Vector3(0, current_height() - 0.12, 0) + cam.forward_flat() * 0.15


func _local_shoot(delta: float) -> void:
	var w := current_weapon()
	var can_act := not frozen and not input_blocked and not dead
	if car or knocked:
		can_act = false
	var trigger := can_act and holding == "weapon" and _pressed("fire")
	if _fire_needs_release:
		if not _pressed("fire"):
			_fire_needs_release = false
		trigger = false
	if w == null:
		cam.recovering = true
		return
	var aim_time := maxf(0.01, float(w.stats.get("aim_time", 0.3)))
	_aim_t = move_toward(_aim_t, 1.0 if aiming else 0.0, delta / aim_time)
	var shots := w.tick(delta, trigger)
	cam.recovery_rate = float(w.stats.get("recoil", {}).get("recovery_rate_per_s", 6.0))
	cam.recovering = not trigger or w.mag <= 0 or w.is_reloading()
	for i in shots:
		_fire_shot(w)


func _fire_shot(w: WeaponState) -> void:
	# Aim point: what's under the crosshair (camera ray), then shoot from the muzzle toward it.
	var space := get_world_3d().direct_space_state
	var target := cam.aim_point(space, 600.0, [get_rid()])
	var muzzle := global_position + Vector3(0, current_height() - 0.4, 0) \
		+ Basis(Vector3.UP, cam.yaw) * Vector3(0.22 * cam.shoulder, 0, -0.5)
	var base_dir := (target - muzzle).normalized()

	var stance := "stand"
	if not is_on_floor():
		stance = "jump"
	elif moving:
		stance = "move"
	elif crouching:
		stance = "crouch"
	var raw_to_deg := float(Data.tables.tuning.ballistics.spread_raw_to_degrees)
	var hip := Ballistics.spread_degrees(w.stats, stance, w.bloom, raw_to_deg)
	var aimed := Ballistics.spread_degrees(w.stats, "aim", w.bloom, raw_to_deg, cam.first_person)
	var spread := lerpf(hip, aimed, _aim_t) if is_on_floor() else hip

	var dirs: Array = []
	var pellets := int(w.stats.get("pellets", 1))
	for i in pellets:
		var cone := spread
		if pellets > 1:
			cone += float(w.stats.get("pellet_spread_deg", 3.0))
		dirs.append(_random_in_cone(base_dir, cone))
	combat.fire_local(peer_id, muzzle, dirs, str(w.stats.id), int(w.stats.mk))
	cam.add_recoil(w.recoil_kick())
	show_muzzle_flash()


func _random_in_cone(dir: Vector3, half_angle_deg: float) -> Vector3:
	if half_angle_deg <= 0.0001:
		return dir
	var r := sqrt(_rng.randf()) * tan(deg_to_rad(half_angle_deg))
	var a := _rng.randf() * TAU
	var right := dir.cross(Vector3.UP).normalized()
	if right.length() < 0.1:
		right = Vector3.RIGHT
	var up := right.cross(dir).normalized()
	return (dir + right * cos(a) * r + up * sin(a) * r).normalized()


func _throw_origin() -> Vector3:
	return global_position + Vector3(0, current_height() - 0.25, 0) \
		+ Basis(Vector3.UP, cam.yaw) * Vector3(0.25 * cam.shoulder, 0, -0.3)


func _throw_velocity() -> Vector3:
	var t: Dictionary = Data.tables.grenades.throw
	var target := cam.aim_point(get_world_3d().direct_space_state, 600.0, [get_rid()])
	var dir := (target - _throw_origin()).normalized()
	var right := dir.cross(Vector3.UP).normalized()
	if right.length() > 0.1:
		dir = dir.rotated(right, deg_to_rad(float(t.get("upward_angle_deg", 12.0))))
	return dir * float(t.speed_m_s) + Vector3(velocity.x, 0, velocity.z)


func _throw_grenade() -> void:
	if frozen or dead or selected_grenade == "" or int(grenade_counts.get(selected_grenade, 0)) <= 0:
		return
	grenades.throw_local(peer_id, selected_grenade, _throw_origin(), _throw_velocity())
	grenade_counts[selected_grenade] = int(grenade_counts[selected_grenade]) - 1
	_fire_needs_release = true
	if not is_bot and _held_slot >= 0:
		# Keep the next one in hand; after the last, move on to the next slot.
		if int(grenade_counts[selected_grenade]) > 0:
			return
		_advance_from(_held_slot)
		return
	grenade_ready = false
	_pick_grenade(0)
	if current_weapon():
		current_weapon().on_draw()


## Local only: the dotted path a grenade would take while one is in hand.
func _update_arc() -> void:
	if _arc == null:
		_arc = MeshInstance3D.new()
		_arc.mesh = ImmediateMesh.new()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.78, 0.94, 0.24)
		m.no_depth_test = true
		_arc.material_override = m
		_arc.top_level = true
		add_child(_arc)
	var im: ImmediateMesh = _arc.mesh
	im.clear_surfaces()
	if not grenade_ready or dead:
		return
	var pts: PackedVector3Array = grenades.predict(get_world_3d().direct_space_state, _throw_origin(), _throw_velocity(), 3.0, [get_rid()])
	if pts.size() < 2:
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(0, pts.size() - 1, 2):
		im.surface_add_vertex(pts[i])
		im.surface_add_vertex(pts[i + 1])
	im.surface_end()


# ---------------------------------------------------------------- cars

## A car whose driver door is within reach and nobody is driving.
func nearest_enterable_car() -> Car:
	if arena == null:
		return null
	var best: Car = null
	var best_d := float(Data.tables.tuning.vehicle.get("enter_radius_m", 2.0))
	for c in arena.cars.values():
		var cc: Car = c
		if cc.driver != 0:
			continue
		var d := Vector2(global_position.x - cc.door_position().x, global_position.z - cc.door_position().z).length()
		if d <= best_d and absf(global_position.y - cc.global_position.y) < 1.5:
			best = cc
			best_d = d
	return best


## Local: the host said we're in.
func enter_car(c: Car) -> void:
	car = c
	in_vehicle = true
	crouching = false
	aiming = false
	grenade_ready = false
	held_item = ""
	_held_slot = -1
	exit_hold = 0.0
	_exit_after = -1.0
	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 0
	if current_weapon():
		current_weapon().cancel_reload()
	if cam:
		cam.vehicle = c
		cam.first_person = false


func _drive(delta: float) -> void:
	var can_act := not frozen and not input_blocked and not dead
	var input := _move_input() if can_act else Vector2.ZERO
	car.throttle = -input.y
	car.steer = input.x
	car.handbrake = can_act and _pressed("jump")
	global_position = car.seat_position()
	velocity = car.linear_velocity
	body_yaw = car.yaw()
	moving = false     # in a car you can heal while driving
	sprinting = false
	airborne = false
	aiming = false
	cam.aiming = false
	# Hold E to get out: ring fills in exit_hold_s, then out after exit_after_hold_s.
	var vcfg: Dictionary = Data.tables.tuning.vehicle
	if _exit_after >= 0.0:
		_exit_after -= delta
		if _exit_after < 0.0:
			_leave_car(true)
		return
	if can_act and _pressed("interact"):
		exit_hold = minf(1.0, exit_hold + delta / maxf(0.01, float(vcfg.get("exit_hold_s", 0.5))))
		if exit_hold >= 1.0:
			_exit_after = float(vcfg.get("exit_after_hold_s", 0.13))
	else:
		exit_hold = 0.0
	if dead:
		_leave_car(false)


## Get out at the driver door (or the other side / the roof if blocked).
## hurt: bail-out damage by the car's speed (not for round resets).
func _leave_car(hurt: bool) -> void:
	var c := car
	var speed := c.speed_kmh()
	var car_vel := c.linear_velocity
	car = null
	in_vehicle = false
	exit_hold = 0.0
	_exit_after = -1.0
	collision_layer = 2
	collision_mask = 1 | 2 | 4
	c.throttle = 0.0
	c.steer = 0.0
	c.handbrake = false
	if cam:
		cam.vehicle = null
		cam.yaw = c.yaw()
	arena.request_exit(c)
	if not hurt:
		return
	var spots := [c.door_position(), c.global_transform * Vector3(-c.shape.door.x, 0, c.shape.door.z),
		c.global_position + Vector3(0, c.shape.height + 0.1, 0)]
	var space := get_world_3d().direct_space_state
	for spot in spots:
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = _capsule
		q.transform = Transform3D(Basis.IDENTITY, (spot as Vector3) + Vector3(0, STAND_HEIGHT * 0.5 + 0.05, 0))
		q.collision_mask = 1 | 4
		if space.intersect_shape(q, 1).is_empty():
			global_position = spot
			break
	# You land running, carrying the car's motion up to sprint speed.
	var flat := Vector3(car_vel.x, 0, car_vel.z)
	velocity = flat.limit_length(float(_p.sprint_speed.weapon))
	var cfg: Dictionary = Data.tables.tuning.vehicle.exit_damage
	var dmg := ExitDamage.damage(speed, cfg)
	if dmg > 0:
		combat.request_self_damage(dmg, bool(cfg.get("ignores_armor", false)), peer_id)
	if current_weapon():
		current_weapon().on_draw()


## Rammed by a car (our own game decides our movement).
func knock_down(fling: Vector3) -> void:
	if dead or in_vehicle:
		return
	knocked = true
	if cam:
		cam.shake(0.8)
	if OS.get_cmdline_user_args().size() > 0:
		print("Car: %s knocked down, fling %s" % [display_name, fling.snappedf(0.1)])
	_knock_left = float(Data.tables.tuning.vehicle.ram.get("knockdown_s", 1.8))
	velocity = fling
	crouching = false
	grenade_ready = false
	held_item = ""
	_held_slot = -1
	if items_busy():
		combat.request_item_cancel(peer_id)
	if current_weapon():
		current_weapon().cancel_reload()


@rpc("any_peer", "reliable")
func knock_down_remote(fling: Vector3) -> void:
	knock_down(fling)


## Height of a climbable top just in front of you (0 if none): higher than a normal
## jump reaches but at most climb_assist_max_m, with room to stand on it.
func _ledge_ahead(fwd: Vector3) -> float:
	var max_h := float(_p.get("climb_assist_max_m", 1.5))
	var plain := float(_p.jump_velocity) * float(_p.jump_velocity) / (2.0 * float(_p.gravity))
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return 0.0
	fwd = fwd.normalized()
	var space := get_world_3d().direct_space_state
	for reach: float in [0.55, 0.8]:
		var top := global_position + fwd * reach + Vector3(0, max_h + 0.05, 0)
		var q := PhysicsRayQueryParameters3D.create(top, top - Vector3(0, max_h + 0.05, 0), 1 | 4)
		q.exclude = [get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var h: float = hit.position.y - global_position.y
		if h <= plain * 0.8 or h > max_h or (hit.normal as Vector3).y < 0.7:
			continue
		var room := PhysicsRayQueryParameters3D.create(hit.position + Vector3(0, 0.05, 0), hit.position + Vector3(0, 1.8, 0), 1 | 4)
		if space.intersect_ray(room).is_empty():
			return h
	return 0.0


func jumped_this_frame() -> bool:
	return _jumped_this_frame


# ---------------------------------------------------------------- replication

## Noise this player makes right now (see SoundCues). Works the same for your own
## character and the other player's copy, from the shared movement flags.
var _snd_was_air := false

func sound_cues(out: Array) -> void:
	var key := "player:%d" % peer_id
	var was_air := _snd_was_air
	_snd_was_air = airborne
	if dead or in_vehicle or not visible:
		return
	var cfg: Dictionary = Data.tables.get("sounds", {}).get("sources", {}).get("footsteps", {})
	var pos := global_position + Vector3(0, 0.1, 0)
	if was_air and not airborne:
		out.append({"kind": "footsteps", "pos": pos, "radius": float(cfg.get("land_m", 16.0)), "key": key})
		return
	if airborne or not moving:
		return
	var r := float(cfg.get("walk_m", 14.0))
	if sprinting:
		r = float(cfg.get("sprint_m", 24.0))
	elif crouching:
		r = float(cfg.get("crouch_m", 5.0))
	out.append({"kind": "footsteps", "pos": pos, "radius": r, "key": key})


func _flags() -> int:
	return int(aiming) | int(crouching) << 1 | int(sprinting) << 2 | int(moving) << 3 \
		| int(holding == "weapon") << 4 | int(dead) << 5 | int(airborne) << 6 \
		| int(in_vehicle) << 7 | int(knocked) << 8 | int(reloading) << 9 | int(equipped == "secondary") << 10 \
		| (_hand_slot() + 1) << 11


@rpc("authority", "unreliable_ordered", "call_remote")
func _send_state(pos: Vector3, vel: Vector3, b_yaw: float, a_yaw: float, a_pitch: float, flags: int) -> void:
	_snapshots.append([Time.get_ticks_msec() / 1000.0, pos, vel, b_yaw, a_yaw, a_pitch, flags])
	if _snapshots.size() > 30:
		_snapshots.pop_front()


func _interpolate() -> void:
	if _snapshots.is_empty():
		return
	var render_t := Time.get_ticks_msec() / 1000.0 - INTERP_DELAY
	var a: Array = _snapshots[0]
	var b: Array = _snapshots[_snapshots.size() - 1]
	for i in range(_snapshots.size() - 1):
		if _snapshots[i][0] <= render_t and _snapshots[i + 1][0] >= render_t:
			a = _snapshots[i]
			b = _snapshots[i + 1]
			break
	var span := maxf(0.0001, float(b[0]) - float(a[0]))
	var t := clampf((render_t - float(a[0])) / span, 0.0, 1.0)
	if render_t > float(b[0]):
		t = 1.0
	global_position = (a[1] as Vector3).lerp(b[1], t)
	velocity = b[2]
	body_yaw = lerp_angle(float(a[3]), float(b[3]), t)
	aim_yaw = lerp_angle(float(a[4]), float(b[4]), t)
	aim_pitch = lerpf(float(a[5]), float(b[5]), t)
	var f := int(b[6])
	aiming = f & 1 != 0
	crouching = f & 2 != 0
	sprinting = f & 4 != 0
	moving = f & 8 != 0
	holding = "weapon" if f & 16 != 0 else "empty"
	airborne = f & 64 != 0
	in_vehicle = f & 128 != 0
	knocked = f & 256 != 0
	reloading = f & 512 != 0
	if holding == "weapon":
		equipped = "secondary" if f & 1024 != 0 else "primary"
	_remote_hand_slot = ((f >> 11) & 7) - 1
	while _snapshots.size() > 2 and float(_snapshots[1][0]) < render_t:
		_snapshots.pop_front()


func _update_visuals(delta: float) -> void:
	_clock += delta
	_sounds()
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_flash.visible = false
	if not is_local:
		_crouch_t = move_toward(_crouch_t, 1.0 if crouching else 0.0, delta / maxf(0.01, float(_p.crouch_transition_s)))
	if combat:
		dead = combat.is_dead(peer_id)
	var h := current_height()
	_capsule.height = h
	_shape.position.y = h * 0.5
	var lying := dead or knocked
	if rig:
		if is_local:
			var w := current_weapon()
			reloading = w != null and w.is_reloading()
		_update_rig(delta)
	else:
		_visual.scale = Vector3(1, h / STAND_HEIGHT, 1)
		_visual.rotation = Vector3(-PI * 0.5 if lying else 0.0, body_yaw, 0)
		_visual.position.y = 0.3 if lying else 0.0

	_nameplate.position.y = h + 0.25
	# Hide your own body in first-person sights.
	_visual.visible = not (is_local and cam and cam.first_person)
	_gun.visible = holding == "weapon" and not dead and not in_vehicle and not knocked
	_update_held()
	if is_local and not is_bot and _dev_front != "":
		_dev_front_cam()
	if _gun.visible:
		_refresh_gun_model()
	if rig:
		_place_gun_in_hand()
	elif aiming:
		_gun.position = Vector3(0.22, STAND_HEIGHT - 0.42, -0.35)
		_gun.rotation = Vector3(aim_pitch, aim_yaw - body_yaw, 0)
	else:
		_gun.position = Vector3(0.25, 1.0, -0.25)
		_gun.rotation = Vector3(-0.5 if sprinting else -0.2, 0, 0)


# ---------------------------------------------------------------- item in hand

## Pouch slot (0-3) of the item or grenade in hand, or -1. Local players only.
func _hand_slot() -> int:
	var id := held_item if held_item != "" else (selected_grenade if grenade_ready else "")
	if id == "":
		return -1
	if _held_slot >= 0 and util_slot(_held_slot) == id:
		return _held_slot
	for k in 4:
		if util_slot(k) == id:
			return k
	return -1


## What's in the right hand instead of a gun: the item being used, the item or grenade
## taken out, or "".
func _hand_id() -> String:
	if combat:
		var st: Dictionary = combat.items_of(peer_id)
		var using := str(st.get("active", ""))
		if using == "":
			using = str(st.get("chain", ""))
		if using != "":
			return using
	if is_local:
		return held_item if held_item != "" else (selected_grenade if grenade_ready else "")
	return util_slot(_remote_hand_slot) if _remote_hand_slot >= 0 else ""


func _update_held() -> void:
	var id := _hand_id() if not (dead or in_vehicle or knocked) else ""
	if id != _held_id:
		_held_id = id
		if is_local and not is_bot and "--dev-hand-log" in OS.get_cmdline_user_args():
			print("HAND %.2f '%s' slot %d gun %s counts %s" % [Time.get_ticks_msec() / 1000.0, id, _held_slot,
				equipped if holding == "weapon" else "-", [util_count(util_slot(0)), util_count(util_slot(1)), util_count(util_slot(2)), util_count(util_slot(3))]])
		for c in _held.get_children():
			c.queue_free()
		if id != "":
			_held.add_child(HeldItem.build(id, Data))
	_held.visible = id != "" and not _gun.visible
	var phase := _plate_phase() if rig and _held.visible else -1.0
	_stuffing = phase >= 0.0
	if not _held.visible:
		return
	if _stuffing:
		_stuff_plate(phase)
		return
	if rig and _is_plate(id):
		# Carried at the side by its top edge, hanging just outside the leg.
		_held.top_level = true
		var b := Basis(Vector3.UP, body_yaw)
		_held.global_transform = Transform3D(b, rig.hand_r.global_position + Vector3(0, -HeldItem.PLATE_H * 0.5 + 0.035, 0) + b * Vector3(0.06, 0, 0))
		return
	if rig:
		_held.top_level = true
		var b := Basis.from_euler(Vector3(-0.6 if sprinting else -0.15, body_yaw, 0.0))
		_held.global_transform = Transform3D(b, rig.hand_r.global_position + b * Vector3(-0.01, 0.03, -0.06))
	else:
		_held.position = Vector3(0.25, 1.0, -0.3)


func _is_plate(id: String) -> bool:
	return str(Data.tables.consumables.items.get(id, {}).get("kind", "")) == "plate"


## 0..1 through putting the current plate on (the armour lands at 1), 1..2 through the
## gap before the next plate of a chain, or -1 when no plate is going on. Timed here
## (game time) from when the use started, so every game sees it in step with the bar.
func _plate_phase() -> float:
	if combat == null:
		return -1.0
	var st: Dictionary = combat.items_of(peer_id)
	var active := str(st.get("active", ""))
	var id := active if active != "" else str(st.get("chain", ""))
	if id == "" or not _is_plate(id):
		return -1.0
	var now := _clock
	if not is_same(st, _snap_seen):
		# A new use. Remember how long it had left when we first saw it: the host's
		# copy counts down by itself, the others' don't, so time it from here.
		_snap_seen = st
		_snap_t = now
		_snap_left = float(st.get("left", 0.0)) if active != "" else 0.0
	var it: Dictionary = Data.tables.consumables.items[id]
	var total := maxf(0.01, float(st.get("total", it.get("use_time", 1.0))))
	var e := now - _snap_t
	if e < _snap_left:
		return clampf(1.0 - (_snap_left - e) / total, 0.0, 1.0)
	# The armour is on; the gap before the next plate of a chain.
	return 1.0 + clampf((e - _snap_left) / maxf(0.01, float(it.get("chain_gap_s", 0.3))), 0.0, 1.0)


func _bone_pos(bone: String) -> Vector3:
	var i := rig.skeleton.find_bone(bone)
	return rig.skeleton.global_transform * rig.skeleton.get_bone_global_pose(i).origin


## Putting a plate in, one-handed, in step with the use bar: the right hand lifts it by
## its top edge from beside the leg up over the front of the vest, then pushes it down
## inside so it's in just as the armour lands (p = 1). Between plates of a chain
## (p 1..2) the hand goes back down to the side for the next one.
func _stuff_plate(p: float) -> void:
	_held.top_level = true
	var b := Basis(Vector3.UP, body_yaw)
	var chest := _bone_pos("spine_03")
	var down := rig.shoulder_r.global_position + b * Vector3(0.06, -0.58, 0.0)
	var up := chest + b * Vector3(0.06, 0.4, -0.24)
	var inside := chest + b * Vector3(0.03, 0.24, -0.16)
	var hand := inside
	var out := 0.0                       # 1: out beside the leg, 0: in front of the chest
	if p < 0.4:
		var k := smoothstep(0.0, 1.0, p / 0.4)
		hand = down.lerp(up, k)
		out = 1.0 - k
	elif p < 0.95:
		hand = up.lerp(inside, smoothstep(0.0, 1.0, (p - 0.4) / 0.55))
	elif p > 1.0:
		hand = inside.lerp(down, smoothstep(0.0, 1.0, p - 1.0))
		out = p - 1.0
	_held.global_transform = Transform3D(b, hand + Vector3(0, -HeldItem.PLATE_H * 0.5 + 0.035, 0) + b * Vector3(0.06 * out, 0, 0))
	_held.visible = p < 0.97                 # in the vest as the armour goes up
	rig.right_target.global_position = hand
	rig.right_pole.global_position = hand + b * Vector3(0.5, -0.3, 0.35)


func _dev_front_cam() -> void:
	if _dev_cam == null:
		_dev_cam = Camera3D.new()
		_dev_cam.top_level = true
		_dev_cam.fov = 40
		add_child(_dev_cam)
		_dev_cam.current = true
	var b := Basis(Vector3.UP, body_yaw)
	var chest := global_position + Vector3(0, current_height() * 0.72, 0)
	_dev_cam.global_position = chest + b * Vector3(-0.55, 0.15, -1.6)
	_dev_cam.look_at(chest, Vector3.UP)
	if _dev_front == "true" or _dev_shot_n >= 12:
		return
	Engine.time_scale = 0.2 if _stuffing else 1.0     # slow it down to catch the move
	if not _stuffing:
		return
	var ph := _plate_phase()
	if ph >= _dev_shot_n * 0.09:
		get_viewport().get_texture().get_image().save_png("%s_%02d_p%03d.png" % [_dev_front, _dev_shot_n, int(ph * 100)])
		_dev_shot_n += 1
		if _dev_shot_n >= 12:
			Engine.time_scale = 1.0
