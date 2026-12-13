class_name CarShape
extends RefCounted
## The car body as simple boxes, in the car's own space (-Z is the front, left-hand drive).
## Modelled on the rental, a small 3-door hatchback.
##
## Bullets: everything solid stops them (lower body and doors up to the window line, roof,
## pillars, wheels). The windscreen, side windows and rear hatch glass are open: you can
## shoot through them, and they never break. Under the car is open too.

const LENGTH := 4.0
const WIDTH := 1.72
const HEIGHT := 1.42
const BELT := 0.88            # bottom of the windows
const ROOF_Y := 1.32          # top of the windows
const CLEARANCE := 0.30       # open gap under the body (wheels excepted)
const WINDSHIELD_BASE_Z := -0.80
const ROOF_FRONT_Z := -0.15
const ROOF_BACK_Z := 1.65
const REAR_GLASS_BASE_Z := 1.95
const SEAT := Vector3(-0.38, 0.35, 0.15)    # driver's origin when seated (under the head)
const STEERING_WHEEL := Vector3(-0.38, 0.98, -0.27)   # centre of the steering wheel
const STEERING_RADIUS := 0.18
const STEERING_TILT := deg_to_rad(25.0)    # top of the wheel leans back toward the driver
const DOOR := Vector3(-1.3, 0.0, 0.1)       # stand here to get in; land here getting out


## [AABB, part] pairs: the bullet-proof parts.
static func solids() -> Array:
	var hw := WIDTH * 0.5
	var out := []
	# Body and doors up to the window line (bumpers, hood, sills, door panels, hatch).
	out.append([AABB(Vector3(-hw, CLEARANCE, -LENGTH * 0.5), Vector3(WIDTH, BELT - CLEARANCE, LENGTH)), "body"])
	# Roof
	out.append([AABB(Vector3(-hw + 0.06, ROOF_Y, ROOF_FRONT_Z), Vector3(WIDTH - 0.12, HEIGHT - ROOF_Y, ROOF_BACK_Z - ROOF_FRONT_Z)), "roof"])
	for s in [-1.0, 1.0]:
		var x0 := hw - 0.14 if s > 0 else -hw
		# A-pillars along the sloped windscreen edges (3 steps)
		for k in 3:
			var f0 := float(k) / 3.0
			var f1 := float(k + 1) / 3.0
			var y0 := lerpf(BELT, ROOF_Y, f0)
			var y1 := lerpf(BELT, ROOF_Y, f1)
			var z0 := lerpf(WINDSHIELD_BASE_Z, ROOF_FRONT_Z, f0)
			var z1 := lerpf(WINDSHIELD_BASE_Z, ROOF_FRONT_Z, f1)
			out.append([AABB(Vector3(x0, y0, z0 - 0.06), Vector3(0.14, y1 - y0, z1 - z0 + 0.12)), "pillar"])
		# B-pillar behind the door window
		out.append([AABB(Vector3(x0, BELT, 0.50), Vector3(0.14, ROOF_Y - BELT, 0.13)), "pillar"])
		# Thick C-pillar behind the small rear side window
		out.append([AABB(Vector3(x0, BELT, 1.25), Vector3(0.14, ROOF_Y - BELT, 0.65)), "pillar"])
		# Wheels
		for z in [-1.3, 1.3]:
			var wx := hw - 0.24 if s > 0 else -hw + 0.02
			out.append([AABB(Vector3(wx, 0.0, z - 0.31), Vector3(0.22, 0.62, 0.62)), "wheel"])
	return out


## Window panes for drawing only: [center, size, rotation_x].
static func windows() -> Array:
	var hw := WIDTH * 0.5
	var wd := Vector2(WINDSHIELD_BASE_Z, BELT).distance_to(Vector2(ROOF_FRONT_Z, ROOF_Y))
	var wang := atan2(ROOF_Y - BELT, ROOF_FRONT_Z - WINDSHIELD_BASE_Z)
	var rd := Vector2(REAR_GLASS_BASE_Z, BELT).distance_to(Vector2(ROOF_BACK_Z, ROOF_Y))
	var rang := atan2(ROOF_Y - BELT, ROOF_BACK_Z - REAR_GLASS_BASE_Z)
	var mid_y := (BELT + ROOF_Y) * 0.5
	var out := [
		[Vector3(0, mid_y, (WINDSHIELD_BASE_Z + ROOF_FRONT_Z) * 0.5), Vector3(WIDTH - 0.3, 0.015, wd), wang],
		[Vector3(0, mid_y, (REAR_GLASS_BASE_Z + ROOF_BACK_Z) * 0.5), Vector3(WIDTH - 0.3, 0.015, rd), rang],
	]
	for s in [-1.0, 1.0]:
		out.append([Vector3(s * (hw - 0.05), mid_y, 0.03), Vector3(0.015, ROOF_Y - BELT, 0.95), 0.0])
		out.append([Vector3(s * (hw - 0.05), mid_y, 0.94), Vector3(0.015, ROOF_Y - BELT, 0.62), 0.0])
	return out


## Nearest solid part a segment (car space) hits: {} or {"point", "t", "part"}.
static func bullet_hit_local(a: Vector3, b: Vector3) -> Dictionary:
	var best := {}
	var seg := a.distance_to(b)
	if seg < 0.0001:
		return best
	for s in solids():
		var box: AABB = s[0]
		var hit = box.intersects_segment(a, b)
		if hit == null:
			continue
		var t := a.distance_to(hit) / seg
		if best.is_empty() or t < float(best.t):
			best = {"point": hit, "t": t, "part": s[1]}
	return best
