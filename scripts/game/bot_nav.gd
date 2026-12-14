class_name BotNav
extends Node3D
## Where the AI can walk: a navigation mesh baked once, when a match with the AI
## starts, from the map's solid geometry (walls, hedges, the shop, props). Cars move,
## so they're left out; the AI steers round them itself. Bushes have no collision,
## so the AI can walk into them like you can.

const AGENT_RADIUS := 0.5

var map: RID
var region: NavigationRegion3D
var baked := false


func bake(world: Node3D) -> void:
	var nm := NavigationMesh.new()
	nm.agent_radius = AGENT_RADIUS
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.25
	nm.agent_max_slope = 40.0
	# Must match the navigation map's cells (project defaults: 0.25 m).
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.region_min_size = 4.0
	var src := NavigationMeshSourceGeometryData3D.new()
	var t0 := Time.get_ticks_msec()
	NavigationServer3D.parse_source_geometry_data(nm, src, world)
	# The floor: two triangles (the real ground is an endless plane).
	var h := float(world.get("nav_floor_size")) * 0.5
	src.add_faces(PackedVector3Array([Vector3(-h, 0, -h), Vector3(h, 0, -h), Vector3(h, 0, h),
		Vector3(-h, 0, -h), Vector3(h, 0, h), Vector3(-h, 0, h)]), Transform3D.IDENTITY)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	region = NavigationRegion3D.new()
	region.navigation_mesh = nm
	add_child(region)
	map = get_world_3d().navigation_map
	baked = nm.get_polygon_count() > 0
	print("BotNav: baked %d polygons in %d ms" % [nm.get_polygon_count(), Time.get_ticks_msec() - t0])


## Waypoints from a to b (empty until the map has synced, a frame after baking).
func path(a: Vector3, b: Vector3) -> PackedVector3Array:
	if not baked:
		return PackedVector3Array()
	return NavigationServer3D.map_get_path(map, a, b, true)


## Nearest walkable point.
func closest(p: Vector3) -> Vector3:
	if not baked:
		return p
	return NavigationServer3D.map_get_closest_point(map, p)


## A random walkable spot on the ground (not on a roof the AI can't reach).
func random_point() -> Vector3:
	if not baked:
		return Vector3.ZERO
	var p := Vector3.ZERO
	for i in 12:
		p = NavigationServer3D.map_get_random_point(map, 1, false)
		if p.y < 0.6:
			return p
	return Vector3(p.x, 0, p.z)


## Length of the walking route (falls back to the straight line).
static func path_length(pts: PackedVector3Array) -> float:
	var d := 0.0
	for i in range(1, pts.size()):
		d += pts[i - 1].distance_to(pts[i])
	return d
