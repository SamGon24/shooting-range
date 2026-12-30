class_name GameFlow
extends Node
## Owns screen transitions and the saved selection, outside range simulation.
const RANGE: PackedScene = preload("res://range/range.tscn")
var config: LoadoutConfig
var config_path: String = LoadoutConfig.SAVE_PATH
var settings_path: String = "user://settings.cfg"
var scores_path: String = ChallengeScores.PATH
var selected_map: StringName = &"range"
var active: Node
var _transition: int = 0


func _ready() -> void:
	config = LoadoutConfig.new()
	config.load_from_disk(config_path)
	for argument: String in OS.get_cmdline_user_args():
		if argument == "--map=yard":
			selected_map = &"yard"
	# Existing probe/capture commands remain direct range runs.
	for argument: String in OS.get_cmdline_user_args():
		for mode: ModeRule in MatchScreen.RULES:
			if argument == "--mode=" + String(mode.id):
				start_match(mode)
				return
		for level: BotDifficulty in BotPractice.LEVELS:
			if argument == "--bots=" + level.title.to_lower():
				play(null, level)
				return
		for rule: ChallengeRule in ChallengeMenu.RULES:
			if argument == "--challenge=" + String(rule.id):
				play(rule)
				return
	if wants_range(OS.get_cmdline_user_args()):
		play()
	elif "--armory" in OS.get_cmdline_user_args():
		show_armory()
	else:
		show_menu()


static func wants_range(arguments: PackedStringArray) -> bool:
	for argument: String in arguments:
		if argument.begins_with("--map=") or argument == "--range" or argument == "--perf-probe" or argument.begins_with("--pose=") or argument.begins_with("--hold="):
			return true
	return false


func _clear() -> void:
	_transition += 1
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for action: StringName in [&"fire", &"aim", &"reload", &"jump", &"ui_accept"]:
		Input.action_release(action)
	if active != null:
		remove_child(active)
		active.queue_free()
	active = null


func show_menu(focus_armory: bool = false) -> void:
	_clear()
	var menu := MainMenu.new()
	menu.selected_map = selected_map
	menu.map_selected.connect(func(id: StringName) -> void: selected_map = id)
	menu.config = config
	menu.settings_path = settings_path
	menu.bots_requested.connect(func(level: BotDifficulty) -> void: play.call_deferred(null, level))
	menu.modes_requested.connect(show_modes.call_deferred)
	menu.challenges_requested.connect(show_challenges.call_deferred)
	menu.play_requested.connect(play.call_deferred)
	menu.armory_requested.connect(show_armory.call_deferred)
	menu.quit_requested.connect(_quit.call_deferred)
	active = menu
	add_child(menu)
	if focus_armory:
		menu.armory_button.grab_focus()


## The saved loadout's builds with locked attachments left off for this run.
## The loadout file keeps them, so they return once unlocked.
static func play_builds(selection: LoadoutConfig, progress: ProgressStore) -> Array[WeaponBuild]:
	var builds: Array[WeaponBuild] = [progress.sanitized(selection.get_build(selection.primary)), progress.sanitized(selection.get_build(selection.secondary))]
	return builds


func show_armory() -> void:
	_clear()
	var armory := Armory.new()
	armory.config = config
	armory.save_path = config_path
	armory.saved.connect(_saved.call_deferred)
	armory.cancelled.connect(show_menu.bind(true).call_deferred)
	active = armory
	add_child(armory)


func _saved(selection: LoadoutConfig) -> void:
	config = selection
	show_menu(true)


func show_challenges(result: ChallengeAttempt = null) -> void:
	_clear()
	var screen := ChallengeMenu.new()
	screen.scores = ChallengeScores.new(scores_path)
	screen.result = result
	if result != null:
		screen.save_error = screen.scores.record(result.rule.id, result.score())
		screen.back.connect(show_challenges.call_deferred)
	else:
		screen.back.connect(show_menu.call_deferred)
	screen.selected.connect(play.call_deferred)
	active = screen
	add_child(screen)


func show_modes(run: MatchState = null) -> void:
	_clear()
	var screen := MatchScreen.new()
	screen.run = run
	screen.selected.connect(start_match.call_deferred)
	screen.back.connect(show_menu.call_deferred)
	if run != null and run.phase == MatchState.Phase.INTERMISSION:
		screen.continue_wave.connect(_next_wave.bind(run).call_deferred, CONNECT_ONE_SHOT)
	active = screen
	add_child(screen)


func start_match(mode: ModeRule) -> void:
	play(null, BotPractice.LEVELS[1], MatchState.new(mode))


func _next_wave(run: MatchState) -> void:
	run.next_wave()
	play(null, BotPractice.LEVELS[1], run)


func _end_round(run: MatchState, transition: int) -> void:
	if transition == _transition:
		show_modes(run)


func play(rule: ChallengeRule = null, level: BotDifficulty = null, run: MatchState = null) -> void:
	_clear()
	var transition: int = _transition
	# action_release does not clear just_pressed in the current physics tick.
	# Let two boundaries pass before the player can consume menu activation.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if transition != _transition:
		return
	var range_scene := RANGE.instantiate() as RangeBuilder
	range_scene.weapon_controller.initial_builds = play_builds(config, ProgressStore.new())
	range_scene.pause_menu.settings_path = settings_path
	range_scene.pause_menu.return_to_menu_enabled = true
	range_scene.pause_menu.return_requested.connect(show_menu.call_deferred)
	range_scene.map = selected_map if rule == null else &"range"
	range_scene.bot_practice = level != null
	range_scene.show_distance_markers = run == null
	var health := range_scene.weapon_controller.player.get_node("Health") as PlayerHealth
	if run != null:
		health.follow_range_setting = false
		health.invulnerable = false
		if run.rule.kind == ModeRule.Kind.LADDER:
			range_scene.weapon_controller.initial_builds = [
				WeaponBuild.new(preload("res://weapons/data/halberd_rifle.tres")),
				WeaponBuild.new(preload("res://weapons/data/wayline_pistol.tres"))
			]
	active = range_scene
	add_child(range_scene)
	if run != null:
		health.set_preload_plates(ViewSettings.preload_plates)
	if level != null:
		var practice := BotPractice.new()
		practice.difficulty = level
		for argument: String in OS.get_cmdline_user_args():
			if argument.begins_with("--bot-count="):
				practice.requested_count = argument.get_slice("=", 1).to_int()
		if run != null:
			practice.match_session = true
			practice.requested_count = run.population()
			practice.allied_count = floori(run.population() / 2.0) if run.rule.kind == ModeRule.Kind.TEAMS else 0
			practice.single_life = run.rule.kind == ModeRule.Kind.SURVIVAL
		range_scene.add_child(practice)
		if run != null:
			var session := MatchSession.new()
			session.run = run
			session.practice = practice
			session.health = health
			session.weapons = range_scene.weapon_controller
			session.round_ended.connect(_end_round.bind(run, transition).call_deferred)
			range_scene.add_child(session)
			var board := MatchScoreboard.new()
			board.session = session
			board.expanded = OS.get_cmdline_user_args().has("--scoreboard")
			range_scene.add_child(board)
			(range_scene.get_node("Hud") as Hud).hide_free_range_stats()
	if rule != null:
		var hud := range_scene.get_node("Hud") as Hud
		hud.hide_free_range_stats()
		var overlay := ChallengeHud.new()
		overlay.player = range_scene.weapon_controller.player
		overlay.projectiles = get_tree().get_first_node_in_group(ProjectileSystem.GROUP) as ProjectileSystem
		overlay.attempt = ChallengeAttempt.new(rule)
		var session := get_tree().get_first_node_in_group(ProgressionSession.GROUP) as ProgressionSession
		if session != null:
			# Synchronous, so the XP is on the attempt before the results show.
			overlay.completed.connect(session.award_challenge)
		overlay.completed.connect(show_challenges.call_deferred)
		overlay.retry_requested.connect(play.bind(rule).call_deferred)
		range_scene.add_child(overlay)


func _quit() -> void:
	get_tree().quit()
