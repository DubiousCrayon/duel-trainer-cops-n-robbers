extends WorldKit
## Grey-box test yard for checking movement and camera feel.
## The floor is a 1 m checker, with a brighter line every 5 m, so you can judge speeds by eye.
## Pick it in the lobby as "Training yard"; the real duel map is the gas station.

func _ready() -> void:
	_environment()
	_floor(160.0)
	var wall := Color(0.55, 0.55, 0.6)
	var cover := Color(0.62, 0.5, 0.38)
	# Arena boundary
	for s in [[Vector3(0, 2, -80), Vector3(160, 4, 1)], [Vector3(0, 2, 80), Vector3(160, 4, 1)],
			[Vector3(-80, 2, 0), Vector3(1, 4, 160)], [Vector3(80, 2, 0), Vector3(1, 4, 160)]]:
		_box(s[0], s[1], wall)
	# Cover pieces at different heights: crouch cover (1.0 m), standing cover (1.6 m), wall (3 m)
	for x in [-12, -4, 4, 12]:
		_box(Vector3(x, 0.5, -6), Vector3(2, 1.0, 0.5), cover)
		_box(Vector3(x, 0.8, 6), Vector3(1.2, 1.6, 1.2), cover)
	_box(Vector3(0, 1.5, -18), Vector3(10, 3, 0.5), wall)
	_box(Vector3(0, 1.5, 18), Vector3(10, 3, 0.5), wall)
	# Car-sized blocks (4.5 x 1.8 x 1.5) to practise fighting around cars
	for p in [Vector3(-20, 0.75, 0), Vector3(20, 0.75, 0), Vector3(0, 0.75, -30), Vector3(0, 0.75, 30)]:
		_box(p, Vector3(4.5, 1.5, 1.8), Color(0.3, 0.45, 0.7))
	# Building shell with a doorway (3 m wide) and a back door
	var bx := Vector3(-40, 0, -40)
	_box(bx + Vector3(0, 1.75, -6), Vector3(14, 3.5, 0.4), wall)
	_box(bx + Vector3(-7, 1.75, 0), Vector3(0.4, 3.5, 12), wall)
	_box(bx + Vector3(7, 1.75, 0), Vector3(0.4, 3.5, 12), wall)
	_box(bx + Vector3(-4.25, 1.75, 6), Vector3(5.5, 3.5, 0.4), wall)
	_box(bx + Vector3(4.25, 1.75, 6), Vector3(5.5, 3.5, 0.4), wall)
	_box(bx + Vector3(0, 3.6, 0), Vector3(14.4, 0.2, 12.4), wall)
	# Jump test: steps of 0.3, 0.5, 0.7 m
	for i in 3:
		_box(Vector3(40 + i * 3, 0.15 + i * 0.1, -40), Vector3(2, 0.3 + i * 0.2, 2), cover)
	# Light poles (thin, unmovable)
	for p in [Vector3(-30, 0, 20), Vector3(30, 0, -20), Vector3(35, 0, 35)]:
		_box(p + Vector3(0, 3, 0), Vector3(0.25, 6, 0.25), Color(0.25, 0.25, 0.25))

	spawns = [
		Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.1, -50)),   # faces +Z
		Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 50)),          # faces -Z
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-55, 0.1, 0)),
		Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(55, 0.1, 0)),
	]
