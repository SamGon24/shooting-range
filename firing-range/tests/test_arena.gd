extends GutTest
## Breaker Yard: its layout, navigation, sightlines and bots, and the range
## scene building it instead of the range.

const RANGE: PackedScene = preload("res://range/range.tscn")
const LAYOUT: ArenaLayout = preload("res://arena/data/breaker_yard.tres")
const BAKE: GDScript = preload("res://arena/bake_arena.gd")
const BLUE_EYE: float = 1.62
const BOT_EYE: float = 1.35


func _arena(with_bots: int = 0, allies: int = 0) -> RangeBuilder:
	var scene := RANGE.instantiate() as RangeBuilder
	scene.map = &"yard"
	scene.bot_practice = with_bots > 0
	add_child_autoqfree(scene)
	if with_bots > 0:
		var practice := BotPractice.new()
		practice.requested_count = with_bots
		practice.difficulty = BotPractice.LEVELS[2]
		if allies > 0:
			practice.match_session = true
			practice.allied_count = allies
		scene.add_child(practice)
	await wait_physics_frames(6)
	return scene


func _all_points() -> PackedVector3Array:
	var points := PackedVector3Array()
	for spawn: Vector3 in LAYOUT.blue_spawns:
		points.append(ArenaLayout.spawn_position(spawn))
	for spawn: Vector3 in LAYOUT.orange_spawns:
		points.append(ArenaLayout.spawn_position(spawn))
	for value: Vector2 in LAYOUT.cover_points:
		points.append(ArenaLayout.point(value))
	for value: Vector2 in LAYOUT.patrol_points:
		points.append(ArenaLayout.point(value))
	return points


# --- Layout and navigation ---


func test_saved_navigation_matches_a_fresh_bake_of_the_layout() -> void:
	var fresh: NavigationMesh = BAKE.bake(LAYOUT)
	var saved: NavigationMesh = LAYOUT.navigation_mesh
	assert_gt(saved.get_polygon_count(), 0)
	assert_eq(saved.get_polygon_count(), fresh.get_polygon_count(), "re-run arena/bake_arena.gd after changing the layout")
	assert_eq(saved.get_vertices(), fresh.get_vertices())


func test_enough_spawns_for_the_largest_matches() -> void:
	assert_gte(LAYOUT.blue_spawns.size(), 4, "the player plus three Blue allies")
	assert_gte(LAYOUT.orange_spawns.size(), BotPractice.LIMIT, "a full Bot Practice population")


func test_every_point_is_inside_and_clear_of_solids() -> void:
	var half: Vector2 = LAYOUT.floor_size * 0.5 - Vector2.ONE * 1.5
	var solids: Array[AABB] = LAYOUT.solids()
	for point: Vector3 in _all_points():
		assert_between(point.x, -half.x, half.x, "inside the walls: %s" % point)
		assert_between(point.z, -half.y, half.y, "inside the walls: %s" % point)
		var standing := AABB(point + Vector3(-0.4, 0.05, -0.4), Vector3(0.8, 1.8, 0.8))
		for index: int in range(1, solids.size()):
			assert_false(solids[index].intersects(standing), "%s clear of solid %d" % [point, index])


func test_every_point_is_on_the_mesh_and_reachable_from_both_bases() -> void:
	var scene: RangeBuilder = await _arena()
	var map: RID = scene.arena.navigation_map()
	await wait_physics_frames(3)
	assert_gt(NavigationServer3D.map_get_iteration_id(map), 0)
	for base: Vector3 in [ArenaLayout.spawn_position(LAYOUT.blue_spawns[0]), ArenaLayout.spawn_position(LAYOUT.orange_spawns[0])]:
		for point: Vector3 in _all_points():
			var closest: Vector3 = NavigationServer3D.map_get_closest_point(map, point)
			assert_lt(Vector2(closest.x, closest.z).distance_to(Vector2(point.x, point.z)), 0.3, "%s on the mesh" % point)
			var route: PackedVector3Array = NavigationServer3D.map_get_path(map, base, point, true)
			assert_gt(route.size(), 0, "a route to %s" % point)
			if route.size() > 0:
				var end: Vector3 = route[route.size() - 1]
				assert_lt(Vector2(end.x, end.z).distance_to(Vector2(point.x, point.z)), 0.5, "the route reaches %s from %s" % [point, base])


func test_opposing_spawns_are_screened_and_the_lane_is_open() -> void:
	var scene: RangeBuilder = await _arena()
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	for blue: Vector3 in LAYOUT.blue_spawns:
		for orange: Vector3 in LAYOUT.orange_spawns:
			var from: Vector3 = ArenaLayout.spawn_position(blue) + Vector3.UP * BLUE_EYE
			var to: Vector3 = ArenaLayout.spawn_position(orange) + Vector3.UP * BOT_EYE
			var ray := PhysicsRayQueryParameters3D.create(from, to, 1)
			assert_false(space.intersect_ray(ray).is_empty(), "no line of sight %s → %s" % [blue, orange])
	var lane := PhysicsRayQueryParameters3D.create(Vector3(19.5, BLUE_EYE, 15.0), Vector3(19.5, BLUE_EYE, -15.0), 1)
	assert_true(space.intersect_ray(lane).is_empty(), "a 30 m sightline down the east lane")


# --- The arena scene ---


func test_the_yard_replaces_the_range() -> void:
	var scene: RangeBuilder = await _arena()
	assert_not_null(scene.arena)
	assert_eq(get_tree().get_nodes_in_group(&"target_dummy").size(), 0, "no range targets")
	assert_eq(get_tree().get_nodes_in_group(RangeBuilder.MARKER_GROUP).size(), 0, "no distance markers")
	assert_eq(get_tree().get_nodes_in_group(ResupplyCrate.GROUP).size(), LAYOUT.resupply_positions.size())
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	var start: Vector3 = ArenaLayout.spawn_position(LAYOUT.blue_spawns[0])
	assert_almost_eq(player.global_position.x, start.x, 0.05)
	assert_almost_eq(player.global_position.z, start.z, 0.05)
	assert_true(player.is_on_floor(), "standing on the arena floor")


func test_the_range_is_unchanged_by_default() -> void:
	var scene := RANGE.instantiate() as RangeBuilder
	add_child_autoqfree(scene)
	await wait_physics_frames(3)
	assert_null(scene.arena)
	assert_gt(get_tree().get_nodes_in_group(&"target_dummy").size(), 0)
	assert_null(get_tree().get_first_node_in_group(ArenaMap.GROUP))


func test_bots_spawn_on_team_spawns_and_move_on_the_arena_mesh() -> void:
	var scene: RangeBuilder = await _arena(5, 2)
	var practice := get_tree().get_first_node_in_group(&"bot_practice") as BotPractice
	var blue_used: Array[Vector3] = []
	for bot: RangeBot in practice.bots:
		assert_eq(bot.arena, scene.arena)
		var spawns: PackedVector3Array = LAYOUT.blue_spawns if bot.team == 0 else LAYOUT.orange_spawns
		var on_spawn: bool = false
		for spawn: Vector3 in spawns:
			on_spawn = on_spawn or Vector2(bot.home.x, bot.home.z).is_equal_approx(Vector2(spawn.x, spawn.y))
		assert_true(on_spawn, "bot %d on a team spawn" % practice.bots.find(bot))
		if bot.team == 0:
			blue_used.append(bot.home)
	assert_false(blue_used.has(ArenaLayout.spawn_position(LAYOUT.blue_spawns[0])), "allies leave the player's spawn free")
	var homes: Array[Vector3] = []
	for bot: RangeBot in practice.bots:
		homes.append(bot.global_position)
	await wait_physics_frames(300)
	var moved: int = 0
	for index: int in practice.bots.size():
		var bot: RangeBot = practice.bots[index]
		if bot.global_position.distance_to(homes[index]) > 1.0:
			moved += 1
		assert_almost_eq(bot.global_position.y, 0.0, 0.01, "stays on the floor")
		assert_lt(absf(bot.global_position.x), LAYOUT.floor_size.x * 0.5)
		assert_lt(absf(bot.global_position.z), LAYOUT.floor_size.y * 0.5)
	assert_gt(moved, 0, "bots patrol and reposition across the arena")


func test_a_bot_engages_the_player_down_the_open_lane() -> void:
	var scene: RangeBuilder = await _arena(1)
	var practice := get_tree().get_first_node_in_group(&"bot_practice") as BotPractice
	practice.set_physics_process(false)
	var bot: RangeBot = practice.bots[0]
	bot.global_position = Vector3(19.5, 0.0, -8.0)
	bot.facing = Vector3.BACK
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	player.teleport(Vector3(19.5, 0.0, 8.0), PI)
	await wait_physics_frames(3)
	for _decision: int in 40:
		bot.decide(practice._health, practice._system)
	assert_gt(bot.shots_fired, 0, "sees and fires at the player 16 m away")


func test_respawn_goes_to_the_blue_spawn_farthest_from_opponents() -> void:
	var scene: RangeBuilder = await _arena(1)
	var practice := get_tree().get_first_node_in_group(&"bot_practice") as BotPractice
	practice.set_physics_process(false)
	practice.bots[0].global_position = Vector3(-6.0, 0.0, 12.0)
	var health := get_tree().get_first_node_in_group(PlayerHealth.GROUP) as PlayerHealth
	assert_true(health.spawn_picker.is_valid())
	var picked: Vector3 = health.spawn_picker.call()
	assert_eq(Vector2(picked.x, picked.y), Vector2(6.0, 14.5), "the far side from the threat")
	practice.bots[0].global_position = Vector3(6.0, 0.0, 12.0)
	picked = health.spawn_picker.call()
	assert_eq(Vector2(picked.x, picked.y), Vector2(-6.0, 14.5))
	health._respawn()
	assert_eq(health.player.global_position, ArenaLayout.spawn_position(picked))
	assert_eq(health.player.yaw, ArenaLayout.spawn_yaw(picked))


func test_seeded_goals_repeat() -> void:
	var map := ArenaMap.new(LAYOUT)
	var first := RandomNumberGenerator.new()
	var second := RandomNumberGenerator.new()
	first.seed = 1701
	second.seed = 1701
	for _pick: int in 10:
		assert_eq(map.patrol_goal(first), map.patrol_goal(second))
		assert_eq(map.reposition_goal(Vector3.ZERO, first), map.reposition_goal(Vector3.ZERO, second))
	map.free()


func test_menu_map_selection_reaches_play_bots_and_matches_but_challenges_keep_targets() -> void:
	var flow := GameFlow.new()
	flow.config_path = "/tmp/gut_map_loadout.cfg"
	add_child_autoqfree(flow)
	var menu := flow.active as MainMenu
	menu.map_picker.select(1)
	menu.map_picker.item_selected.emit(1)
	assert_eq(flow.selected_map, &"yard")
	flow.play()
	await wait_physics_frames(6)
	assert_not_null((flow.active as RangeBuilder).arena)
	flow.show_menu()
	assert_eq((flow.active as MainMenu).map_picker.selected, 1)
	flow.play(null, BotPractice.LEVELS[0])
	await wait_physics_frames(6)
	assert_eq(get_tree().get_nodes_in_group(&"bot_practice").size(), 1)
	assert_not_null((flow.active as RangeBuilder).arena)
	flow.show_menu()
	flow.start_match(MatchScreen.RULES[1])
	await wait_physics_frames(6)
	assert_not_null((flow.active as RangeBuilder).arena)
	flow.show_menu()
	flow.play(ChallengeMenu.RULES[0])
	await wait_physics_frames(6)
	assert_null((flow.active as RangeBuilder).arena)
	assert_eq(flow.selected_map, &"yard", "challenge does not discard map selection")


func _pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		await get_tree().process_frame


func test_map_picker_fits_the_screen_and_accepts_controller_selection() -> void:
	var flow := GameFlow.new()
	flow.config_path = "/tmp/gut_map_picker.cfg"
	add_child_autoqfree(flow)
	await wait_process_frames(2)
	var menu := flow.active as MainMenu
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	add_child_autoqfree(viewport)
	var sized_menu := MainMenu.new()
	sized_menu.config = LoadoutConfig.new()
	viewport.add_child(sized_menu)
	await wait_process_frames(2)
	assert_lte(sized_menu.map_picker.get_global_rect().end.y, 720.0)
	menu.map_picker.grab_focus()
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	assert_eq(flow.selected_map, &"yard")
