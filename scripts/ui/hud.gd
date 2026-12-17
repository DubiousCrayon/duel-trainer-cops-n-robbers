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
var sounds: SoundCues

const LIME := Color(0.78, 0.94, 0.24)
const ARMOR_BLUE := Color(0.23, 0.62, 0.91)
const SLOT_BG := Color(0.1, 0.1, 0.1, 0.55)
const MK_RARITY := {1: "common", 2: "rare", 3: "legendary"}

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
var _toast := ""
var _toast_t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = UI.theme()
	_font = UI.font(600)
	_cfg = Data.tables.tuning.camera.get("reticle", {})
	_center = UI.heading("", 64)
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
		combat.item_denied.connect(func(reason):
			_toast = reason
			_toast_t = 1.5)


func _process(delta: float) -> void:
	var target := float(_cfg.get("hip_gap_deg", 2.6))
	if player:
		if player.aiming:
			target = float(_cfg.get("ads_gap_deg", 0.7))
		elif player.moving or not player.is_on_floor():
			target = float(_cfg.get("moving_gap_deg", 3.4))
	_gap_deg = lerpf(_gap_deg, target, clampf(delta * 3.0 / maxf(0.05, float(_cfg.get("settle_s", 0.6))), 0.0, 1.0))
	_hit_t = maxf(0.0, _hit_t - delta)
	_toast_t = maxf(0.0, _toast_t - delta)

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
			_center.add_theme_color_override("font_color", UI.TEXT)
		MatchManager.State.ACTIVE:
			if player and player.dead:
				txt = "You died" + ("  -  respawning" if MatchManager.settings.get("mode") == "kills" else "")
		MatchManager.State.ROUND_END:
			var w := int(ev.get("winner", 0))
			txt = "Round draw" if w == 0 else ("Round won" if player and w == player.peer_id else "Round lost")
			_center.add_theme_color_override("font_color", UI.TEXT if w == 0 else (UI.LIME if player and w == player.peer_id else Color(1, 0.35, 0.3)))
		MatchManager.State.MATCH_END:
			var w2 := int(ev.get("winner", 0))
			txt = "Draw" if w2 == 0 else ("Victory" if player and w2 == player.peer_id else "%s wins" % Net.player_name(w2))
			_center.add_theme_color_override("font_color", UI.TEXT if w2 == 0 else (UI.LIME if player and w2 == player.peer_id else Color(1, 0.35, 0.3)))
	_center.text = txt.to_upper()


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var vp := get_viewport_rect().size
	var k := vp.y / 1126.0   # scale relative to the reference screenshot height
	_draw_compass(vp, k)
	_draw_score(vp, k)
	_draw_health(vp, k)
	_draw_slots(vp, k)
	_draw_reticle(vp)
	_draw_sound_cues(vp)
	_draw_item_use(vp, k)
	_draw_car_ui(vp, k)
	if Settings.show_fps:
		_text(Vector2(vp.x * 0.02, vp.y * 0.02 + 12 * k), "FPS: %d   PING: %d MS" % [Engine.get_frames_per_second(), _ping_ms()], int(13 * k), Color(1, 1, 1, 0.8))
		if player:
			var hv := Vector2(player.velocity.x, player.velocity.z).length()
			_text(Vector2(vp.x * 0.02, vp.y * 0.02 + 32 * k), "%.2f m/s" % hv, int(13 * k), Color(1, 1, 1, 0.8))
	_draw_flash(vp)


## Flashed: the whole screen goes white, then the picture comes back over the last second.
func _draw_flash(vp: Vector2) -> void:
	if player == null or player.blind_left <= 0.0:
		return
	var a := clampf(player.blind_left / 1.2, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, vp), Color(1, 1, 0.97, a * a * (3.0 - 2.0 * a)))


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


## Scoreboard: [COP  name  score] [timer] [score  name  ROBBER]. A side with several
## people (you against several AIs) shows "3 × name" and pips for who's still up.
func _draw_score(vp: Vector2, k: float) -> void:
	var mode: String = MatchManager.settings.get("mode", "rounds")
	var ids: Array = Net.seat_order().filter(func(id): return MatchManager.scores.has(id))   # cop on the left
	var teams: Array = []           # [[side, ids], ...] cop first
	for id in ids:
		var sd := Net.side_of(id)
		if teams.is_empty() or str(teams[-1][0]) != sd or sd == "":
			teams.append([sd, []])
		(teams[-1][1] as Array).append(id)
	var cx := vp.x * 0.5
	var y := vp.y * 0.085
	var h := 34.0 * k
	var side_w := 170.0 * k
	var mid_w := 86.0 * k
	var f2 := UI.font(700, true)
	# Timer in the middle.
	draw_rect(Rect2(cx - mid_w * 0.5, y, mid_w, h), Color(0.05, 0.05, 0.06, 0.8))
	if MatchManager.time_left >= 0.0:
		var secs := int(ceil(MatchManager.time_left))
		draw_string(_font, Vector2(cx - mid_w * 0.5, y + h * 0.72), "%d:%02d" % [secs / 60, secs % 60], HORIZONTAL_ALIGNMENT_CENTER, mid_w, int(19 * k), Color.WHITE)
	for i in mini(2, teams.size()):
		var team: Array = teams[i][1]
		var n := 0
		for id: int in team:
			var sc: Dictionary = MatchManager.scores[id]
			n = maxi(n, int(sc.rounds)) if mode == "rounds" else n + int(sc.kills)
		var left := i == 0
		var x0 := cx - mid_w * 0.5 - side_w if left else cx + mid_w * 0.5
		var tint := Color(0.2, 0.36, 0.75, 0.85) if str(teams[i][0]) == "cop" else Color(0.72, 0.22, 0.18, 0.85)
		draw_rect(Rect2(x0, y, side_w, h), Color(0.05, 0.05, 0.06, 0.65))
		var score_w := 44.0 * k
		var sx := x0 + side_w - score_w if left else x0
		draw_rect(Rect2(sx, y, score_w, h), tint)
		draw_string(f2, Vector2(sx, y + h * 0.76), str(n), HORIZONTAL_ALIGNMENT_CENTER, score_w, int(23 * k), Color.WHITE)
		var name_x := x0 + 10 * k if left else x0 + score_w + 10 * k
		var first: int = team[0]
		var nm := Net.player_name(first).to_upper()
		if team.size() > 1 and Net.is_bot(first):
			nm = "%d × %s" % [team.size(), str(Data.tables.get("bots", {}).get("names", {}).get(str(Net.players.get(first, {}).get("bot", "")), "Bot")).to_upper()]
		var me := player != null and team.has(player.peer_id)
		draw_string(_font, Vector2(name_x, y + h * 0.7), nm, HORIZONTAL_ALIGNMENT_RIGHT if left else HORIZONTAL_ALIGNMENT_LEFT,
			side_w - score_w - 20 * k, int(16 * k), UI.LIME if me else Color(1, 1, 1, 0.9))
		# Who's still up on a side with several people.
		if team.size() > 1 and combat:
			var r := 4.0 * k
			for j in team.size():
				var up: bool = combat.health.has(team[j]) and not (combat.health[team[j]] as HealthState).is_dead()
				var px := (x0 + side_w - score_w - 10 * k - j * 12 * k) if left else (x0 + score_w + 10 * k + j * 12 * k)
				var c := Vector2(px, y + h + 8 * k)
				if up:
					draw_circle(c, r, tint.lightened(0.3))
				else:
					draw_arc(c, r, 0, TAU, 12, Color(1, 1, 1, 0.35), 1.5 * k)
	if mode == "rounds":
		var goal := int(MatchManager.settings.get("rounds_to_win", 3))
		_text(Vector2(cx - 200 * k, y + h + 18 * k), "FIRST TO %d" % goal, int(13 * k), Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, 400 * k)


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
		if wpn:
			var rarity: String = MK_RARITY.get(int(wpn.stats.mk), "common") if slot == "primary" else "common"
			draw_texture_rect(UI.tile_texture(rarity), r, false)
			_icon(Icons.gun(str(wpn.stats.id), int(wpn.stats.mk)), Rect2(r.position + Vector2(sw * 0.08, sh * 0.12), Vector2(sw * 0.62, sh * 0.76)))
			_text(Vector2(x + 17 * k, y0 + 11 * k), str(wpn.stats.name), int(11 * k), Color(1, 1, 1, 0.8))
			var ammo := "%d|%s" % [wpn.mag, "∞" if wpn.infinite_reserve else str(wpn.reserve)]
			_text(Vector2(x, y0 + sh - 6 * k), ammo, int(15 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, sw - 4 * k)
			if wpn.is_reloading():
				var f := wpn.reload_progress()
				draw_rect(Rect2(x, y0 + sh * (1.0 - f), sw, sh * f), Color(LIME, 0.45))
			elif player.equipped == slot and player.holding == "weapon":
				draw_rect(r, LIME, false, 2.0 * k)
		else:
			draw_rect(r, SLOT_BG)
		if not big:
			var it: Array = item_slots[i - 2]
			if not it.is_empty() and it.size() > 4:
				draw_texture_rect(UI.tile_texture(_rarity(str(it[4]))), r, false)
				_icon(Icons.item(str(it[4])), Rect2(r.position + Vector2(sw * 0.12, sh * 0.1), Vector2(sw * 0.76, sh * 0.62)))
			if it.size() > 2 and bool(it[2]):
				var f := _item_progress()
				draw_rect(Rect2(x, y0 + sh * (1.0 - f), sw, sh * f), Color(LIME, 0.45))
				draw_rect(r, LIME, false, 2.0 * k)
			if it.size() > 3 and bool(it[3]):
				draw_rect(r, LIME, false, 2.0 * k)
			if it.is_empty():
				draw_line(r.position + Vector2(sw * 0.3, sh * 0.3), r.position + Vector2(sw * 0.7, sh * 0.7), Color(1, 1, 1, 0.25), 1.5 * k)
				draw_line(r.position + Vector2(sw * 0.7, sh * 0.3), r.position + Vector2(sw * 0.3, sh * 0.7), Color(1, 1, 1, 0.25), 1.5 * k)
			else:
				_text(Vector2(x, y0 + sh - 5 * k), str(it[1]), int(13 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, sw - 4 * k)
		# The key for this box, top left (1-2 guns, 3-6 the pouch slots).
		var tag := Rect2(x, y0, 13 * k, 13 * k)
		draw_rect(tag, Color(0, 0, 0, 0.55))
		_text(Vector2(x, y0 + 10.5 * k), str(i + 1), int(11 * k), Color(1, 1, 1, 0.95), HORIZONTAL_ALIGNMENT_CENTER, 13 * k)
		x += sw + vp.x * 0.0035


## Slots 3-6: the 4 pouch slots in the order you put them in your loadout. Each is
## [short name, count, in use, grenade in hand, id] or [] (empty slot).
func _item_slots(lo: Dictionary) -> Array:
	var st: Dictionary = combat.items_of(player.peer_id) if combat else {}
	var using := str(st.get("active", ""))
	if using == "":
		using = str(st.get("chain", ""))
	var out := []
	var slots: Array = lo.get("slots", [])
	for k in 4:
		var id := str(slots[k]) if k < slots.size() else ""
		if id == "":
			out.append([])
			continue
		var nade := Loadout.utility_kind(id, Data) == "grenades"
		var short := Data.display_name("grenades", id).split(" ")[0] if nade else _short_item(id)
		out.append([short, player.util_count(id), using == id,
			(nade and player.grenade_ready and player.selected_grenade == id) or player.held_item == id, id])
	return out


func _rarity(id: String) -> String:
	if id.ends_with("_legendary"):
		return "legendary"
	if id.ends_with("_epic"):
		return "rare"
	return "common"


## A picture fitted inside a rect, keeping its shape.
func _icon(tex: Texture2D, r: Rect2) -> void:
	if tex == null:
		return
	var ts := tex.get_size()
	if ts.x <= 0 or ts.y <= 0:
		return
	var s := minf(r.size.x / ts.x, r.size.y / ts.y)
	var ds := ts * s
	draw_texture_rect(tex, Rect2(r.position + (r.size - ds) * 0.5, ds), false)


func _short_item(id: String) -> String:
	var n := Data.display_name("items", id)
	if id.ends_with("_legendary"):
		return n.split(" ")[0] + "+"
	if id.ends_with("_epic"):
		return n.split(" ")[0] + "*"
	return n.split(" ")[0]


func _item_progress() -> float:
	var st: Dictionary = combat.items_of(player.peer_id) if combat else {}
	if str(st.get("active", "")) == "":
		return 1.0 if str(st.get("chain", "")) != "" else 0.0
	return clampf(1.0 - float(st.left) / maxf(0.01, float(st.total)), 0.0, 1.0)


## Using an item: name + thin progress bar under the reticle. Also "why not" messages.
func _draw_item_use(vp: Vector2, k: float) -> void:
	if player == null or combat == null:
		return
	var c := Vector2(vp.x * 0.5, vp.y * 0.62)
	var st: Dictionary = combat.items_of(player.peer_id)
	var id := str(st.get("active", ""))
	if id != "":
		var w := 180.0 * k
		var left := float(st.left)
		_text(Vector2(c.x - w, c.y - 8 * k), "%s  %.1f" % [Data.display_name("items", id), left], int(15 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, w * 2)
		draw_rect(Rect2(c.x - w * 0.5, c.y, w, 5 * k), Color(0, 0, 0, 0.5))
		draw_rect(Rect2(c.x - w * 0.5, c.y, w * _item_progress(), 5 * k), LIME)
	if _toast_t > 0.0:
		_text(Vector2(c.x - 200 * k, c.y + 34 * k), _toast, int(15 * k), Color(1, 0.85, 0.4, clampf(_toast_t * 2.0, 0, 1)), HORIZONTAL_ALIGNMENT_CENTER, 400 * k)


## "E  Get in" near a car's driver door; the hold-E ring while getting out.
func _draw_car_ui(vp: Vector2, k: float) -> void:
	if player == null or player.dead:
		return
	var key := Settings.binding_label(str(Settings.binds.get("interact", "key:%d" % KEY_E)))
	if player.car == null and not player.knocked:
		var c: Car = player.nearest_enterable_car()
		if c:
			var y := vp.y * 0.70
			var t := "%s   Get in" % key
			_text(Vector2(vp.x * 0.5 - 200 * k, y), c.display_name().to_upper(), int(14 * k), Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_CENTER, 400 * k)
			_text(Vector2(vp.x * 0.5 - 200 * k, y + 24 * k), t, int(17 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 400 * k)
	elif player.car and player.exit_hold > 0.0:
		var c2 := vp * 0.5 + Vector2(0, vp.y * 0.12)
		var r := 22.0 * k
		draw_arc(c2, r, 0, TAU, 48, Color(0, 0, 0, 0.45), 5.0 * k)
		draw_arc(c2, r, -PI * 0.5, -PI * 0.5 + TAU * player.exit_hold, 48, LIME, 5.0 * k)
		_text(Vector2(c2.x - 100 * k, c2.y + r + 22 * k), "Get out", int(14 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 200 * k)


func _draw_reticle(vp: Vector2) -> void:
	if player == null or player.cam == null or player.dead:
		return
	var c := vp * 0.5
	var w := maxf(2.0, 2.0 * vp.y / 720.0)
	var col := Color(1, 1, 1, 0.95)
	var shadow := Color(0, 0, 0, 0.5)
	draw_circle(c + Vector2(0.5, 0.5), w * 0.9, shadow)
	draw_circle(c, w * 0.75, col)
	if player.holding == "weapon" and not player.in_vehicle:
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


# ---------------------------------------------------------------- sound indicators

## One icon per sound you can hear, on a ring around the crosshair: top = ahead,
## right = to your right, bottom = behind. Louder/closer = more solid. Your own
## footsteps and your own car's engine are left out.
func _draw_sound_cues(vp: Vector2) -> void:
	if sounds == null or player == null or player.cam == null or player.dead:
		return
	var cfg: Dictionary = Data.tables.get("sounds", {}).get("indicator", {})
	var ignore := ["player:%d" % player.peer_id]
	if player.car:
		ignore.append(player.car.sound_key())
	var ear := player.global_position + Vector3(0, 1.5, 0)
	var yaw: float = player.cam.yaw + player.cam.recoil.x
	var c := vp * 0.5
	var r := vp.y * float(cfg.get("ring_radius_frac", 0.28))
	var icon := float(cfg.get("icon_px", 26)) * vp.y / 1080.0
	var half_arc := deg_to_rad(float(cfg.get("arc_deg", 16))) * 0.5
	var min_a := float(cfg.get("min_alpha", 0.3))
	var fade_s := maxf(0.01, float(cfg.get("fade_s", 0.3)))
	for h: Dictionary in sounds.heard(ear, ignore, player.peer_id):
		var a := SoundCues.screen_angle(yaw, ear, h.pos)
		var alpha := lerpf(min_a, 1.0, float(h.strength)) * clampf(float(h.left) / fade_s, 0.0, 1.0)
		var col := Color(1, 1, 1, alpha)
		var shadow := Color(0, 0, 0, alpha * 0.45)
		var dir := Vector2(sin(a), -cos(a))
		draw_arc(c, r, a - half_arc - PI * 0.5, a + half_arc - PI * 0.5, 12, shadow, 4.0 * vp.y / 1080.0, true)
		draw_arc(c, r, a - half_arc - PI * 0.5, a + half_arc - PI * 0.5, 12, col, 2.0 * vp.y / 1080.0, true)
		var at := c + dir * (r - icon * 0.95)
		var kind_icon := str(sounds.kind_info(str(h.kind)).get("icon", ""))
		_sound_icon(kind_icon, at + Vector2(1, 1), icon, shadow)
		_sound_icon(kind_icon, at, icon, col)


func _sound_icon(kind: String, at: Vector2, size: float, col: Color) -> void:
	match kind:
		"footsteps":
			# Two shoe prints, one a step ahead of the other.
			for f in [[-0.2, 0.12, -0.12], [0.2, -0.14, 0.12]]:
				var p := at + Vector2(f[0], f[1]) * size
				var rot := float(f[2])
				_ellipse(p + Vector2(0, -0.08).rotated(rot) * size, Vector2(0.13, 0.22) * size, rot, col)
				_ellipse(p + Vector2(0, 0.2).rotated(rot) * size, Vector2(0.1, 0.1) * size, rot, col)
		"car":
			# A car seen from the front: roof/windshield outline over a body with wheels.
			var s := size
			var cabin := PackedVector2Array([at + Vector2(-0.28, -0.05) * s, at + Vector2(-0.2, -0.32) * s,
				at + Vector2(0.2, -0.32) * s, at + Vector2(0.28, -0.05) * s])
			draw_polyline(cabin, col, maxf(1.5, s * 0.07), true)
			draw_rect(Rect2(at + Vector2(-0.45, -0.07) * s, Vector2(0.9, 0.27) * s), col)
			draw_rect(Rect2(at + Vector2(-0.4, 0.2) * s, Vector2(0.16, 0.14) * s), col)
			draw_rect(Rect2(at + Vector2(0.24, 0.2) * s, Vector2(0.16, 0.14) * s), col)
		"tyres":
			# A tyre with skid lines trailing off it.
			var w := maxf(1.5, size * 0.07)
			draw_arc(at + Vector2(0.12, 0) * size, size * 0.24, 0, TAU, 20, col, w * 1.3, true)
			draw_circle(at + Vector2(0.12, 0) * size, size * 0.08, col)
			for y: float in [-0.14, 0.0, 0.14]:
				draw_line(at + Vector2(-0.46, y) * size, at + Vector2(-0.18, y) * size, col, w, true)
		"crash":
			# A starburst with a jagged crack through it.
			_burst(at, size * 0.42, size * 0.2, 8, col)
			draw_circle(at, size * 0.12, Color(0, 0, 0, col.a * 0.6))
		"gunshot":
			# A bullet with a muzzle burst behind it.
			var s := size
			draw_rect(Rect2(at + Vector2(-0.08, -0.06) * s, Vector2(0.3, 0.12) * s), col)
			draw_colored_polygon(PackedVector2Array([at + Vector2(0.22, -0.06) * s, at + Vector2(0.4, 0) * s,
				at + Vector2(0.22, 0.06) * s]), col)
			_burst(at + Vector2(-0.24, 0) * s, s * 0.2, s * 0.08, 6, col)
		"grenade":
			# A small grenade: body, cap, lever and ring.
			var s := size
			_ellipse(at + Vector2(0, 0.06) * s, Vector2(0.17, 0.22) * s, 0.0, col)
			draw_rect(Rect2(at + Vector2(-0.07, -0.25) * s, Vector2(0.14, 0.1) * s), col)
			draw_line(at + Vector2(0.07, -0.22) * s, at + Vector2(0.2, 0.02) * s, col, maxf(1.5, s * 0.06), true)
			draw_arc(at + Vector2(-0.15, -0.24) * s, s * 0.07, 0, TAU, 10, col, maxf(1.2, s * 0.045), true)
		"explosion":
			_burst(at, size * 0.48, size * 0.24, 10, col)
		_:
			draw_circle(at, size * 0.2, col)


## A spiky star: `points` spikes between radius r_in and r_out.
func _burst(at: Vector2, r_out: float, r_in: float, points: int, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in points * 2:
		var t := TAU * i / float(points * 2) - PI * 0.5
		var r := r_out if i % 2 == 0 else r_in
		pts.append(at + Vector2(cos(t), sin(t)) * r)
	draw_colored_polygon(pts, col)


func _ellipse(center: Vector2, radii: Vector2, rot: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 12:
		var t := TAU * i / 12.0
		pts.append(center + Vector2(cos(t) * radii.x, sin(t) * radii.y).rotated(rot))
	draw_colored_polygon(pts, col)
