class_name GameAudio
extends Node3D
## Every sound in a match. Each game plays its own sounds from what it already knows
## (shots it simulates, players and cars it sees), so nothing extra goes over the network.
##
## Distances come from data/sounds.json: footsteps and engines are heard as far as their
## sound indicator reaches, so what you hear and what the HUD shows always agree.
## Sound files live in assets/audio (see assets/CREDITS.md).

const DIR := "res://assets/audio/"
const POOL := 24
## Past this distance the other player's gun uses its "far" recording.
const FAR_SHOT_M := 35.0
const STEP_SOUNDS := 6

static var _streams := {}

var arena: Node
var _pool: Array[AudioStreamPlayer3D] = []
var _next := 0
var _ui: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()
var _last_step := 0
var _deaf_left := 0.0
var _deaf_total := 0.0
var _muffle: AudioEffectLowPassFilter
var _ring: AudioStreamPlayer


func _ready() -> void:
	name = "Audio"
	_rng.randomize()
	for i in POOL:
		var p := AudioStreamPlayer3D.new()
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		_pool.append(p)
	_ui = AudioStreamPlayer.new()
	add_child(_ui)
	add_limiter()


## Many shots at once (a burst plus the other player's) can sum past full scale:
## a limiter on the master bus keeps that from crackling.
static func add_limiter() -> void:
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter:
			return
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -0.5
	AudioServer.add_bus_effect(0, lim)


func connect_combat(combat: Node) -> void:
	combat.hit_confirmed.connect(func(head: bool, killed: bool):
		play_ui("fx/hit_head" if head else "fx/hit_marker", -2.0 if head else -6.0)
		if killed:
			play_ui("fx/kill", -4.0))


# ---------------------------------------------------------------- basics

static func stream(key: String) -> AudioStream:
	if _streams.has(key):
		return _streams[key]
	var path := DIR + key + ".ogg"
	var s: AudioStream = load(path) if ResourceLoader.exists(path) else null
	_streams[key] = s
	return s


static func looped(key: String) -> AudioStream:
	var s := stream(key)
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	return s


## One-off sound at a point. max_m: silent beyond this; full volume within ~max_m/8.
func play_at(key: String, pos: Vector3, max_m: float, volume_db := 0.0, pitch := 1.0) -> void:
	var s := stream(key)
	if s == null or not is_inside_tree():
		return
	var p := _pool[_next]
	_next = (_next + 1) % POOL
	p.stream = s
	p.max_distance = max_m
	p.unit_size = maxf(1.0, max_m / 8.0)
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.global_position = pos
	p.play()


func play_ui(key: String, volume_db := 0.0) -> void:
	var s := stream(key)
	if s == null:
		return
	# Separate player per sound so quick hits don't cut each other off.
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = volume_db
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## A looping 3D sound that follows `parent` (cars: engine, tyres).
static func make_loop(key: String, parent: Node3D, max_m: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = looped(key)
	p.max_distance = max_m
	p.unit_size = maxf(1.0, max_m / 6.0)
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	parent.add_child(p)
	return p


# ---------------------------------------------------------------- flashbang ears

## Ears ringing: everything goes muffled under a high whine for `seconds`, then clears.
func deafen(seconds: float) -> void:
	if seconds <= _deaf_left:
		return
	_deaf_left = seconds
	_deaf_total = seconds
	if _muffle == null:
		_muffle = AudioEffectLowPassFilter.new()
		_muffle.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(0, _muffle, 0)
	if _ring == null:
		_ring = AudioStreamPlayer.new()
		_ring.stream = stream("fx/ear_ring")
		add_child(_ring)
	_ring.volume_db = -8.0
	_ring.play()


func _process(delta: float) -> void:
	if _muffle == null:
		return
	_deaf_left = maxf(0.0, _deaf_left - delta)
	var k := clampf(_deaf_left / maxf(0.01, minf(_deaf_total, 1.5)), 0.0, 1.0)   # 1 deaf .. 0 clear
	_muffle.cutoff_hz = lerpf(20000.0, 450.0, k)
	if _ring and _ring.playing:
		_ring.volume_db = lerpf(-40.0, -8.0, k)
		if _deaf_left <= 0.0:
			_ring.stop()
	if _deaf_left <= 0.0:
		_remove_muffle()


func _remove_muffle() -> void:
	if _muffle == null:
		return
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) == _muffle:
			AudioServer.remove_bus_effect(0, i)
			break
	_muffle = null


func _exit_tree() -> void:
	_remove_muffle()


func _cfg(section: String) -> Dictionary:
	var data := get_node_or_null("/root/Data")
	if data == null:
		return {}
	return data.tables.get("sounds", {}).get("audio", {}).get(section, {})


# ---------------------------------------------------------------- guns

## A shot fired. Your own gun plays close and dry; the other player's is placed in the
## world and switches to the distant recording when they're far away.
func gun_shot(shooter: Node3D, stats: Dictionary, local: bool) -> void:
	var name_near := str(stats.get("sound", "rifle"))
	var name_far := str(stats.get("sound_far", name_near))
	var pitch := _rng.randf_range(0.97, 1.03)
	var cfg := _cfg("guns")
	if local:
		var s := stream("guns/%s_near" % name_near)
		if s:
			var p := AudioStreamPlayer.new()
			p.stream = s
			p.volume_db = float(cfg.get("own_db", -5.0))
			p.pitch_scale = pitch
			add_child(p)
			p.finished.connect(p.queue_free)
			p.play()
		return
	var pos := shooter.global_position + Vector3(0, 1.4, 0)
	var ear := _ear()
	var far := ear.distance_to(pos) > FAR_SHOT_M
	var key := "guns/%s_%s" % [name_far if far else name_near, "far" if far else "near"]
	if stream(key) == null:
		key = "guns/%s_near" % name_near
	play_at(key, pos, float(cfg.get("max_m", 400.0)), float(cfg.get("other_db", 0.0)), pitch)


func reload(who: Node3D, stats: Dictionary) -> void:
	var kind: String = {"shotgun": "shotgun", "pistol": "pistol"}.get(str(stats.get("class", "rifle")), "rifle")
	play_at("reload/" + str(kind), who.global_position + Vector3(0, 1.2, 0), float(_cfg("guns").get("reload_m", 12.0)), -4.0)


## A bullet landing: kind "world", "car" or "player".
func impact(pos: Vector3, kind: String) -> void:
	var key: String = {"car": "fx/impact_metal", "player": "fx/impact_body"}.get(kind, "fx/impact_concrete")
	play_at(str(key), pos, float(_cfg("impacts").get("max_m", 30.0)), -8.0, _rng.randf_range(0.85, 1.15))


# ---------------------------------------------------------------- people

## One footstep, heard as far as the footsteps indicator reaches (radius_m).
func footstep(pos: Vector3, radius_m: float, loud := 0.0) -> void:
	var i := _rng.randi_range(1, STEP_SOUNDS)
	if i == _last_step:
		i = i % STEP_SOUNDS + 1
	_last_step = i
	play_at("steps/step_%d" % i, pos, radius_m, -6.0 + loud, _rng.randf_range(0.92, 1.08))


func door(pos: Vector3, opening: bool) -> void:
	play_at("car/door_open" if opening else "car/door_close", pos, 25.0, -6.0)


func crash(pos: Vector3, strength: float) -> void:
	play_at("car/crash", pos, 80.0, lerpf(-12.0, 0.0, clampf(strength, 0.0, 1.0)), _rng.randf_range(0.9, 1.1))


func _ear() -> Vector3:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	return cam.global_position if cam else Vector3.ZERO
