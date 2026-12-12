extends Control
## In-match HUD, laid out like the reference game (positions as fractions of the screen):
## - top centre: compass strip with a centre marker, then score/timer
## - bottom left: name, segmented armor bar (blue) over the health bar (white) with a
##   red damage trail (drains ~1.2 s) and armor that eases in per segment (~1.1 s)
## - bottom right: slots 1-6 (two weapon slots, four item slots), "mag|reserve" ammo,
##   lime reload fill rising from the bottom, lime outline on the selected slot
## - centre: dot (always) + 4 ticks whose gap follows the measured spread; hit markers

var player: Player
var combat: Node

const LIME := Color(0.78, 0.94, 0.24)
const ARMOR_BLUE := Color(0.23, 0.62, 0.91)
const SLOT_BG := Color(0.1, 0.1, 0.1, 0.55)
const MK_COLORS := {1: Color(0.25, 0.45, 0.25, 0.75), 2: Color(0.2, 0.35, 0.6, 0.75), 3: Color(0.45, 0.22, 0.55, 0.75)}

var _gap_deg := 2.6
var _cfg: Dictionary
var _font: Font
var _shown_hp := 100.0
var _chip_hp := 100.0
var _chip_hold := 0.0
var _shown_armor := 0.0
var _hit_t := 0.0
var _hit_kill := false
var _center: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = UI.theme()
	_font = ThemeDB.fallback_font
	_cfg = Data.tables.tuning.camera.get("reticle", {})
	_center = UI.label("", 40)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.set_anchors_and_offsets_preset(PRESET_CENTER)
	_center.position.y -= 150
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_center.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_center.add_theme_constant_override("outline_size", 6)
	add_child(_center)
	if combat:
		combat.hit_confirmed.connect(func(_head, killed):
			_hit_t = 0.18
			_hit_kill = killed)


func _process(delta: float) -> void:
	var target := float(_cfg.get("hip_gap_deg", 2.6))
	if player:
		if player.aiming:
			target = float(_cfg.get("ads_gap_deg", 0.7))
		elif player.moving or not player.is_on_floor():
			target = float(_cfg.get("moving_gap_deg", 3.4))
	_gap_deg = lerpf(_gap_deg, target, clampf(delta * 3.0 / maxf(0.05, float(_cfg.get("settle_s", 0.6))), 0.0, 1.0))
	_hit_t = maxf(0.0, _hit_t - delta)

	var hs := _my_health()
	if hs:
		# Health: white bar snaps down, red trail waits briefly then drains over ~1.2 s.
		if hs.hp < _shown_hp:
			_chip_hold = 0.35
		_shown_hp = float(hs.hp)
		if _chip_hp < _shown_hp:
			_chip_hp = _shown_hp
		elif _chip_hold > 0.0:
			_chip_hold -= delta
		else:
			_chip_hp = move_toward(_chip_hp, _shown_hp, float(hs.max_hp) / 1.2 * delta)
		# Armor: drops instantly, fills in with an ease-out (~1.1 s per segment).
		if hs.armor < _shown_armor:
			_shown_armor = float(hs.armor)
		else:
			_shown_armor = lerpf(_shown_armor, float(hs.armor), clampf(delta * 3.5, 0.0, 1.0))
	_update_center_text()
	queue_redraw()


func _my_health() -> HealthState:
	if combat == null or player == null:
		return null
	return combat.health.get(player.peer_id)


func _update_center_text() -> void:
	var ev: Dictionary = MatchManager.last_event
	var txt := ""
	match MatchManager.state:
		MatchManager.State.COUNTDOWN:
			txt = "Get ready  %d" % int(ceil(MatchManager.time_left))
		MatchManager.State.ACTIVE:
			if player and player.dead:
				txt = "You died" + ("  -  respawning" if MatchManager.settings.get("mode") == "kills" else "")
		MatchManager.State.ROUND_END:
			txt = ("%s wins the round" % Net.player_name(int(ev.winner))) if int(ev.get("winner", 0)) != 0 else "Round draw"
		MatchManager.State.MATCH_END:
			txt = ("%s WINS" % Net.player_name(int(ev.winner))) if int(ev.get("winner", 0)) != 0 else "Draw"
	_center.text = txt


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var vp := get_viewport_rect().size
	var k := vp.y / 1126.0   # scale relative to the reference screenshot height
	_draw_compass(vp, k)
	_draw_score(vp, k)
	_draw_health(vp, k)
	_draw_slots(vp, k)
	_draw_reticle(vp)
	if Settings.show_fps:
		_text(Vector2(vp.x * 0.02, vp.y * 0.02 + 12 * k), "FPS: %d   PING: %d MS" % [Engine.get_frames_per_second(), _ping_ms()], int(13 * k), Color(1, 1, 1, 0.8))
		if player:
			var hv := Vector2(player.velocity.x, player.velocity.z).length()
			_text(Vector2(vp.x * 0.02, vp.y * 0.02 + 32 * k), "%.2f m/s" % hv, int(13 * k), Color(1, 1, 1, 0.8))


func _text(pos: Vector2, s: String, size: int, col := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string_outline(_font, pos, s, align, width, size, maxi(2, size / 6), Color(0, 0, 0, 0.6))
	draw_string(_font, pos, s, align, width, size, col)


func _draw_compass(vp: Vector2, k: float) -> void:
	if player == null or player.cam == null:
		return
	var x0 := vp.x * 0.39
	var x1 := vp.x * 0.62
	var cx := (x0 + x1) * 0.5
	var y := vp.y * 0.055
	var px_per_deg := vp.x * 0.00183
	draw_rect(Rect2(x0, y - 14 * k, x1 - x0, 26 * k), Color(0, 0, 0, 0.18))
	draw_line(Vector2(cx, y - 32 * k), Vector2(cx, y - 18 * k), Color.WHITE, 2.0 * k)
	var heading := fposmod(-rad_to_deg(player.cam.yaw), 360.0)
	var labels := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}
	var start := int(floor((heading - 70.0) / 15.0)) * 15
	for d in range(start, int(heading + 70.0) + 15, 15):
		var x := cx + (float(d) - heading) * px_per_deg
		if x < x0 or x > x1:
			continue
		var dd := posmod(d, 360)
		var fade := 1.0 - clampf(absf(x - cx) / ((x1 - x0) * 0.5), 0.0, 1.0) * 0.6
		var s: String = labels.get(dd, str(dd))
		var size := int((17 if labels.has(dd) else 13) * k)
		_text(Vector2(x - 40 * k, y + 5 * k), s, size, Color(1, 1, 1, fade), HORIZONTAL_ALIGNMENT_CENTER, 80 * k)


func _draw_score(vp: Vector2, k: float) -> void:
	var mode: String = MatchManager.settings.get("mode", "rounds")
	var parts := []
	for id in MatchManager.scores:
		var s: Dictionary = MatchManager.scores[id]
		parts.append("%s  %d" % [Net.player_name(id), int(s.rounds if mode == "rounds" else s.kills)])
	var t := ""
	if MatchManager.time_left >= 0.0:
		var secs := int(ceil(MatchManager.time_left))
		t = "   %d:%02d" % [secs / 60, secs % 60]
	var line := "   |   ".join(parts) + t
	_text(Vector2(vp.x * 0.5 - 300 * k, vp.y * 0.105), line, int(17 * k), Color(1, 1, 1, 0.95), HORIZONTAL_ALIGNMENT_CENTER, 600 * k)


func _draw_health(vp: Vector2, k: float) -> void:
	if player == null:
		return
	var x0 := vp.x * 0.022
	var x1 := vp.x * 0.167
	var w := x1 - x0
	draw_circle(Vector2(x0 + 5 * k, vp.y * 0.912 - 5 * k), 5 * k, Color(0.3, 0.85, 0.35))
	_text(Vector2(x0 + 16 * k, vp.y * 0.912), Net.player_name(player.peer_id), int(15 * k))
	var hs := _my_health()
	if hs == null:
		return
	# Armor: one block per 25 points, small gaps between.
	if hs.armor_max > 0:
		var segs := maxi(1, int(ceil(float(hs.armor_max) / float(hs.segment_size))))
		var gap := 4.0 * k
		var seg_w := (w - gap * (segs - 1)) / segs
		var y := vp.y * 0.925
		var hgt := 4.0 * k
		for i in segs:
			var sx := x0 + i * (seg_w + gap)
			draw_rect(Rect2(sx, y, seg_w, hgt), Color(0, 0, 0, 0.45))
			var fill := clampf((_shown_armor - i * hs.segment_size) / float(hs.segment_size), 0.0, 1.0)
			if fill > 0.0:
				draw_rect(Rect2(sx, y, seg_w * fill, hgt), ARMOR_BLUE)
	# Health
	var hy := vp.y * 0.935
	var hh := 9.0 * k
	draw_rect(Rect2(x0, hy, w, hh), Color(0, 0, 0, 0.45))
	var maxhp := float(maxi(1, hs.max_hp))
	draw_rect(Rect2(x0, hy, w * clampf(_chip_hp / maxhp, 0, 1), hh), Color(0.85, 0.15, 0.12))
	draw_rect(Rect2(x0, hy, w * clampf(_shown_hp / maxhp, 0, 1), hh), Color(0.93, 0.93, 0.9))


func _draw_slots(vp: Vector2, k: float) -> void:
	if player == null:
		return
	var y0 := vp.y * 0.90
	var sh := vp.y * 0.048
	var big_w := vp.x * 0.0715
	var small_w := vp.x * 0.0275
	var x := vp.x * 0.671
	var lo: Dictionary = Net.players.get(player.peer_id, {}).get("loadout", {})
	var item_slots := _item_slots(lo)
	for i in 6:
		var big := i < 2
		var sw := big_w if big else small_w
		var r := Rect2(x, y0, sw, sh)
		var slot := "primary" if i == 0 else ("secondary" if i == 1 else "")
		var wpn: WeaponState = player.weapons.get(slot) if big else null
		var bg := SLOT_BG
		if wpn:
			bg = MK_COLORS.get(int(wpn.stats.mk), SLOT_BG) if slot == "primary" else MK_COLORS[1]
		draw_rect(r, bg)
		if wpn:
			_text(Vector2(x + 6 * k, y0 + 16 * k), str(wpn.stats.name), int(12 * k), Color(1, 1, 1, 0.85))
			var ammo := "%d|%s" % [wpn.mag, "∞" if wpn.infinite_reserve else str(wpn.reserve)]
			_text(Vector2(x, y0 + sh - 6 * k), ammo, int(15 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, sw - 4 * k)
			if wpn.is_reloading():
				var f := wpn.reload_progress()
				draw_rect(Rect2(x, y0 + sh * (1.0 - f), sw, sh * f), Color(LIME, 0.45))
			elif player.equipped == slot:
				draw_rect(r, LIME, false, 2.0 * k)
		elif not big:
			var it: Array = item_slots[i - 2]
			if it.is_empty():
				draw_line(r.position + Vector2(sw * 0.3, sh * 0.3), r.position + Vector2(sw * 0.7, sh * 0.7), Color(1, 1, 1, 0.25), 1.5 * k)
				draw_line(r.position + Vector2(sw * 0.7, sh * 0.3), r.position + Vector2(sw * 0.3, sh * 0.7), Color(1, 1, 1, 0.25), 1.5 * k)
			else:
				_text(Vector2(x + 3 * k, y0 + 15 * k), str(it[0]), int(10 * k), Color(1, 1, 1, 0.8))
				_text(Vector2(x, y0 + sh - 5 * k), str(it[1]), int(13 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, sw - 4 * k)
		_text(Vector2(x, vp.y * 0.977), str(i + 1), int(13 * k), Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, sw)
		x += sw + vp.x * 0.0035


## Slots 3-6: healing, plates, grenades, spare. Each is [short name, count] or [].
func _item_slots(lo: Dictionary) -> Array:
	var items: Dictionary = lo.get("items", {})
	var heal := []
	var plate := []
	for id in items:
		var kind := str(Data.tables.consumables.items[id].kind)
		var entry := [Data.display_name("items", id).split(" ")[0], int(items[id])]
		if kind == "plate":
			if plate.is_empty():
				plate = entry
			else:
				plate[1] = int(plate[1]) + int(items[id])
		elif heal.is_empty():
			heal = entry
	var nade := []
	for id in lo.get("grenades", {}):
		nade = [Data.display_name("grenades", id).split(" ")[0], int(lo.grenades[id])]
		break
	return [heal, plate, nade, []]


func _draw_reticle(vp: Vector2) -> void:
	if player == null or player.cam == null or player.dead:
		return
	var c := vp * 0.5
	var w := maxf(2.0, 2.0 * vp.y / 720.0)
	var col := Color(1, 1, 1, 0.95)
	var shadow := Color(0, 0, 0, 0.5)
	draw_circle(c + Vector2(0.5, 0.5), w * 0.9, shadow)
	draw_circle(c, w * 0.75, col)
	if player.holding == "weapon":
		var half_v := deg_to_rad(player.cam.camera.fov) * 0.5
		var gap := tan(deg_to_rad(_gap_deg)) / tan(half_v) * (vp.y * 0.5)
		var tick := 10.0 * vp.y / 720.0
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var a: Vector2 = c + d * gap
			var b: Vector2 = c + d * (gap + tick)
			draw_line(a + Vector2(1, 1), b + Vector2(1, 1), shadow, w)
			draw_line(a, b, col, w)
	if _hit_t > 0.0:
		var hc := Color(1, 0.25, 0.2) if _hit_kill else Color.WHITE
		var r0 := 7.0 * vp.y / 720.0
		var r1 := 14.0 * vp.y / 720.0
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var n: Vector2 = d.normalized()
			draw_line(c + n * r0, c + n * r1, hc, w)


func _ping_ms() -> int:
	var mp := multiplayer.multiplayer_peer
	if mp is ENetMultiplayerPeer and not Net.is_host():
		var pp: ENetPacketPeer = (mp as ENetMultiplayerPeer).get_peer(1)
		if pp:
			return int(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
	return 0
