class_name BotSearch
extends RefCounted
## Where you might be when the AI can't see you: an "occupancy map" (Damián Isla's
## technique, used for search in games like The Last of Us). The walkable ground is a
## grid of 2.5 m cells, each with a chance that you're there:
## - Lost sight of you: all the chance sits where you were last seen (and a bit where
##   you were heading).
## - Every tick the chance spreads to neighbouring cells (you could have walked there).
## - Cells it can see right now (clear line, not behind a bush or smoke) are emptied,
##   because you're not there, and the rest is scaled back up.
## - A footstep or gunshot it hears adds a fuzzy blob around the sound (not the exact
##   spot: further sounds are fuzzier).
## It searches toward the likeliest cell, weighed against how far that is.
## It never looks at where you really are: only what its eyes and ears gave it.

const CELL := 2.5
const SPREAD_HZ := 4.0
const SPREAD := 0.55               # share of a cell's chance that moves to its neighbours per step
const RAYS_PER_TICK := 40

var brain: BotBrain
var pos := PackedVector3Array()
var p := PackedFloat32Array()
var nbr: Array[PackedInt32Array] = []
var built := false
var _spread_t := 0.0
var _scan_i := 0


func _init(b: BotBrain) -> void:
	brain = b


func build() -> void:
	built = true
	var nav: BotNav = brain.arena.nav
	if nav == null or not nav.baked:
		return
	var half := float(brain.arena.world.get("nav_floor_size")) * 0.5
	var n := int(floor(half * 2.0 / CELL))
	var index := {}
	var space := brain.player.get_world_3d().direct_space_state
	for gx in n:
		for gz in n:
			var c := Vector3(-half + (gx + 0.5) * CELL, 0.0, -half + (gz + 0.5) * CELL)
			var s := nav.closest(c)
			if s.y > 0.6 or Vector2(s.x - c.x, s.z - c.z).length() > CELL * 0.6:
				continue
			index[Vector2i(gx, gz)] = pos.size()
			pos.append(s)
	p.resize(pos.size())
	p.fill(0.0)
	for key: Vector2i in index:
		var i: int = index[key]
		var list := PackedInt32Array()
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var j: int = index.get(key + d, -1)
			if j < 0:
				continue
			# No walking through walls.
			var a := pos[i] + Vector3(0, 0.6, 0)
			var b := pos[j] + Vector3(0, 0.6, 0)
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1)).is_empty():
				list.append(j)
		nbr.append(list)


func ready() -> bool:
	if not built:
		build()
	return not pos.is_empty()


func nearest(at: Vector3) -> int:
	var best := -1
	var bd := INF
	for i in pos.size():
		var d := Vector2(pos[i].x - at.x, pos[i].z - at.z).length_squared()
		if d < bd:
			bd = d
			best = i
	return best


## Saw you just now: all the chance where you were, some where you were heading.
func seen_at(at: Vector3, vel: Vector3) -> void:
	if not ready():
		return
	p.fill(0.0)
	_add_blob(at, 2.0, 0.7)
	_add_blob(at + Vector3(vel.x, 0, vel.z) * 1.2, 3.0, 0.3)
	_normalise()


## Heard a sound near at: mix in a fuzzy blob. weight 0..1: how much to trust it.
func heard_at(at: Vector3, sigma: float, weight: float) -> void:
	if not ready():
		return
	for i in p.size():
		p[i] *= (1.0 - weight)
	_add_blob(at, sigma, weight)
	_normalise()


func _add_blob(at: Vector3, sigma: float, mass: float) -> void:
	var tmp := PackedFloat32Array()
	tmp.resize(p.size())
	var total := 0.0
	var s2 := 2.0 * sigma * sigma
	for i in pos.size():
		var d := Vector2(pos[i].x - at.x, pos[i].z - at.z).length_squared()
		if d < s2 * 9.0:
			tmp[i] = exp(-d / s2)
			total += tmp[i]
	if total <= 0.0:
		var k := nearest(at)
		if k >= 0:
			p[k] += mass
		return
	for i in p.size():
		p[i] += tmp[i] / total * mass


func _normalise() -> void:
	var total := 0.0
	for v in p:
		total += v
	if total <= 0.000001:
		# Searched everywhere it thought you were: you could be anywhere again.
		p.fill(1.0 / maxf(1.0, float(p.size())))
		return
	for i in p.size():
		p[i] /= total


## Call every physics frame while it can't see you. eye: its eye; fwd: where it looks.
func tick(delta: float, eye: Vector3, fwd: Vector3) -> void:
	if not ready():
		return
	_spread_t -= delta
	if _spread_t <= 0.0:
		_spread_t += 1.0 / SPREAD_HZ
		var out := p.duplicate()
		for i in p.size():
			var list := nbr[i]
			if list.is_empty():
				continue
			var share := p[i] * SPREAD / float(list.size())
			out[i] -= p[i] * SPREAD
			for j in list:
				out[j] += share
		p = out
	# Empty the cells it can see (a few rays a frame, round robin).
	var space := brain.player.get_world_3d().direct_space_state
	var cleared := false
	var checked := 0
	var tries := 0
	while checked < RAYS_PER_TICK and tries < p.size():
		tries += 1
		_scan_i = (_scan_i + 1) % p.size()
		var i := _scan_i
		if p[i] < 0.00005:
			continue
		var target := pos[i] + Vector3(0, 1.0, 0)
		var to := target - eye
		var dist := to.length()
		if dist > 70.0:
			continue
		var flat := Vector3(to.x, 0, to.z).normalized()
		if dist > brain.cfg_f("feel_m", 8.0) and fwd.dot(flat) < cos(deg_to_rad(brain.cfg_f("view_deg", 280.0) * 0.5)):
			continue
		checked += 1
		if brain.clear_view(eye, target, space):
			p[i] = 0.0
			cleared = true
	if cleared:
		_normalise()


## Likeliest spot, weighed by distance from here: [position, chance].
func best_spot(from: Vector3) -> Array:
	if not ready():
		return [Vector3.INF, 0.0]
	var best := -1
	var bs := -1.0
	for i in p.size():
		if p[i] < 0.0005:
			continue
		var d := from.distance_to(pos[i])
		var s := p[i] / (1.0 + d / 25.0)
		if s > bs:
			bs = s
			best = i
	if best < 0:
		return [Vector3.INF, 0.0]
	return [pos[best], p[best]]


## Looked there (walked up to it, or can't reach it): empty it.
func clear_around(at: Vector3, radius: float) -> void:
	if not ready():
		return
	for i in pos.size():
		if Vector2(pos[i].x - at.x, pos[i].z - at.z).length() < radius:
			p[i] = 0.0
	_normalise()


func chance_near(at: Vector3, radius: float) -> float:
	var total := 0.0
	for i in pos.size():
		if pos[i].distance_to(at) < radius:
			total += p[i]
	return total
