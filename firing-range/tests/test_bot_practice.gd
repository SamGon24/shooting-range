extends GutTest

const RANGE: PackedScene = preload("res://range/range.tscn")

func _practice(count: int) -> BotPractice:
	var scene := RANGE.instantiate() as RangeBuilder
	scene.bot_practice = true
	add_child_autoqfree(scene)
	var practice := BotPractice.new()
	practice.requested_count = count
	practice.difficulty = BotPractice.LEVELS[2]
	scene.add_child(practice)
	return practice

func test_cap_stagger_and_baked_route_around_solid_cover() -> void:
	var practice: BotPractice = _practice(99)
	await wait_physics_frames(12)
	assert_eq(practice.bots.size(), 8)
	var first: RangeBot = practice.bots[0]
	var map: RID = first.bay.get_navigation_map()
	var centre: Vector3 = first.bay.global_position
	var route: PackedVector3Array = NavigationServer3D.map_get_path(map, centre + Vector3.BACK * 2, centre + Vector3.FORWARD * 2, true)
	assert_gt(route.size(), 2, "Cover must split the straight route")
	var start: int = first.decisions
	await wait_physics_frames(60)
	assert_between(first.decisions - start, 9, 11)
	assert_between(practice.peak_sight_queries, 1, 2)
	assert_ne(first.global_position, first.home)

func test_actual_bot_round_damages_player_but_never_counts_as_player_fire() -> void:
	var practice: BotPractice = _practice(1)
	var health: PlayerHealth = practice._health
	health.follow_range_setting = false
	health.invulnerable = false
	var start: float = health.vitals.armor + health.vitals.health
	var bot: RangeBot = practice.bots[0]
	await wait_physics_frames(300)
	assert_gt(bot.shots_fired, 0)
	assert_lt(health.vitals.armor + health.vitals.health, start)
	var feedback := get_tree().get_first_node_in_group(RangeFeedback.GROUP) as RangeFeedback
	assert_eq(feedback.stats.shots, 0)
	assert_eq(feedback.stats.hits, 0)

func test_wall_blocks_sight_and_hearing_does_not_authorize_a_shot() -> void:
	var practice: BotPractice = _practice(1)
	practice.set_physics_process(false)
	var bot: RangeBot = practice.bots[0]
	var health: PlayerHealth = practice._health
	bot.global_position = bot.bay.global_position + Vector3.FORWARD * 2
	health.player.global_position = bot.bay.global_position + Vector3.BACK * 4
	bot.hear(bot.global_position + Vector3.RIGHT * 100)
	assert_false(bot.heard)
	bot.hear(health.player.global_position)
	await wait_physics_frames(3)
	for tick: int in 20:
		bot.decide(health, practice._system)
	assert_gt(bot.sight_queries, 0)
	assert_eq(bot.brain.continuous_sight, 0.0)
	assert_eq(bot.shots_fired, 0)

func test_practice_menu_starts_selected_difficulty_and_return_cleans_up_bots() -> void:
	var flow := GameFlow.new()
	add_child_autoqfree(flow)
	var menu := flow.active as MainMenu
	menu._bot_button.pressed.emit()
	var normal := get_viewport().gui_get_focus_owner() as Button
	assert_eq(normal.text, "Normal")
	var accept := InputEventJoypadButton.new()
	accept.button_index = JOY_BUTTON_A
	accept.pressed = true
	Input.parse_input_event(accept)
	await wait_process_frames(2)
	accept.pressed = false
	Input.parse_input_event(accept)
	await wait_physics_frames(6)
	var practice := get_tree().get_first_node_in_group(&"bot_practice") as BotPractice
	assert_not_null(practice)
	if practice != null:
		assert_eq(practice.difficulty.title, "Normal")
		assert_eq(practice.bots.size(), 4)
	flow.show_menu()
	await wait_process_frames(2)
	assert_null(get_tree().get_first_node_in_group(&"bot_practice"))
	assert_eq(get_tree().get_nodes_in_group(&"target_dummy").size(), 0)

func test_kill_disables_bot_decisions_and_restore_starts_a_fresh_life() -> void:
	var practice: BotPractice = _practice(1)
	var bot: RangeBot = practice.bots[0]
	await wait_physics_frames(16)
	var hit := ProjectileHit.new()
	hit.spec = BotPractice.EQUIPMENT.projectile
	hit.damage = 500
	hit.collider = bot.zones[1]
	hit.position = bot.zones[1].global_position
	bot.receive_hit(hit, TargetSettings.Zone.TORSO)
	var decisions: int = bot.decisions
	assert_true(bot.ragdoll.active)
	await wait_physics_frames(12)
	assert_eq(bot.decisions, decisions)
	bot.advance(bot.settings.reset_seconds + 0.1)
	assert_false(bot.state.dead)
	assert_false(bot.ragdoll.active)
	assert_eq(bot.state.remaining_plates(), 1)
	assert_eq(bot.brain.state, BotBrain.State.PATROL)
	assert_eq(bot.global_position, bot.home)
