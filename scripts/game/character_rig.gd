class_name CharacterRig
extends Node3D
## The animated person: a CC0 Quaternius base body wearing painted-on clothes and a
## cop or robber outfit (OutfitGear), driven by the CC0 Universal Animation Library.
##
## Player calls update() every frame with what the character is doing (speed, crouch,
## in the air, aiming, pitch, driving, dead, knocked down), from its own state or from
## the other player's snapshots, and play_action() for one-off moves (reload, heal,
## throw). Everything is built in code from the imported files.

const BODY := "res://assets/characters/body/Superhero_Male_FullBody.gltf"
const MASK := "res://assets/characters/body/clothing_mask.png"
const SHADER := "res://assets/characters/clothed.gdshader"
const HAIR := "res://assets/characters/hair/Hair_SimpleParted.gltf"
const LIBS := ["res://assets/characters/anims/UAL1_Standard.glb", "res://assets/characters/anims/UAL2_Standard.glb"]
const SKEL := "Armature/Skeleton3D"
const HAIR_COLOR := Color(0.22, 0.15, 0.1)

## Bones the upper-body layers (aiming, reloading) are allowed to move.
const UPPER := ["spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_l", "upperarm_l",
	"lowerarm_l", "hand_l", "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r"]
const FINGERS := ["index", "middle", "ring", "pinky", "thumb"]

## Speeds (m/s) at which each locomotion clip looks right.
const WALK_AT := 1.5
const JOG_AT := 3.4
const SPRINT_AT := 6.1
const CROUCH_AT := 1.6

## The "Driving" clip sits at chair height with the body behind the origin: in the
## hatchback the head went through the roof behind the door pillar. In the car: move
## the body forward so the head is over the origin (the seat), sink it, sit upright and
## stretch the legs toward the pedals so the head stays under the roof. The hands go on
## the steering wheel by the arm IK (see Player).
const SEAT_DROP := 0.5
const SEAT_FORWARD := 0.36
const SEAT_RECLINE := deg_to_rad(4.0)
const SEAT_KNEE := deg_to_rad(78.0)

static var _lib: AnimationLibrary

var skeleton: Skeleton3D
var hand_r: BoneAttachment3D
var shoulder_r: BoneAttachment3D
## Long guns: where each wrist should be (pistol grip, foregrip) and where each elbow
## should point, placed by Player each frame. `left_hand_weight` blends both arms
## from the clip (0) to holding the gun (1).
var left_target := Node3D.new()
var left_pole := Node3D.new()
var right_target := Node3D.new()
var right_pole := Node3D.new()
var left_hand_weight := 0.0
## World-space turn each hand should have on the gun. Bone +Y runs along the fingers
## and +Z along the thumb; +X comes out of the left palm and the back of the right hand.
var left_hand_basis := Basis.IDENTITY
var right_hand_basis := Basis.IDENTITY
var _left_ik: TwoBoneIK3D
## One-handed moves (putting a plate in): only the right arm goes to right_target.
var right_hand_weight := 0.0
var _right_ik: TwoBoneIK3D
var _seat_pose: SeatPose
var _turn_weight := 0.0     # hands turned onto the gun (long guns only)
var _seat := 0.0             # 0..1 blend into the low car-seat pose
var _left_turn: HandTurn
var _right_turn: HandTurn
var _tree: AnimationTree
var _model: Node3D
var _mat: ShaderMaterial
var _state := ""            # forces the first transition request
var _air := 0.0
var _aim := 0.0
var _hold := 0.0
var _outfit := "robber"


static func available() -> bool:
	return ResourceLoader.exists(BODY) and ResourceLoader.exists(LIBS[0])


func _init(color: Color, outfit := "robber") -> void:
	name = "Rig"
	_outfit = outfit
	_model = (load(BODY) as PackedScene).instantiate()
	_model.rotation.y = PI          # the model faces +Z; our characters face -Z
	add_child(_model)
	skeleton = _model.get_node(SKEL)
	_dress(color)
	if not OutfitGear.covers_hair(outfit):
		_add_hair()
	_dye_brows()
	OutfitGear.dress(skeleton, outfit, color)
	hand_r = BoneAttachment3D.new()
	hand_r.bone_name = "hand_r"
	skeleton.add_child(hand_r)
	shoulder_r = BoneAttachment3D.new()
	shoulder_r.bone_name = "upperarm_r"
	skeleton.add_child(shoulder_r)
	_add_seat_pose()                  # before the arm IK, so it runs first
	_add_arm_ik()
	var player := AnimationPlayer.new()
	player.name = "Anim"
	_model.add_child(player)
	player.add_animation_library("", library())
	_tree = AnimationTree.new()
	_tree.name = "Tree"
	_model.add_child(_tree)
	_tree.anim_player = _tree.get_path_to(player)
	_tree.tree_root = _build_tree()
	_tree.active = true


## All clips from both libraries, loaded once and shared by every character.
static func library() -> AnimationLibrary:
	if _lib:
		return _lib
	_lib = AnimationLibrary.new()
	for path in LIBS:
		if not ResourceLoader.exists(path):
			continue
		var s: Node = (load(path) as PackedScene).instantiate()
		var ap: AnimationPlayer = s.get_node_or_null("AnimationPlayer")
		if ap:
			var src := ap.get_animation_library(&"")
			for n in src.get_animation_list():
				if not _lib.has_animation(n):
					_lib.add_animation(n, src.get_animation(n))
		s.free()
	for n in ["Death01", "Hit_Knockback", "Pistol_Reload", "Consume", "OverhandThrow", "Jump_Start", "Jump_Land"]:
		if _lib.has_animation(n):
			_lib.get_animation(n).loop_mode = Animation.LOOP_NONE
	return _lib


## Clothes: the body's own skin texture plus a mask that says where the top, pants and
## shoes go. Colours come from the outfit (OutfitGear), which also adds the hats,
## vest, mask and backpack.
func _dress(color: Color) -> void:
	var body: MeshInstance3D = null
	for c in skeleton.get_children():
		if c is MeshInstance3D and str(c.name).begins_with("SuperHero"):
			body = c
	if body == null or not ResourceLoader.exists(MASK):
		return
	var std := body.mesh.surface_get_material(0) as StandardMaterial3D
	_mat = ShaderMaterial.new()
	_mat.shader = load(SHADER)
	if std:
		_mat.set_shader_parameter("base_tex", std.albedo_texture)
		_mat.set_shader_parameter("normal_tex", std.normal_texture)
		_mat.set_shader_parameter("rough_tex", std.roughness_texture)
	_mat.set_shader_parameter("mask_tex", load(MASK))
	set_colors(color)
	body.material_override = _mat


func set_colors(color: Color) -> void:
	if _mat == null:
		return
	var c := OutfitGear.clothes(_outfit, color)
	_mat.set_shader_parameter("top_color", c.top)
	_mat.set_shader_parameter("pants_color", c.pants)
	_mat.set_shader_parameter("shoe_color", c.shoes)


## Two-bone IK that puts the left hand on the gun. The clips are pistol poses, so for
## long guns the left arm reaches forward to the foregrip.
func _add_arm_ik() -> void:
	var names := ["LeftGrip", "LeftPole", "RightGrip", "RightPole"]
	var nodes := [left_target, left_pole, right_target, right_pole]
	for i in nodes.size():
		nodes[i].name = names[i]
		nodes[i].top_level = true
		add_child(nodes[i])
	_left_ik = TwoBoneIK3D.new()
	_left_ik.name = "ArmsIK"
	skeleton.add_child(_left_ik)
	_left_ik.setting_count = 2
	for i in 2:
		var side := "l" if i == 0 else "r"
		_left_ik.set_root_bone_name(i, "upperarm_" + side)
		_left_ik.set_middle_bone_name(i, "lowerarm_" + side)
		_left_ik.set_end_bone_name(i, "hand_" + side)
		_left_ik.set_target_node(i, _left_ik.get_path_to(nodes[i * 2]))
		_left_ik.set_pole_node(i, _left_ik.get_path_to(nodes[i * 2 + 1]))
	_left_ik.influence = 0.0
	_left_ik.active = false
	_right_ik = TwoBoneIK3D.new()
	_right_ik.name = "RightArmIK"
	skeleton.add_child(_right_ik)
	_right_ik.setting_count = 1
	_right_ik.set_root_bone_name(0, "upperarm_r")
	_right_ik.set_middle_bone_name(0, "lowerarm_r")
	_right_ik.set_end_bone_name(0, "hand_r")
	_right_ik.set_target_node(0, _right_ik.get_path_to(right_target))
	_right_ik.set_pole_node(0, _right_ik.get_path_to(right_pole))
	_right_ik.influence = 0.0
	_right_ik.active = false
	_left_turn = _hand_turn("l")         # added after the IK, so they run after it
	_right_turn = _hand_turn("r")


func _add_seat_pose() -> void:
	_seat_pose = SeatPose.new()
	_seat_pose.name = "SeatPose"
	_seat_pose.rig = self
	skeleton.add_child(_seat_pose)
	_seat_pose.spine = skeleton.find_bone("spine_01")
	_seat_pose.calves = [skeleton.find_bone("calf_l"), skeleton.find_bone("calf_r")]
	_seat_pose.influence = 0.0
	_seat_pose.active = false


func _hand_turn(side: String) -> HandTurn:
	var t := HandTurn.new()
	t.name = "HandTurn_" + side
	t.rig = self
	t.right = side == "r"
	skeleton.add_child(t)
	t.bone = skeleton.find_bone("hand_" + side)
	t.influence = 0.0
	t.active = false
	return t


## Turns a hand bone to the rig's left/right_hand_basis after the IK has placed it.
class HandTurn extends SkeletonModifier3D:
	var rig: CharacterRig
	var bone := -1
	var right := false

	func _process_modification_with_delta(_delta: float) -> void:
		var sk := get_skeleton()
		if sk == null or bone < 0:
			return
		var pose := sk.get_bone_global_pose(bone)
		var world := rig.right_hand_basis if right else rig.left_hand_basis
		var want := (sk.global_transform.basis.inverse() * world).orthonormalized()
		sk.set_bone_global_pose(bone, Transform3D(want.scaled(pose.basis.get_scale()), pose.origin))


## Low car-seat pose (see SEAT_*): turns bones about the character's side axis.
class SeatPose extends SkeletonModifier3D:
	var rig: Node3D
	var spine := -1
	var calves: Array = []

	func _process_modification_with_delta(_delta: float) -> void:
		var sk := get_skeleton()
		if sk == null or spine < 0:
			return
		# The character's side axis (+X in rig space) in skeleton space. Turning a bone
		# about it by +angle moves what's above it backwards / what's below it forwards.
		var side := (sk.global_transform.basis.inverse() * rig.global_transform.basis * Vector3.RIGHT).normalized()
		_turn(sk, spine, side, SEAT_RECLINE)
		for c in calves:
			_turn(sk, int(c), side, SEAT_KNEE)

	func _turn(sk: Skeleton3D, bone: int, axis: Vector3, angle: float) -> void:
		if bone < 0:
			return
		var parent := sk.get_bone_parent(bone)
		var pb := sk.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
		var local := Basis(sk.get_bone_pose_rotation(bone))
		var turned := pb.inverse() * Basis(axis, angle) * pb * local
		sk.set_bone_pose_rotation(bone, turned.get_rotation_quaternion())


## The eyebrows use the same near-white hair texture: dye them to match.
func _dye_brows() -> void:
	var brows := skeleton.get_node_or_null("Eyebrows") as MeshInstance3D
	if brows == null:
		return
	var src := brows.mesh.surface_get_material(0) as StandardMaterial3D
	if src:
		var dyed := src.duplicate() as StandardMaterial3D
		dyed.albedo_color = HAIR_COLOR
		brows.material_override = dyed


func _add_hair() -> void:
	if not ResourceLoader.exists(HAIR):
		return
	var head := skeleton.find_bone("Head")
	var at := BoneAttachment3D.new()
	at.bone_name = "Head"
	skeleton.add_child(at)
	var hair: Node3D = (load(HAIR) as PackedScene).instantiate()
	# "Origin at 0" hair sits where the head is in the rest pose; undo the head's rest
	# transform so it follows the head bone.
	hair.transform = skeleton.get_bone_global_rest(head).affine_inverse()
	at.add_child(hair)
	# The hair texture is near-white (the source tints it in its own shader): dye it.
	for m: MeshInstance3D in hair.find_children("*", "MeshInstance3D", true, false):
		var src := m.mesh.surface_get_material(0) as StandardMaterial3D
		if src:
			var dyed := src.duplicate() as StandardMaterial3D
			dyed.albedo_color = HAIR_COLOR
			m.material_override = dyed


func _anim(clip: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = clip
	return a


func _upper_filter(node: AnimationNode) -> void:
	node.filter_enabled = true
	for i in skeleton.get_bone_count():
		var b := skeleton.get_bone_name(i)
		var upper := b in UPPER
		for f in FINGERS:
			if b.begins_with(f):
				upper = true
		if upper:
			node.set_filter_path(NodePath("%s:%s" % [SKEL, b]), true)


func _build_tree() -> AnimationNodeBlendTree:
	var t := AnimationNodeBlendTree.new()
	# Standing locomotion by speed, and crouched.
	var loco := AnimationNodeBlendSpace1D.new()
	loco.add_blend_point(_anim("Idle"), 0.0, -1, &"Idle")
	loco.add_blend_point(_anim("Walk"), WALK_AT, -1, &"Walk")
	loco.add_blend_point(_anim("Jog_Fwd"), JOG_AT, -1, &"Jog_Fwd")
	loco.add_blend_point(_anim("Sprint"), SPRINT_AT, -1, &"Sprint")
	loco.max_space = SPRINT_AT
	t.add_node("loco", loco, Vector2(0, 0))
	var crouch := AnimationNodeBlendSpace1D.new()
	crouch.add_blend_point(_anim("Crouch_Idle"), 0.0, -1, &"Crouch_Idle")
	crouch.add_blend_point(_anim("Crouch_Fwd"), CROUCH_AT, -1, &"Crouch_Fwd")
	crouch.max_space = CROUCH_AT
	t.add_node("crouch", crouch, Vector2(0, 200))
	t.add_node("stance", AnimationNodeBlend2.new(), Vector2(200, 100))
	t.connect_node("stance", 0, "loco")
	t.connect_node("stance", 1, "crouch")
	t.add_node("dir", AnimationNodeTimeScale.new(), Vector2(400, 100))      # -1 = walking backwards
	t.connect_node("dir", 0, "stance")
	t.add_node("jump", _anim("Jump"), Vector2(400, 250))
	t.add_node("air", AnimationNodeBlend2.new(), Vector2(600, 100))
	t.connect_node("air", 0, "dir")
	t.connect_node("air", 1, "jump")
	# Upper body: gun held low, or aimed (up / level / down by your pitch).
	var aim := AnimationNodeBlendSpace1D.new()
	aim.min_space = -1.0
	aim.max_space = 1.0
	aim.add_blend_point(_anim("Pistol_Aim_Down"), -1.0, -1, &"Pistol_Aim_Down")
	aim.add_blend_point(_anim("Pistol_Aim_Neutral"), 0.0, -1, &"Pistol_Aim_Neutral")
	aim.add_blend_point(_anim("Pistol_Aim_Up"), 1.0, -1, &"Pistol_Aim_Up")
	t.add_node("aim", aim, Vector2(400, 400))
	t.add_node("ready", _anim("Pistol_Idle"), Vector2(400, 550))
	var raise := AnimationNodeBlend2.new()
	t.add_node("raise", raise, Vector2(600, 450))
	t.connect_node("raise", 0, "ready")
	t.connect_node("raise", 1, "aim")
	var hold := AnimationNodeBlend2.new()
	_upper_filter(hold)
	t.add_node("hold", hold, Vector2(800, 200))
	t.connect_node("hold", 0, "air")
	t.connect_node("hold", 1, "raise")
	# One-off upper-body actions (reload, heal, throw).
	var shot := AnimationNodeOneShot.new()
	_upper_filter(shot)
	shot.fadein_time = 0.12
	shot.fadeout_time = 0.2
	t.add_node("action", shot, Vector2(1000, 200))
	t.add_node("action_clip", _anim("Pistol_Reload"), Vector2(800, 400))
	t.connect_node("action", 0, "hold")
	t.connect_node("action", 1, "action_clip")
	# Whole-body states.
	var state := AnimationNodeTransition.new()
	state.xfade_time = 0.2
	for s in ["alive", "drive", "dead", "knocked"]:
		state.add_input(s)
	t.add_node("state", state, Vector2(1200, 200))
	t.connect_node("state", 0, "action")
	t.add_node("drive_clip", _anim("Driving"), Vector2(1000, 400))
	t.connect_node("state", 1, "drive_clip")
	t.add_node("dead_clip", _anim("Death01"), Vector2(1000, 500))
	t.connect_node("state", 2, "dead_clip")
	t.add_node("knock_clip", _anim("Hit_Knockback" if library().has_animation("Hit_Knockback") else "Death01"), Vector2(1000, 600))
	t.connect_node("state", 3, "knock_clip")
	t.connect_node("output", 0, "state")
	return t


## s: speed (m/s, flat), backwards (bool), crouch (0..1), airborne, holding (weapon in
## hand), aiming, pitch (radians), driving, dead, knocked.
func update(delta: float, s: Dictionary) -> void:
	var st := "alive"
	if s.get("dead", false):
		st = "dead"
	elif s.get("knocked", false):
		st = "knocked"
	elif s.get("driving", false):
		st = "drive"
	_seat = move_toward(_seat, 1.0 if st == "drive" else 0.0, delta / 0.25)
	_seat_pose.influence = _seat
	_seat_pose.active = _seat > 0.0
	_model.position = Vector3(0, -SEAT_DROP, -SEAT_FORWARD) * _seat
	if st != _state:
		_state = st
		_tree.set("parameters/state/transition_request", st)
	var speed := float(s.get("speed", 0.0))
	_tree.set("parameters/loco/blend_position", minf(speed, SPRINT_AT))
	_tree.set("parameters/crouch/blend_position", minf(speed, CROUCH_AT))
	_tree.set("parameters/stance/blend_amount", float(s.get("crouch", 0.0)))
	# Past the sprint clip's own speed, play it a little faster instead of sliding.
	var rate := maxf(1.0, speed / SPRINT_AT) if speed > SPRINT_AT else 1.0
	_tree.set("parameters/dir/scale", -rate if s.get("backwards", false) else rate)
	_air = move_toward(_air, 1.0 if s.get("airborne", false) else 0.0, delta / 0.15)
	_tree.set("parameters/air/blend_amount", _air)
	_hold = move_toward(_hold, 1.0 if s.get("holding", false) else 0.0, delta / 0.2)
	_tree.set("parameters/hold/blend_amount", _hold)
	_aim = move_toward(_aim, 1.0 if s.get("aiming", false) else 0.0, delta / 0.15)
	_tree.set("parameters/raise/blend_amount", _aim)
	_tree.set("parameters/aim/blend_position", clampf(float(s.get("pitch", 0.0)) / deg_to_rad(60.0), -1.0, 1.0))
	# Left hand on the foregrip: long guns only, and not during reload / heal / throw.
	# Driving: both hands on the steering wheel (not while healing).
	var acting := bool(_tree.get("parameters/action/active"))
	var grip_on: bool = st == "alive" and s.get("two_hand", false) and not acting
	var wheel_on: bool = st == "drive" and s.get("wheel", false) and not acting
	var stuff_on: bool = st == "alive" and s.get("stuff", false)    # right hand putting a plate in
	left_hand_weight = move_toward(left_hand_weight, 1.0 if grip_on or wheel_on else 0.0, delta / 0.15)
	right_hand_weight = move_toward(right_hand_weight, 1.0 if stuff_on else 0.0, delta / (0.12 if stuff_on else 0.3))
	_right_ik.influence = right_hand_weight
	_right_ik.active = right_hand_weight > 0.0
	_left_ik.influence = left_hand_weight
	_left_ik.active = left_hand_weight > 0.0
	_turn_weight = move_toward(_turn_weight, 1.0 if grip_on else 0.0, delta / 0.15)
	for t in [_left_turn, _right_turn]:
		t.influence = _turn_weight
		t.active = _turn_weight > 0.0


## One-off upper-body move: "reload", "heal", "throw".
func play_action(what: String) -> void:
	var clip: String = {"reload": "Pistol_Reload", "heal": "Consume", "throw": "OverhandThrow"}.get(what, "")
	if clip == "" or not library().has_animation(clip):
		return
	var tr := _tree.tree_root as AnimationNodeBlendTree
	(tr.get_node("action_clip") as AnimationNodeAnimation).animation = clip
	_tree.set("parameters/action/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
