extends GutTest

func _flow() -> GameFlow:
	var flow := GameFlow.new()
	add_child_autoqfree(flow)
	return flow

func _session(flow: GameFlow) -> MatchSession:
	for child: Node in flow.active.get_children():
		if child is MatchSession:
			return child
	return null

func _hit(session: MatchSession, spec: ProjectileSpec, target: RangeBot, scored: bool) -> void:
	var system: ProjectileSystem = session.weapons.projectile_system
	var hit := ProjectileHit.new()
	hit.spec = spec
	hit.shot_id = system.begin_damage_event(scored)
	hit.damage = 500
	hit.collider = target.zones[1]
	hit.position = target.zones[1].global_position
	target.receive_hit(hit, TargetSettings.Zone.TORSO)
	system.end_damage_event(hit.shot_id)

func test_survival_intermission_next_wave_resupply_and_loss_return() -> void:
	var flow: GameFlow = _flow()
	(flow.active as MainMenu).modes_requested.emit()
	await wait_process_frames(2)
	assert_true(flow.active is MatchScreen)
	(flow.active as MatchScreen).selected.emit(MatchScreen.RULES[0])
	await wait_physics_frames(6)
	var session: MatchSession = _session(flow)
	assert_false(session.health.invulnerable)
	assert_true(get_tree().get_nodes_in_group(RangeBuilder.MARKER_GROUP).is_empty())
	session.health.vitals.health = 20
	session.weapons.get_current_logic().ammo = 1
	var first: RangeBot = session.practice.bots[0]
	_hit(session, session.weapons.get_current_data().projectile, first, true)
	first.advance(10)
	assert_true(first.state.dead)
	_hit(session, session.weapons.get_current_data().projectile, session.practice.bots[1], true)
	await wait_process_frames(3)
	var screen := flow.active as MatchScreen
	assert_eq(screen.run.phase, MatchState.Phase.INTERMISSION)
	screen.continue_wave.emit()
	await wait_physics_frames(6)
	session = _session(flow)
	assert_eq(session.practice.bots.size(), 4)
	assert_eq(session.health.vitals.health, session.health.settings.max_health)
	assert_eq(session.weapons.get_current_logic().ammo, session.weapons.get_current_data().magazine_size)
	var hit := ProjectileHit.new()
	hit.spec = session.practice.bots[0].round_spec()
	hit.damage = 999
	session.health.receive_hit(hit, TargetSettings.Zone.TORSO)
	await wait_process_frames(3)
	screen = flow.active as MatchScreen
	assert_eq(screen.run.phase, MatchState.Phase.LOST)
	screen.back.emit()
	await wait_process_frames(3)
	assert_true(flow.active is MainMenu)
	assert_true(get_tree().get_nodes_in_group(&"target_dummy").is_empty())

func test_team_members_oppose_each_other_and_score_in_live_scene() -> void:
	var flow: GameFlow = _flow()
	flow.start_match(MatchScreen.RULES[1])
	await wait_physics_frames(6)
	var session: MatchSession = _session(flow)
	var ally: RangeBot = session.practice.bots[0]
	var rival: RangeBot = session.practice.bots[3]
	assert_eq(ally.team, 0)
	assert_eq(rival.team, 1)
	assert_same(session.practice._opponent(ally), rival)
	_hit(session, session.weapons.get_current_data().projectile, ally, true)
	assert_false(ally.state.dead)
	_hit(session, ally.round_spec(), rival, false)
	assert_eq(session.run.blue, 1)
	assert_eq(session.run.kills[1], 1)
	_hit(session, session.practice.bots[4].round_spec(), ally, false)
	assert_eq(session.run.orange, 1)
	var board := flow.active.get_child(-1) as MatchScoreboard
	var toggle := InputEventJoypadButton.new()
	toggle.device = 2
	toggle.button_index = JOY_BUTTON_DPAD_LEFT
	toggle.pressed = true
	Input.parse_input_event(toggle)
	await wait_process_frames(2)
	assert_true(board.expanded)
	toggle.pressed = false
	Input.parse_input_event(toggle)
	await wait_process_frames(1)
	var tab := InputEventKey.new()
	tab.physical_keycode = KEY_TAB
	tab.pressed = true
	Input.parse_input_event(tab)
	await wait_process_frames(2)
	assert_false(board.expanded)
	tab.pressed = false
	Input.parse_input_event(tab)
	await wait_process_frames(1)

func test_ladder_equips_each_weapon_disallows_bypass_and_finishes() -> void:
	var flow: GameFlow = _flow()
	var rule: ModeRule = MatchScreen.RULES[2]
	flow.start_match(rule)
	await wait_physics_frames(6)
	var session: MatchSession = _session(flow)
	var first_spec: ProjectileSpec = session.weapons.get_current_data().projectile
	for i: int in rule.weapons.size():
		var bot: RangeBot = session.practice.bots[i % session.practice.bots.size()]
		if bot.state.dead:
			bot.advance(10)
		if i == 1:
			_hit(session, first_spec, bot, true)
			assert_eq(session.run.rank, 1)
			bot.advance(10)
		assert_same(session.weapons.get_current_data().definition(), rule.weapons[i])
		session.weapons.request_switch_relative(1)
		assert_false(session.weapons.request_primary(BotPractice.EQUIPMENT))
		_hit(session, session.weapons.get_current_data().projectile, bot, true)
	await wait_process_frames(3)
	assert_eq((flow.active as MatchScreen).run.phase, MatchState.Phase.WON)
