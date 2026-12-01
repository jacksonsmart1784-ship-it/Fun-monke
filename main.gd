extends Node3D

const WORLD_LAYER: int = 1
const PLAYER_LAYER: int = 2
const MAX_HAND_STEP: float = 0.38
const MAX_RUN_SPEED: float = 8.0
const GRAVITY: float = 9.8
const SNAP_TURN_ANGLE: float = deg_to_rad(45.0)
const SNAP_TURN_THRESHOLD: float = 0.7
const SNAP_TURN_RELEASE: float = 0.25
const HEAD_VIEW_POSITION: Vector3 = Vector3(0.0, 1.48, 0.055)

var player: CharacterBody3D
var xr_origin: XROrigin3D
var xr_camera: XRCamera3D
var left_hand: XRController3D
var right_hand: XRController3D
var left_arm: MeshInstance3D
var right_arm: MeshInstance3D
var hand_probe: SphereShape3D

var previous_left_local: Vector3 = Vector3.ZERO
var previous_right_local: Vector3 = Vector3.ZERO
var hand_samples_ready: bool = false
var snap_turn_armed: bool = true
var head_visual_root: Node3D
var left_hand_visual_root: Node3D
var right_hand_visual_root: Node3D


func _ready() -> void:
	Engine.physics_ticks_per_second = 90
	# Apply the fixed in-head camera position after XR tracking updates.
	process_priority = 100
	_configure_openxr()
	_build_world()
	_create_player()


func _configure_openxr() -> void:
	var xr_interface: XRInterface = XRServer.find_interface("OpenXR")
	if xr_interface == null:
		push_warning("OpenXR interface was not found. This build is intended for a standalone VR headset.")
		return

	if xr_interface.initialize():
		get_viewport().use_xr = true
		get_viewport().msaa_3d = Viewport.MSAA_2X
		print("YETI: OpenXR initialized.")
	else:
		push_warning("OpenXR could not initialize. Check that the app is running on a supported headset.")


func _build_world() -> void:
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.12, 0.27, 0.55)
	sky_material.sky_horizon_color = Color(0.62, 0.82, 0.98)
	sky_material.ground_bottom_color = Color(0.12, 0.22, 0.13)
	sky_material.ground_horizon_color = Color(0.42, 0.62, 0.36)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.82, 0.95)
	environment.ambient_light_energy = 0.85
	world_environment.environment = environment
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(28.0), 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = false
	add_child(sun)

	# A large, simple low-poly playground keeps the Quest GPU load light.
	_add_box("Arena Ground", Vector3(0.0, -0.25, 0.0), Vector3(72.0, 0.5, 72.0), Color(0.23, 0.52, 0.29))
	_add_box("Spawn Deck", Vector3(0.0, 0.09, 3.5), Vector3(11.0, 0.18, 9.0), Color(0.18, 0.42, 0.32))
	_add_box("Spawn Border Front", Vector3(0.0, 0.24, 8.0), Vector3(11.0, 0.3, 0.22), Color(0.1, 0.24, 0.2))
	_add_box("Spawn Border Back", Vector3(0.0, 0.24, -1.0), Vector3(11.0, 0.3, 0.22), Color(0.1, 0.24, 0.2))

	_add_welcome_sign()

	# Climbable trunks around the main clearing.
	_add_tree(Vector3(-11.0, 0.0, -8.0), 7.5, Color(0.18, 0.68, 0.3))
	_add_tree(Vector3(10.0, 0.0, -10.0), 9.0, Color(0.16, 0.61, 0.28))
	_add_tree(Vector3(-12.0, 0.0, 9.0), 8.0, Color(0.23, 0.72, 0.35))
	_add_tree(Vector3(12.0, 0.0, 10.0), 7.0, Color(0.2, 0.65, 0.31))
	_add_tree(Vector3(1.0, 0.0, -17.0), 10.0, Color(0.2, 0.7, 0.3))

	# A rising parkour route.
	var step_colors: Array[Color] = [
		Color(0.2, 0.75, 0.95),
		Color(0.3, 0.85, 0.72),
		Color(0.95, 0.72, 0.2),
		Color(0.94, 0.42, 0.28),
		Color(0.75, 0.42, 0.95)
	]
	for i in range(5):
		var step_x := -8.5 + float(i) * 2.05
		var step_y := 0.42 + float(i) * 0.58
		_add_box("Parkour Step %02d" % i, Vector3(step_x, step_y, -7.0), Vector3(1.75, 0.42, 1.75), step_colors[i])

	_add_box("Upper Parkour Landing", Vector3(3.5, 3.45, -7.0), Vector3(3.2, 0.5, 3.0), Color(0.95, 0.66, 0.2))
	_add_box("High Bridge", Vector3(6.5, 3.45, -3.8), Vector3(7.0, 0.42, 1.45), Color(0.22, 0.58, 0.9))
	_add_box("Bridge Tower Left", Vector3(3.4, 1.75, -3.8), Vector3(1.0, 3.5, 1.0), Color(0.22, 0.48, 0.78))
	_add_box("Bridge Tower Right", Vector3(9.5, 1.75, -3.8), Vector3(1.0, 3.5, 1.0), Color(0.22, 0.48, 0.78))

	# Climb tower and hand-push obstacles.
	_add_cylinder("Climb Tower", Vector3(9.5, 3.6, 6.0), 0.72, 7.2, Color(0.78, 0.42, 0.2))
	_add_box("Tower Platform Low", Vector3(9.5, 1.2, 6.0), Vector3(4.2, 0.42, 4.2), Color(0.9, 0.58, 0.2))
	_add_box("Tower Platform High", Vector3(9.5, 5.6, 6.0), Vector3(3.0, 0.42, 3.0), Color(0.95, 0.77, 0.25))

	_add_box("Wall Run A", Vector3(-5.0, 1.45, 7.5), Vector3(0.45, 2.9, 7.0), Color(0.28, 0.48, 0.78))
	_add_box("Wall Run B", Vector3(-1.6, 2.1, 11.2), Vector3(7.0, 4.2, 0.45), Color(0.28, 0.48, 0.78))
	_add_box("Wall Run C", Vector3(-8.3, 1.0, 12.0), Vector3(0.45, 2.0, 5.0), Color(0.28, 0.48, 0.78))

	_add_bounce_pad(Vector3(-8.0, 0.16, 2.2), Color(0.14, 0.82, 0.9))
	_add_bounce_pad(Vector3(7.0, 0.16, -12.0), Color(0.95, 0.32, 0.58))
	_add_bounce_pad(Vector3(0.0, 0.16, 14.0), Color(0.9, 0.68, 0.18))

	# Low rocks give the player more surfaces to push away from.
	_add_box("Rock A", Vector3(-3.5, 0.48, -13.0), Vector3(2.4, 0.95, 1.7), Color(0.43, 0.46, 0.48))
	_add_box("Rock B", Vector3(4.0, 0.6, 13.0), Vector3(2.8, 1.2, 2.0), Color(0.4, 0.44, 0.46))
	_add_box("Rock C", Vector3(-14.0, 0.4, -1.0), Vector3(2.0, 0.8, 2.2), Color(0.42, 0.45, 0.46))


func _create_player() -> void:
	player = CharacterBody3D.new()
	player.name = "PlayerBody"
	player.position = Vector3(0.0, 0.18, 3.5) # feet sit directly on the spawn deck
	player.collision_layer = PLAYER_LAYER
	player.collision_mask = WORLD_LAYER
	player.floor_snap_length = 0.24
	player.safe_margin = 0.006
	player.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	add_child(player)

	var body_shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.28
	capsule.height = 0.72
	body_shape.shape = capsule
	body_shape.position = Vector3(0.0, 0.36, 0.0)
	player.add_child(body_shape)

	# Broad, snow-white Yeti torso and shoulders.
	var torso := MeshInstance3D.new()
	torso.name = "YetiBody"
	var torso_mesh := SphereMesh.new()
	torso_mesh.radius = 0.5
	torso_mesh.height = 1.0
	torso_mesh.radial_segments = 20
	torso_mesh.rings = 12
	torso.mesh = torso_mesh
	torso.position = Vector3(0.0, 0.36, 0.0)
	torso.scale = Vector3(0.68, 0.56, 0.76)
	torso.material_override = _make_material(Color(0.84, 0.93, 1.0))
	player.add_child(torso)

	var shoulders := MeshInstance3D.new()
	shoulders.name = "YetiShoulders"
	var shoulder_mesh := SphereMesh.new()
	shoulder_mesh.radius = 0.5
	shoulder_mesh.height = 1.0
	shoulder_mesh.radial_segments = 20
	shoulder_mesh.rings = 12
	shoulders.mesh = shoulder_mesh
	shoulders.position = Vector3(0.0, 0.62, 0.015)
	shoulders.scale = Vector3(0.82, 0.40, 0.68)
	shoulders.material_override = _make_material(Color(0.91, 0.97, 1.0))
	player.add_child(shoulders)

	_add_player_sphere(player, "YetiChestFur", 0.5, Vector3(0.0, 0.39, -0.31), Color(0.69, 0.86, 0.97), Vector3(0.52, 0.58, 0.22))
	_add_player_sphere(player, "YetiLeftFoot", 0.15, Vector3(-0.20, 0.12, 0.15), Color(0.76, 0.88, 0.97), Vector3(1.2, 0.55, 1.55))
	_add_player_sphere(player, "YetiRightFoot", 0.15, Vector3(0.20, 0.12, 0.15), Color(0.76, 0.88, 0.97), Vector3(1.2, 0.55, 1.55))
	# Give the character a complete lower silhouette instead of floating feet.
	_add_player_sphere(player, "YetiLeftLeg", 0.19, Vector3(-0.19, 0.22, 0.015), Color(0.82, 0.92, 0.99), Vector3(0.82, 1.45, 0.88))
	_add_player_sphere(player, "YetiRightLeg", 0.19, Vector3(0.19, 0.22, 0.015), Color(0.82, 0.92, 0.99), Vector3(0.82, 1.45, 0.88))
	_add_player_sphere(player, "YetiLeftShoulderCap", 0.19, Vector3(-0.39, 0.61, 0.015), Color(0.91, 0.97, 1.0), Vector3(1.1, 1.0, 0.95))
	_add_player_sphere(player, "YetiRightShoulderCap", 0.19, Vector3(0.39, 0.61, 0.015), Color(0.91, 0.97, 1.0), Vector3(1.1, 1.0, 0.95))
	# Layered tufts break up the smooth snowball look around the torso.
	_add_player_sphere(player, "YetiLeftRibFur", 0.14, Vector3(-0.39, 0.32, -0.11), Color(0.78, 0.90, 0.98), Vector3(0.72, 1.2, 0.82))
	_add_player_sphere(player, "YetiRightRibFur", 0.14, Vector3(0.39, 0.32, -0.11), Color(0.78, 0.90, 0.98), Vector3(0.72, 1.2, 0.82))
	_add_player_sphere(player, "YetiBellyFur", 0.20, Vector3(0.0, 0.22, -0.29), Color(0.88, 0.95, 1.0), Vector3(1.45, 0.82, 0.55))

	xr_origin = XROrigin3D.new()
	xr_origin.name = "XROrigin3D"
	player.add_child(xr_origin)

	xr_camera = XRCamera3D.new()
	xr_camera.name = "XRCamera3D"
	xr_camera.current = true
	xr_origin.add_child(xr_camera)

	# Fixed, broad Yeti head: snowy fur, icy-blue face, ears and crown tufts.
	# The XR view remains anchored at the center of this head.
	head_visual_root = Node3D.new()
	head_visual_root.name = "FixedYetiHead"
	head_visual_root.position = HEAD_VIEW_POSITION
	player.add_child(head_visual_root)
	_add_player_sphere(head_visual_root, "YetiHeadFur", 0.30, Vector3(0.0, -0.075, 0.055), Color(0.88, 0.95, 1.0), Vector3(1.10, 1.0, 0.96))
	_add_player_sphere(head_visual_root, "YetiFaceMask", 0.19, Vector3(0.0, -0.085, -0.16), Color(0.30, 0.68, 0.88), Vector3(1.22, 0.88, 0.62))
	_add_player_sphere(head_visual_root, "YetiLeftEar", 0.115, Vector3(-0.265, -0.025, 0.045), Color(0.84, 0.93, 1.0), Vector3(1.0, 1.1, 0.72))
	_add_player_sphere(head_visual_root, "YetiRightEar", 0.115, Vector3(0.265, -0.025, 0.045), Color(0.84, 0.93, 1.0), Vector3(1.0, 1.1, 0.72))
	_add_player_sphere(head_visual_root, "YetiLeftInnerEar", 0.065, Vector3(-0.275, -0.025, -0.01), Color(0.43, 0.76, 0.93), Vector3(0.92, 1.1, 0.55))
	_add_player_sphere(head_visual_root, "YetiRightInnerEar", 0.065, Vector3(0.275, -0.025, -0.01), Color(0.43, 0.76, 0.93), Vector3(0.92, 1.1, 0.55))
	_add_player_sphere(head_visual_root, "YetiMuzzle", 0.13, Vector3(0.0, -0.17, -0.245), Color(0.69, 0.87, 0.97), Vector3(1.3, 0.78, 0.72))
	_add_player_sphere(head_visual_root, "YetiJaw", 0.13, Vector3(0.0, -0.235, -0.16), Color(0.80, 0.91, 0.98), Vector3(1.18, 0.72, 0.82))
	_add_player_sphere(head_visual_root, "YetiLeftBrow", 0.065, Vector3(-0.11, 0.055, -0.255), Color(0.93, 0.98, 1.0), Vector3(1.45, 0.62, 0.82))
	_add_player_sphere(head_visual_root, "YetiRightBrow", 0.065, Vector3(0.11, 0.055, -0.255), Color(0.93, 0.98, 1.0), Vector3(1.45, 0.62, 0.82))
	_add_player_sphere(head_visual_root, "YetiMouth", 0.018, Vector3(0.0, -0.225, -0.345), Color(0.045, 0.12, 0.18), Vector3(2.2, 0.65, 0.55))
	_add_player_sphere(head_visual_root, "YetiLeftLowerCheek", 0.085, Vector3(-0.22, -0.22, -0.16), Color(0.88, 0.95, 1.0), Vector3(0.9, 1.25, 0.82))
	_add_player_sphere(head_visual_root, "YetiRightLowerCheek", 0.085, Vector3(0.22, -0.22, -0.16), Color(0.88, 0.95, 1.0), Vector3(0.9, 1.25, 0.82))
	_add_player_sphere(head_visual_root, "YetiLeftEye", 0.052, Vector3(-0.105, -0.015, -0.265), Color(0.70, 0.94, 1.0))
	_add_player_sphere(head_visual_root, "YetiRightEye", 0.052, Vector3(0.105, -0.015, -0.265), Color(0.70, 0.94, 1.0))
	_add_player_sphere(head_visual_root, "YetiLeftPupil", 0.024, Vector3(-0.105, -0.015, -0.307), Color(0.025, 0.12, 0.22))
	_add_player_sphere(head_visual_root, "YetiRightPupil", 0.024, Vector3(0.105, -0.015, -0.307), Color(0.025, 0.12, 0.22))
	_add_player_sphere(head_visual_root, "YetiNose", 0.042, Vector3(0.0, -0.125, -0.355), Color(0.055, 0.15, 0.23), Vector3(1.25, 0.85, 0.65))
	_add_player_sphere(head_visual_root, "YetiLeftCheekFur", 0.11, Vector3(-0.245, -0.16, -0.105), Color(0.78, 0.90, 0.98), Vector3(0.75, 1.3, 0.7))
	_add_player_sphere(head_visual_root, "YetiRightCheekFur", 0.11, Vector3(0.245, -0.16, -0.105), Color(0.78, 0.90, 0.98), Vector3(0.75, 1.3, 0.7))
	_add_player_sphere(head_visual_root, "YetiTopFurLeft", 0.095, Vector3(-0.14, 0.19, 0.04), Color(0.93, 0.98, 1.0), Vector3(0.82, 1.3, 0.82))
	_add_player_sphere(head_visual_root, "YetiTopFurCenter", 0.10, Vector3(0.0, 0.22, 0.025), Color(0.93, 0.98, 1.0), Vector3(0.85, 1.35, 0.82))
	_add_player_sphere(head_visual_root, "YetiTopFurRight", 0.095, Vector3(0.14, 0.19, 0.04), Color(0.93, 0.98, 1.0), Vector3(0.82, 1.3, 0.82))

	# A fixed neck bridges the grounded torso and the fixed head.
	_create_neck()

	left_hand = XRController3D.new()
	left_hand.name = "LeftHand"
	left_hand.tracker = &"left_hand"
	left_hand.pose = &"grip"
	left_hand.show_when_tracked = true
	xr_origin.add_child(left_hand)
	left_hand_visual_root = _add_hand_visual(left_hand, Color(0.83, 0.94, 1.0), -1.0)

	right_hand = XRController3D.new()
	right_hand.name = "RightHand"
	right_hand.tracker = &"right_hand"
	right_hand.pose = &"grip"
	right_hand.show_when_tracked = true
	xr_origin.add_child(right_hand)
	right_hand_visual_root = _add_hand_visual(right_hand, Color(0.83, 0.94, 1.0), 1.0)

	hand_probe = SphereShape3D.new()
	hand_probe.radius = 0.14

	left_arm = _create_arm(Color(0.84, 0.93, 1.0))
	right_arm = _create_arm(Color(0.78, 0.90, 0.99))

	previous_left_local = left_hand.position
	previous_right_local = right_hand.position
	hand_samples_ready = true


func _handle_snap_turn() -> void:
	if right_hand == null or not right_hand.get_is_active():
		return

	# The Quest right thumbstick produces one 45-degree turn per flick.
	var stick := right_hand.get_vector2("primary")
	if absf(stick.x) < SNAP_TURN_RELEASE:
		snap_turn_armed = true
		return

	if snap_turn_armed and absf(stick.x) >= SNAP_TURN_THRESHOLD:
		player.rotate_y(-signf(stick.x) * SNAP_TURN_ANGLE)
		snap_turn_armed = false


func _process(_delta: float) -> void:
	_lock_head_view_position()


func _lock_head_view_position() -> void:
	if xr_origin == null or xr_camera == null:
		return

	# Freeze the camera at the exact center of the fixed Yeti head.
	# Only position is compensated: HMD pitch, yaw and roll remain tracked.
	var tracked_head_position := xr_camera.position
	xr_origin.position = HEAD_VIEW_POSITION - tracked_head_position

	# Moving the XR origin also moves controller nodes. Counter-offset the
	# rendered hands so they remain at their real tracked world positions.
	var hand_visual_correction := tracked_head_position - HEAD_VIEW_POSITION
	if left_hand_visual_root != null:
		left_hand_visual_root.position = hand_visual_correction
	if right_hand_visual_root != null:
		right_hand_visual_root.position = hand_visual_correction


func _corrected_hand_world_position(hand: XRController3D) -> Vector3:
	var tracking_correction := xr_camera.position - HEAD_VIEW_POSITION
	return hand.global_position + xr_origin.global_basis * tracking_correction


func _add_player_sphere(parent: Node3D, object_name: String, radius: float, local_position: Vector3, color: Color, visual_scale: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = object_name
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 24
	sphere.rings = 16
	visual.mesh = sphere
	visual.position = local_position
	visual.scale = visual_scale
	visual.material_override = _make_material(color)
	parent.add_child(visual)
	return visual


func _add_hand_visual(controller: XRController3D, color: Color, side: float) -> Node3D:
	# This visual root receives a vertical counter-offset so the hands remain
	# at their real tracked height while the player's view is height-locked.
	var visual_root := Node3D.new()
	visual_root.name = "TrackedHandVisual"
	controller.add_child(visual_root)

	var palm := MeshInstance3D.new()
	palm.name = "Palm"
	var sphere := SphereMesh.new()
	sphere.radius = 0.105
	sphere.height = 0.21
	sphere.radial_segments = 14
	sphere.rings = 8
	palm.mesh = sphere
	palm.material_override = _make_material(color)
	visual_root.add_child(palm)

	# Three small rounded fingertips make the hands readable in-headset.
	for i in range(3):
		var finger := MeshInstance3D.new()
		var finger_mesh := SphereMesh.new()
		finger_mesh.radius = 0.035
		finger_mesh.height = 0.07
		finger_mesh.radial_segments = 10
		finger_mesh.rings = 6
		finger.mesh = finger_mesh
		finger.material_override = _make_material(color.lightened(0.12))
		finger.position = Vector3(-0.045 + float(i) * 0.045, -0.012, -0.09)
		visual_root.add_child(finger)

	# A separate thumb gives each tracked hand a readable mitten shape.
	var thumb := MeshInstance3D.new()
	thumb.name = "Thumb"
	var thumb_mesh := SphereMesh.new()
	thumb_mesh.radius = 0.052
	thumb_mesh.height = 0.104
	thumb_mesh.radial_segments = 12
	thumb_mesh.rings = 8
	thumb.mesh = thumb_mesh
	thumb.material_override = _make_material(color.lightened(0.08))
	thumb.position = Vector3(side * 0.105, -0.005, -0.025)
	thumb.scale = Vector3(0.85, 0.9, 1.25)
	visual_root.add_child(thumb)

	return visual_root


func _create_neck() -> void:
	var neck := MeshInstance3D.new()
	neck.name = "YetiNeckFur"
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.15
	cylinder.bottom_radius = 0.20
	cylinder.height = 0.56
	cylinder.radial_segments = 16
	neck.mesh = cylinder
	neck.position = Vector3(0.0, 0.91, 0.035)
	neck.material_override = _make_material(Color(0.86, 0.94, 1.0))
	player.add_child(neck)


func _create_arm(color: Color) -> MeshInstance3D:
	var arm := MeshInstance3D.new()
	arm.name = "YetiArm"
	# Rounded, thicker limbs read as furry Yeti arms rather than wire-thin rods.
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.13
	capsule.height = 1.0
	capsule.radial_segments = 18
	capsule.rings = 10
	arm.mesh = capsule
	arm.material_override = _make_material(color)
	player.add_child(arm)
	return arm


func _physics_process(delta: float) -> void:
	if player == null or left_hand == null or right_hand == null:
		return

	_handle_snap_turn()

	var push_velocity := Vector3.ZERO
	var contact_count := 0

	if left_hand.get_is_active():
		var left_delta := left_hand.position - previous_left_local
		if left_delta.length() <= MAX_HAND_STEP and _hand_touches_world(left_hand):
			push_velocity -= (xr_origin.global_basis * left_delta) / maxf(delta, 0.0001)
			contact_count += 1

	if right_hand.get_is_active():
		var right_delta := right_hand.position - previous_right_local
		if right_delta.length() <= MAX_HAND_STEP and _hand_touches_world(right_hand):
			push_velocity -= (xr_origin.global_basis * right_delta) / maxf(delta, 0.0001)
			contact_count += 1

	if contact_count > 0:
		player.velocity += (push_velocity / float(contact_count)) * 0.92
	else:
		# A little air/ground drag keeps momentum readable without killing jumps.
		player.velocity.x = move_toward(player.velocity.x, 0.0, 0.55 * delta)
		player.velocity.z = move_toward(player.velocity.z, 0.0, 0.55 * delta)

	if not player.is_on_floor():
		player.velocity.y -= GRAVITY * delta
	elif player.velocity.y < 0.0:
		player.velocity.y = -0.12

	var horizontal := Vector3(player.velocity.x, 0.0, player.velocity.z)
	if horizontal.length() > MAX_RUN_SPEED:
		horizontal = horizontal.normalized() * MAX_RUN_SPEED
		player.velocity.x = horizontal.x
		player.velocity.z = horizontal.z
	player.velocity.y = clampf(player.velocity.y, -15.0, 10.0)

	player.move_and_slide()

	previous_left_local = left_hand.position
	previous_right_local = right_hand.position
	_update_arm(left_arm, player.to_global(Vector3(-0.24, 0.62, 0.02)), left_hand)
	_update_arm(right_arm, player.to_global(Vector3(0.24, 0.62, 0.02)), right_hand)

	if player.global_position.y < -8.0:
		player.velocity = Vector3.ZERO
		player.global_position = Vector3(0.0, 0.18, 3.5)


func _hand_touches_world(controller: XRController3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = hand_probe
	query.transform = Transform3D(Basis.IDENTITY, _corrected_hand_world_position(controller))
	query.collision_mask = WORLD_LAYER
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.exclude = [player.get_rid()]
	var results := get_world_3d().direct_space_state.intersect_shape(query, 1)
	return not results.is_empty()


func _update_arm(arm: MeshInstance3D, shoulder: Vector3, hand: XRController3D) -> void:
	if not hand.get_is_active():
		arm.visible = false
		return

	arm.visible = true
	var direction := _corrected_hand_world_position(hand) - shoulder
	var length := direction.length()
	if length < 0.05:
		return

	var corrected_hand_position := _corrected_hand_world_position(hand)
	var basis := Basis(Quaternion(Vector3.UP, direction.normalized())).scaled(Vector3(1.0, length, 1.0))
	arm.global_transform = Transform3D(basis, (shoulder + corrected_hand_position) * 0.5)


func _add_box(object_name: String, center: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = object_name
	body.position = center
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0

	var collision := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	collision.shape = box_shape
	body.add_child(collision)

	var visual := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	visual.mesh = box_mesh
	visual.material_override = _make_material(color)
	body.add_child(visual)

	add_child(body)
	return body


func _add_cylinder(object_name: String, center: Vector3, radius: float, height: float, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = object_name
	body.position = center
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0

	var collision := CollisionShape3D.new()
	var cylinder_shape := CylinderShape3D.new()
	cylinder_shape.radius = radius
	cylinder_shape.height = height
	collision.shape = cylinder_shape
	body.add_child(collision)

	var visual := MeshInstance3D.new()
	var cylinder_mesh := CylinderMesh.new()
	cylinder_mesh.top_radius = radius
	cylinder_mesh.bottom_radius = radius
	cylinder_mesh.height = height
	cylinder_mesh.radial_segments = 16
	visual.mesh = cylinder_mesh
	visual.material_override = _make_material(color)
	body.add_child(visual)

	add_child(body)
	return body


func _add_sphere_visual(object_name: String, center: Vector3, radius: float, color: Color, scale: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = object_name
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 14
	sphere.rings = 8
	visual.mesh = sphere
	visual.position = center
	visual.scale = scale
	visual.material_override = _make_material(color)
	add_child(visual)
	return visual


func _add_tree(base_position: Vector3, height: float, leaf_color: Color) -> void:
	_add_cylinder("Climbable Tree Trunk", base_position + Vector3(0.0, height * 0.5, 0.0), 0.38, height, Color(0.36, 0.2, 0.1))
	_add_sphere_visual("Tree Canopy", base_position + Vector3(0.0, height * 0.82, 0.0), 1.55, leaf_color, Vector3(1.15, 0.95, 1.1))
	_add_sphere_visual("Tree Canopy Left", base_position + Vector3(-0.85, height * 0.7, 0.12), 0.95, leaf_color.darkened(0.08))
	_add_sphere_visual("Tree Canopy Right", base_position + Vector3(0.82, height * 0.72, -0.1), 0.95, leaf_color.lightened(0.06))


func _add_bounce_pad(center: Vector3, color: Color) -> void:
	_add_box("Bounce Pad", center, Vector3(2.4, 0.3, 2.4), color)

	var area := Area3D.new()
	area.name = "BounceTrigger"
	area.position = center + Vector3(0.0, 0.8, 0.0)
	area.collision_layer = 0
	area.collision_mask = PLAYER_LAYER
	var area_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 1.5, 2.0)
	area_shape.shape = box
	area.add_child(area_shape)
	area.body_entered.connect(_on_bounce_pad_entered)
	add_child(area)


func _on_bounce_pad_entered(body: Node3D) -> void:
	if body == player:
		player.velocity.y = 10.0
		player.velocity.x *= 1.15
		player.velocity.z *= 1.15


func _add_welcome_sign() -> void:
	_add_box("Welcome Sign Board", Vector3(0.0, 2.2, -2.2), Vector3(8.8, 3.4, 0.32), Color(0.055, 0.12, 0.16))

	var title := Label3D.new()
	title.name = "WelcomeText"
	title.text = "YETI"
	title.font_size = 72
	title.pixel_size = 0.006
	title.position = Vector3(0.0, 2.65, -2.02)
	title.modulate = Color(0.98, 0.96, 0.82)
	title.outline_size = 10
	title.outline_modulate = Color(0.04, 0.08, 0.1)
	add_child(title)

	var instructions := Label3D.new()
	instructions.name = "HowToPlay"
	instructions.text = "PUSH OFF THE FLOOR AND WALLS\nCLIMB TREES • REACH THE HIGH BRIDGE\nBOUNCE PADS LAUNCH YOU UP"
	instructions.font_size = 27
	instructions.pixel_size = 0.006
	instructions.position = Vector3(0.0, 1.75, -2.0)
	instructions.modulate = Color(0.76, 0.92, 1.0)
	instructions.outline_size = 7
	instructions.outline_modulate = Color(0.04, 0.08, 0.1)
	add_child(instructions)


func _make_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	# Opaque, outward-facing surfaces: never render inside/back faces.
	material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	material.cull_mode = BaseMaterial3D.CULL_BACK
	return material
