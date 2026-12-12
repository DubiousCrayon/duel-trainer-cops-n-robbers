class_name HitTest
extends RefCounted
## Bullet-vs-player hit volumes, done with math (not physics bodies) so the host
## can test against past positions for lag compensation.
## A player is a vertical cylinder (body) plus a sphere (head).

const BODY_RADIUS := 0.32
const HEAD_RADIUS := 0.17


## Returns {} for a miss, or {"point": Vector3, "t": 0..1 along the segment, "head": bool}.
static func segment_vs_player(from: Vector3, to: Vector3, feet: Vector3, height: float) -> Dictionary:
	var best := {}
	var seg_len := from.distance_to(to)
	if seg_len < 0.0001:
		return best
	var head_c := feet + Vector3(0, height - HEAD_RADIUS, 0)
	var head := Geometry3D.segment_intersects_sphere(from, to, head_c, HEAD_RADIUS)
	if head.size() > 0:
		best = {"point": head[0], "t": from.distance_to(head[0]) / seg_len, "head": true}

	var body_bottom := 0.05
	var body_top := height - HEAD_RADIUS * 2.0 + 0.04
	var body_h := body_top - body_bottom
	var center := feet + Vector3(0, body_bottom + body_h * 0.5, 0)
	# Geometry3D's cylinder is centred on the origin along Z: map world Y -> local Z.
	var a := _to_local(from - center)
	var b := _to_local(to - center)
	var body := Geometry3D.segment_intersects_cylinder(a, b, body_h, BODY_RADIUS)
	if body.size() > 0:
		var p := center + _to_world(body[0])
		var t := from.distance_to(p) / seg_len
		if best.is_empty() or t < float(best.t):
			best = {"point": p, "t": t, "head": false}
	return best


static func _to_local(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, v.y)


static func _to_world(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, v.y)
