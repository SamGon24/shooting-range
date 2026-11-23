extends GutTest
## Milestone 20: mantling over ledges, on the real player scene
## with Jolt colliders and real physics ticks.

const PLAYER_SCENE: PackedScene = preload("res://player/player.tscn")
const RANGE: PackedScene = preload("res://range/range.tscn")
const ACTIONS: Array[StringName] = [
	&"move_forward", &"move_left", &"move_right", &"jump", &"sprint", &"crouch",
	&"aim", &"fire",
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
