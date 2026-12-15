class_name CarShape
extends RefCounted
## A car body as simple boxes, in the car's own space (-Z is the front, left-hand drive).
## Every car has its own size and window layout (PROFILES); CarShape.of(vehicle_id) gives
## the shape for one. The constants below are the rental (Fukurou Spark), a small 3-door
## hatchback, and the static functions use it.
##
## Bullets: everything solid stops them (lower body and doors up to the window line, roof,
## pillars, wheels). The windscreen, side windows and rear glass are open: you can shoot
## through them, and they never break. Under the car is open too. A van has no rear glass
## and a solid cargo box; a pickup's bed has a hard cover level with the window line.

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
## The steering wheel sits at this offset from the seat in every car.
const WHEEL_FROM_SEAT := STEERING_WHEEL - SEAT

## Per car: style, size (m) and where the glass is. Missing keys use the rental's.
## style: hatch, sedan, van, pickup, muscle, super. L/W/H: length, width, height.
## ws: windscreen base z; rf/rb: roof front/back z; rg: rear glass base z (none for a van).
## b: door (B) pillar front z; c: rear (C) pillar front z (no rear side window if c - b < 0.25).
## hood/tail: body top at the nose and tail. seat: driver origin. wr/wz: wheel radius, axle z.
const PROFILES := {
	"fukurou_spark": {"style": "hatch"},
	"royal_e": {"style": "hatch"},
	"fukurou_tensa": {"style": "sedan", "L": 4.4, "W": 1.76, "H": 1.44, "belt": 0.9, "roof": 1.35, "clr": 0.28,
		"ws": -0.74, "rf": -0.06, "rb": 1.12, "rg": 1.62, "b": 0.42, "c": 0.95,
		"hood": 0.8, "tail": 0.93, "seat": Vector3(-0.38, 0.35, 0.2), "wr": 0.31, "wz": 1.38},
	"royal_j": {"style": "sedan", "L": 4.8, "W": 1.86, "H": 1.48, "belt": 0.93, "roof": 1.38, "clr": 0.3,
		"ws": -0.86, "rf": -0.16, "rb": 1.28, "rg": 1.82, "b": 0.45, "c": 1.06,
		"hood": 0.84, "tail": 0.96, "seat": Vector3(-0.42, 0.36, 0.12), "wr": 0.33, "wz": 1.5},
	"longhorn_van": {"style": "van", "L": 4.9, "W": 1.95, "H": 2.14, "belt": 1.12, "roof": 1.98, "clr": 0.34,
		"ws": -1.92, "rf": -1.36, "rb": 2.45, "rg": 2.45, "b": -0.56, "c": -0.43,
		"hood": 1.0, "tail": 1.12, "seat": Vector3(-0.48, 0.66, -0.88), "wr": 0.35, "wz": 1.62,
		"rear_glass": false},
	"longhorn_titan": {"style": "pickup", "L": 5.3, "W": 1.98, "H": 1.86, "belt": 1.18, "roof": 1.76, "clr": 0.45,
		"ws": -0.82, "rf": -0.34, "rb": 0.9, "rg": 0.95, "b": 0.14, "c": 0.74,
		"hood": 1.12, "tail": 1.18, "seat": Vector3(-0.48, 0.76, 0.1), "wr": 0.42, "wz": 1.78},
	"longhorn_wild": {"style": "muscle", "L": 4.75, "W": 1.9, "H": 1.3, "belt": 0.86, "roof": 1.24, "clr": 0.26,
		"ws": -0.52, "rf": 0.12, "rb": 0.95, "rg": 1.78, "b": 0.78, "c": 0.9,
		"hood": 0.84, "tail": 0.9, "seat": Vector3(-0.42, 0.3, 0.45), "wr": 0.34, "wz": 1.46},
	"buletti_soltempra": {"style": "super", "L": 4.5, "W": 1.98, "H": 1.14, "belt": 0.76, "roof": 1.1, "clr": 0.16,
		"ws": -1.02, "rf": -0.14, "rb": 0.55, "rg": 1.5, "b": 0.44, "c": 0.56,
		"hood": 0.6, "tail": 0.86, "seat": Vector3(-0.44, 0.16, 0.08), "wr": 0.34, "wz": 1.38},
}

static var _cache := {}

var id := "fukurou_spark"
var style := "hatch"
var length := LENGTH
var width := WIDTH
var height := HEIGHT
var belt := BELT
var roof_y := ROOF_Y
var clearance := CLEARANCE
var windshield_base_z := WINDSHIELD_BASE_Z
var roof_front_z := ROOF_FRONT_Z
var roof_back_z := ROOF_BACK_Z
var rear_glass_base_z := REAR_GLASS_BASE_Z
var rear_glass := true
var b_pillar_z := 0.50
var c_pillar_z := 1.25
var hood_y := 0.85
var tail_y := 0.9
var wheel_r := 0.3
var wheel_z := 1.3
var seat := SEAT
var steering_wheel := STEERING_WHEEL
var door := DOOR


## The shape of one car (cached). Unknown ids get the rental's.
static func of(vehicle_id: String) -> CarShape:
	if _cache.has(vehicle_id):
		return _cache[vehicle_id]
	var s := CarShape.new()
	var p: Dictionary = PROFILES.get(vehicle_id, {})
	s.id = vehicle_id
	s.style = str(p.get("style", "hatch"))
	s.length = float(p.get("L", LENGTH))
	s.width = float(p.get("W", WIDTH))
	s.height = float(p.get("H", HEIGHT))
	s.belt = float(p.get("belt", BELT))
	s.roof_y = float(p.get("roof", ROOF_Y))
	s.clearance = float(p.get("clr", CLEARANCE))
	s.windshield_base_z = float(p.get("ws", WINDSHIELD_BASE_Z))
	s.roof_front_z = float(p.get("rf", ROOF_FRONT_Z))
	s.roof_back_z = float(p.get("rb", ROOF_BACK_Z))
	s.rear_glass_base_z = float(p.get("rg", REAR_GLASS_BASE_Z))
	s.rear_glass = bool(p.get("rear_glass", true))
	s.b_pillar_z = float(p.get("b", 0.5))
	s.c_pillar_z = float(p.get("c", 1.25))
	s.hood_y = float(p.get("hood", 0.85))
	s.tail_y = float(p.get("tail", 0.9))
	s.wheel_r = float(p.get("wr", 0.3))
	s.wheel_z = float(p.get("wz", 1.3))
	s.seat = p.get("seat", SEAT)
	s.steering_wheel = s.seat + WHEEL_FROM_SEAT
	# The driver's door: a step out from the left side, level with the seat.
	s.door = Vector3(-(s.width * 0.5 + 0.44), 0.0, s.seat.z - 0.05)
	_cache[vehicle_id] = s
	return s


static func spark() -> CarShape:
	return of("fukurou_spark")


func size() -> Vector3:
	return Vector3(width, height, length)


## Is there a rear side window behind the door pillar?
func has_rear_side_window() -> bool:
	return c_pillar_z - (b_pillar_z + 0.13) > 0.12


## [AABB, part] pairs: the bullet-proof parts.
func body_solids() -> Array:
	var hw := width * 0.5
	var out := []
	# Body and doors up to the window line (bumpers, hood, sills, door panels, boot, bed cover).
	out.append([AABB(Vector3(-hw, clearance, -length * 0.5), Vector3(width, belt - clearance, length)), "body"])
	# Roof
	out.append([AABB(Vector3(-hw + 0.06, roof_y, roof_front_z), Vector3(width - 0.12, height - roof_y, roof_back_z - roof_front_z)), "roof"])
	var rear_end := rear_glass_base_z if rear_glass else length * 0.5
	for s in [-1.0, 1.0]:
		var x0 := hw - 0.14 if s > 0 else -hw
		# A-pillars along the sloped windscreen edges (3 steps)
		for k in 3:
			var f0 := float(k) / 3.0
			var f1 := float(k + 1) / 3.0
			var y0 := lerpf(belt, roof_y, f0)
			var y1 := lerpf(belt, roof_y, f1)
			var z0 := lerpf(windshield_base_z, roof_front_z, f0)
			var z1 := lerpf(windshield_base_z, roof_front_z, f1)
			out.append([AABB(Vector3(x0, y0, z0 - 0.06), Vector3(0.14, y1 - y0, z1 - z0 + 0.12)), "pillar"])
		# B-pillar behind the door window
		out.append([AABB(Vector3(x0, belt, b_pillar_z), Vector3(0.14, roof_y - belt, 0.13)), "pillar"])
		# C-pillar (or the van's cargo sides) back to the rear glass
		out.append([AABB(Vector3(x0, belt, c_pillar_z), Vector3(0.14, roof_y - belt, rear_end - c_pillar_z - 0.05)), "pillar"])
		# Wheels
		for z in [-wheel_z, wheel_z]:
			var wx := hw - 0.24 if s > 0 else -hw + 0.02
			out.append([AABB(Vector3(wx, 0.0, z - wheel_r - 0.01), Vector3(0.22, wheel_r * 2.0 + 0.02, wheel_r * 2.0 + 0.02)), "wheel"])
	if not rear_glass:
		# Van: solid back doors.
		out.append([AABB(Vector3(-hw, belt, length * 0.5 - 0.12), Vector3(width, roof_y - belt, 0.12)), "body"])
	return out


## Window panes for drawing only: [center, size, rotation_x].
func panes() -> Array:
	var hw := width * 0.5
	var wd := Vector2(windshield_base_z, belt).distance_to(Vector2(roof_front_z, roof_y))
	var wang := atan2(roof_y - belt, roof_front_z - windshield_base_z)
	var mid_y := (belt + roof_y) * 0.5
	var out := [
		[Vector3(0, mid_y, (windshield_base_z + roof_front_z) * 0.5), Vector3(width - 0.3, 0.015, wd), wang],
	]
	if rear_glass:
		var rd := Vector2(rear_glass_base_z, belt).distance_to(Vector2(roof_back_z, roof_y))
		var rang := atan2(roof_y - belt, roof_back_z - rear_glass_base_z)
		out.append([Vector3(0, mid_y, (rear_glass_base_z + roof_back_z) * 0.5), Vector3(width - 0.3, 0.015, rd), rang])
	var f0 := lerpf(windshield_base_z, roof_front_z, 0.55)
	for s in [-1.0, 1.0]:
		out.append([Vector3(s * (hw - 0.05), mid_y, (f0 + b_pillar_z) * 0.5), Vector3(0.015, roof_y - belt, b_pillar_z - f0), 0.0])
		if has_rear_side_window():
			var r0 := b_pillar_z + 0.13
			out.append([Vector3(s * (hw - 0.05), mid_y, (r0 + c_pillar_z) * 0.5), Vector3(0.015, roof_y - belt, c_pillar_z - r0), 0.0])
	return out


## Nearest solid part a segment (car space) hits: {} or {"point", "t", "part"}.
func hit_local(a: Vector3, b: Vector3) -> Dictionary:
	var best := {}
	var seg := a.distance_to(b)
	if seg < 0.0001:
		return best
	for s in body_solids():
		var box: AABB = s[0]
		var hit = box.intersects_segment(a, b)
		if hit == null:
			continue
		var t := a.distance_to(hit) / seg
		if best.is_empty() or t < float(best.t):
			best = {"point": hit, "t": t, "part": s[1]}
	return best


# The rental's shape, for callers that don't have a car.
static func solids() -> Array:
	return spark().body_solids()


static func windows() -> Array:
	return spark().panes()


static func bullet_hit_local(a: Vector3, b: Vector3) -> Dictionary:
	return spark().hit_local(a, b)
