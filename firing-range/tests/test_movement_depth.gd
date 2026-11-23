extends GutTest
## Milestone 20: mantling over ledges and leaning, on the real player scene
## with Jolt colliders and real physics ticks.

const PLAYER_SCENE: PackedScene = preload("res://player/player.tscn")
const RANGE: PackedScene = preload("res://range/range.tscn")
const ACTIONS: Array[StringName] = [
	&"move_forward", &"move_left", &"move_right", &"jump", &"sprint", &"crouch",
	&"lean_left", &"lean_right", &"aim", &"fire",
]

var _world: Node3D
var _player: PlayerController
var _weapons: WeaponController
var _settings: MovementSettings


func before_each() -> void:
	_world = Node3D.new()
	add_child_autofree(_world)
	_box(Vector3(200.0, 1.0, 200.0), Vector3(0.0, -0.5, 0.0))
	_player = PLAYER_SCENE.instantiate() as PlayerController
	(_player.get_node("Weapons") as WeaponController).loadout_definition = preload("res://tests/fixtures/mvp_loadout.tres")
	_world.add_child(_player)
	_weapons = _player.get_node("Weapons") as WeaponController
	_settings = _player.settings
	await wait_physics_frames(10)


func after_each() -> void:
	for action: StringName in ACTIONS:
		Input.action_release(action)
	GameInput.controller_active = false


func _box(size: Vector3, centre: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	body.position = centre
	_world.add_child(body)
	return body


## A ledge `height` tall whose face is `distance` metres ahead (-Z), deep
## enough that walking on after a mantle stays on top.
func _ledge(height: float, distance: float = 0.7) -> void:
	_box(Vector3(4.0, height, 12.0), Vector3(0.0, height * 0.5, -distance - 6.0))


# --- Mantle ---


func test_existing_movement_tuning_is_unchanged() -> void:
	var expected: Dictionary = {
		"walk_speed": 4.5, "sprint_speed": 7.0, "crouch_speed": 2.2, "sprint_min_forward": 0.5,
		"ground_accel": 9.0, "ground_friction": 6.0, "stop_speed": 2.5, "air_accel": 1.5,
		"jump_height": 0.65, "coyote_time": 0.1, "jump_buffer_time": 0.1,
		"slide_min_entry_speed": 5.5, "slide_boost": 1.5, "slide_max_speed": 9.0,
		"slide_deceleration": 6.0, "slide_end_speed": 3.0, "slide_steer_accel": 2.0,
		"slide_boost_cooldown": 1.5, "capsule_radius": 0.35, "stand_height": 1.8,
		"crouch_height": 1.1, "eye_offset_from_top": 0.12, "crouch_transition_speed": 3.5,
		"floor_snap_length": 0.25, "floor_max_angle_degrees": 45.0,
	}
	for key: String in expected:
		assert_eq(float(_settings.get(key)), float(expected[key]), key)


func test_mantles_onto_one_and_one_and_a_half_metre_ledges_on_the_timeline() -> void:
	for height: float in [1.0, 1.5]:
		await _reset_world()
		_ledge(height)
		await wait_physics_frames(2)
		var started: Array[int] = []
		var finished: Array[int] = []
		_player.mantle_started.connect(func(_h: float) -> void: started.append(Engine.get_physics_frames()))
		_player.mantle_finished.connect(func() -> void: finished.append(Engine.get_physics_frames()))
		Input.action_press(&"move_forward")
		Input.action_press(&"jump")
		var highest: float = 0.0
		for _frame: int in 90:
			await wait_physics_frames(1)
			highest = maxf(highest, _player.global_position.y)
		Input.action_release(&"jump")
		Input.action_release(&"move_forward")
		assert_eq(started.size(), 1, "one mantle onto %.1f m" % height)
		assert_eq(finished.size(), 1)
		var ticks: int = finished[0] - started[0]
		assert_between(ticks, roundi(_settings.mantle_duration(height) * 60.0) - 1, roundi(_settings.mantle_duration(height) * 60.0) + 1, "duration from the Resource")
		assert_almost_eq(_player.global_position.y, height, 0.05, "standing on the %.1f m ledge" % height)
		assert_lt(_player.global_position.z, -0.7, "on top, past the face")
		assert_lt(highest, height + 0.1, "climbs, doesn't jump over it")


func _reset_world() -> void:
	_world.queue_free()
	await wait_physics_frames(1)
	await before_each()


func test_too_high_and_too_low_ledges_are_not_mantled() -> void:
	_ledge(3.0)
	await wait_physics_frames(2)
	assert_true(_player.find_ledge().is_empty(), "3.0 m is out of reach, even jumping")
	watch_signals(_player)
	Input.action_press(&"move_forward")
	Input.action_press(&"jump")
	await wait_physics_frames(40)
	assert_signal_not_emitted(_player, "mantle_started")
	assert_signal_emitted(_player, "jumped", "a normal jump instead")
	await _reset_world()
	_ledge(0.3)
	await wait_physics_frames(2)
	assert_true(_player.find_ledge().is_empty(), "0.3 m is below the minimum; jump onto it")


func test_needs_headroom_for_the_current_stance() -> void:
	_ledge(1.0)
	# A roof leaving 1.2 m above the ledge: too low to stand, enough crouched.
	_box(Vector3(4.0, 0.3, 3.0), Vector3(0.0, 1.0 + 1.2 + 0.15, -2.2))
	await wait_physics_frames(2)
	assert_true(_player.find_ledge().is_empty(), "no room to stand on top")
	Input.action_press(&"crouch")
	await wait_physics_frames(30)
	var ledge: Dictionary = _player.find_ledge()
	assert_false(ledge.is_empty(), "a crouched player fits")
	assert_almost_eq(float(ledge["height"]), 1.0, 0.02)


func test_a_running_jump_catches_a_ledge_too_high_to_mantle_standing() -> void:
	_ledge(2.4, 4.0)
	await wait_physics_frames(2)
	assert_true(_player.find_ledge().is_empty())
	watch_signals(_player)
	Input.action_press(&"move_forward")
	await wait_physics_frames(40)
	assert_gt(_player.global_position.z, -4.0 + _settings.capsule_radius + _settings.mantle_wall_reach, "still out of reach when jumping")
	Input.action_press(&"jump")
	await wait_physics_frames(120)
	assert_signal_emitted(_player, "jumped", "left the ground with a normal jump")
	assert_signal_emitted(_player, "mantle_started", "then caught the 2.4 m ledge")
	assert_almost_eq(_player.global_position.y, 2.4, 0.05)


func test_weapon_cannot_fire_while_mantling() -> void:
	_ledge(1.5)
	await wait_physics_frames(2)
	watch_signals(_weapons)
	Input.action_press(&"move_forward")
	Input.action_press(&"jump")
	await wait_physics_frames(2)
	assert_true(_player.is_mantling())
	Input.action_press(&"fire")
	await wait_physics_frames(10)
	assert_true(_player.is_mantling())
	assert_signal_not_emitted(_weapons, "shot_fired")


func test_ledges_in_the_range_movement_test_area() -> void:
	var range_scene := RANGE.instantiate() as RangeBuilder
	add_child_autoqfree(range_scene)
	await wait_physics_frames(4)
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	# The three steps (faces at z = 15.25) and the walls (faces at 19.0).
	# Standing, the 2.4 m and 3.0 m walls are both out of reach.
	var cases: Array = [
		[Vector3(-14.0, 0.0, 15.85), 0.5],
		[Vector3(-11.5, 0.0, 15.85), 1.0],
		[Vector3(-9.0, 0.0, 15.85), 1.5],
		[Vector3(-14.0, 0.0, 19.6), 1.9],
		[Vector3(-10.5, 0.0, 19.6), -1.0],
		[Vector3(-7.0, 0.0, 19.6), -1.0],
	]
	for entry: Array in cases:
		player.teleport(entry[0] as Vector3, 0.0)
		await wait_physics_frames(3)
		var ledge: Dictionary = player.find_ledge()
		if float(entry[1]) < 0.0:
			assert_true(ledge.is_empty(), "out of reach standing at %s" % entry[0])
		else:
			assert_false(ledge.is_empty(), "ledge at %s" % entry[0])
			if not ledge.is_empty():
				assert_almost_eq(float(ledge["height"]), float(entry[1]), 0.02)


# --- Lean ---


func test_lean_moves_the_gameplay_eye_and_shots_but_roll_is_cosmetic() -> void:
	var upright: Vector3 = _player.get_eye_position()
	var forward: Vector3 = -_player.get_aim_basis().z
	var fired: Array[Vector3] = []
	var system := ProjectileSystem.new()
	_world.add_child(system)
	system.projectile_fired.connect(func(_slot: int, origin: Vector3, _v: Vector3, _s: ProjectileSpec) -> void: fired.append(origin))
	Input.action_press(&"lean_right")
	await wait_physics_frames(roundi(_settings.lean_seconds * 60.0) + 2)
	assert_eq(_player.lean, 1.0, "fully leaned after lean_seconds")
	var offset: Vector3 = _player.get_eye_position() - upright
	assert_almost_eq(offset.x, _settings.lean_offset, 0.001, "eye moved right (+X at yaw 0)")
	assert_almost_eq(offset.y, 0.0, 0.001)
	assert_almost_eq((-_player.get_aim_basis().z).distance_to(forward), 0.0, 0.0001, "aim direction unchanged")
	assert_almost_eq(_player.get_aim_basis().x.y, 0.0, 0.0001, "no roll in the aim basis")
	await wait_process_frames(2)
	var head := _player.get_node("Head") as Node3D
	assert_lt(head.global_basis.x.y, -0.05, "the camera rolls toward the lean (cosmetic)")
	Input.action_press(&"fire")
	await wait_physics_frames(3)
	Input.action_release(&"fire")
	assert_gt(fired.size(), 0)
	assert_almost_eq(fired[0].x, _settings.lean_offset, 0.01, "the bullet leaves from the leaned eye")


func test_lean_stops_at_a_wall() -> void:
	_box(Vector3(0.2, 4.0, 4.0), Vector3(0.6, 2.0, 0.0))
	await wait_physics_frames(2)
	Input.action_press(&"lean_right")
	await wait_physics_frames(20)
	assert_lt(_player.lean, 1.0, "clamped by the wall 0.5 m to the right")
	assert_lt(_player.get_eye_position().x + _settings.lean_probe_radius, 0.5 + 0.01, "the eye stays out of the wall")
	Input.action_release(&"lean_right")
	Input.action_press(&"lean_left")
	await wait_physics_frames(30)
	assert_eq(_player.lean, -1.0, "the open side leans fully")


func test_sprinting_and_jumping_stand_you_up() -> void:
	Input.action_press(&"lean_left")
	await wait_physics_frames(15)
	assert_eq(_player.lean, -1.0)
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	await wait_physics_frames(30)
	assert_true(_player.is_sprinting)
	assert_eq(_player.lean, 0.0, "no lean while sprinting")
	Input.action_release(&"sprint")
	await wait_physics_frames(30)
	assert_eq(_player.lean, -1.0, "leans again when walking")


func test_hit_zones_lean_with_the_head() -> void:
	var health := _player.get_node("Health") as PlayerHealth
	var head_x: float = health.zones[0].global_position.x
	var torso_x: float = health.zones[1].global_position.x
	var leg_x: float = health.zones[4].global_position.x
	Input.action_press(&"lean_right")
	await wait_physics_frames(20)
	assert_almost_eq(health.zones[0].global_position.x - head_x, _settings.lean_offset, 0.001, "head follows the eye")
	assert_almost_eq(health.zones[1].global_position.x - torso_x, _settings.lean_offset * 0.5, 0.001, "torso half")
	assert_almost_eq(health.zones[4].global_position.x, leg_x, 0.001, "legs stay")


func _pad_click(pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_LEFT_STICK
	event.pressed = pressed
	Input.parse_input_event(event)


func test_controller_lean_is_a_left_stick_click_while_aiming() -> void:
	_pad_click(true)
	_pad_click(false)
	await wait_physics_frames(15)
	assert_eq(_player.lean, 0.0, "LS without aiming is just sprint")
	Input.action_press(&"aim")
	Input.action_press(&"move_left")
	await wait_physics_frames(5)
	assert_true(_player.sprint_blocked)
	_pad_click(true)
	_pad_click(false)
	await wait_physics_frames(20)
	assert_eq(_player.lean, -1.0, "leans toward the strafe side")
	_pad_click(true)
	_pad_click(false)
	await wait_physics_frames(20)
	assert_eq(_player.lean, 0.0, "a second click straightens")
	_pad_click(true)
	_pad_click(false)
	await wait_physics_frames(20)
	assert_eq(_player.lean, -1.0)
	Input.action_release(&"aim")
	await wait_physics_frames(20)
	assert_eq(_player.lean, 0.0, "releasing aim straightens")


func test_keyboard_sprint_while_aiming_does_not_lean() -> void:
	Input.action_press(&"aim")
	await wait_physics_frames(5)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_SHIFT
	key.pressed = true
	Input.parse_input_event(key)
	await wait_physics_frames(20)
	key.pressed = false
	Input.parse_input_event(key)
	assert_eq(_player.lean, 0.0)


# --- Bindings ---


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	return event


func test_q_and_e_lean_and_the_flash_moves_to_f() -> void:
	assert_true(InputMap.event_is_action(_key(KEY_Q), &"lean_left"))
	assert_true(InputMap.event_is_action(_key(KEY_E), &"lean_right"))
	assert_true(InputMap.event_is_action(_key(KEY_F), &"throw_tactical"))
	assert_false(InputMap.event_is_action(_key(KEY_Q), &"throw_tactical"))


func test_version_two_bindings_move_the_flash_off_q() -> void:
	var path: String = "user://test_bindings_v2.cfg"
	var config := ConfigFile.new()
	config.set_value("format", "version", 2)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_LEFT_SHOULDER
	config.set_value("actions", "throw_tactical", [GameInput.encode(_key(KEY_Q)), GameInput.encode(pad)])
	config.save(path)
	var saved: Array[InputEvent] = InputMap.action_get_events(&"throw_tactical")
	GameInput.load_bindings(path)
	assert_false(InputMap.event_is_action(_key(KEY_Q), &"throw_tactical"), "Q now leans")
	assert_true(InputMap.event_is_action(_key(KEY_F), &"throw_tactical"), "the new default key replaces it")
	assert_true(InputMap.event_is_action(pad, &"throw_tactical"), "the pad binding is kept")
	InputMap.action_erase_events(&"throw_tactical")
	for event: InputEvent in saved:
		InputMap.action_add_event(&"throw_tactical", event)
	DirAccess.remove_absolute(path)
