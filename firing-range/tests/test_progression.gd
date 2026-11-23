extends GutTest
## Weapon XP, levels and attachment unlocks, saved to a per-test file.

const PATH: String = "user://test_progress_unit.cfg"
const RIFLE: WeaponData = preload("res://weapons/data/halberd_rifle.tres")
const SMG: WeaponData = preload("res://weapons/data/rill_smg.tres")
const CATALOG: AttachmentCatalog = preload("res://weapons/attachments/data/catalog.tres")
const LONG_BARREL: AttachmentData = preload("res://weapons/attachments/data/long_barrel.tres")
const SHORT_BARREL: AttachmentData = preload("res://weapons/attachments/data/short_barrel.tres")
const SCOPE_8X: AttachmentData = preload("res://weapons/attachments/data/scope_8x.tres")
const RED_DOT: AttachmentData = preload("res://weapons/attachments/data/red_dot.tres")

var _rules: ProgressionRules
var _force_before: bool


func before_each() -> void:
	DirAccess.remove_absolute(PATH)
	_rules = ProgressStore.RULES
	_force_before = ProgressStore.forced_unlock_all()
	ProgressStore.set_forced_unlock_all(false)


func after_each() -> void:
	ProgressStore.set_forced_unlock_all(_force_before)
	DirAccess.remove_absolute(PATH)


# --- Rules ---


func test_levels_follow_the_thresholds() -> void:
	assert_eq(_rules.max_level(), 5)
	assert_eq(_rules.level_for(0), 1)
	assert_eq(_rules.level_for(399), 1)
	assert_eq(_rules.level_for(400), 2)
	assert_eq(_rules.level_for(1999), 3)
	assert_eq(_rules.level_for(3500), 5)
	assert_eq(_rules.level_for(999999), 5, "capped")
	assert_eq(_rules.xp_for_level(3), 1000)
	assert_eq(_rules.xp_for_level(6), -1)


func test_every_slot_has_a_level_one_option_and_every_level_unlocks_something() -> void:
	for slot: int in WeaponTypes.SLOT_NAMES.size():
		var starters: int = 0
		for attachment: AttachmentData in CATALOG.for_slot(slot as WeaponTypes.Slot, WeaponTypes.Class.RIFLE):
			if _rules.unlock_level(attachment) == 1:
				starters += 1
		assert_gt(starters, 0, "%s has an option at level 1" % WeaponTypes.SLOT_NAMES[slot])
	for level: int in range(2, _rules.max_level() + 1):
		var count: int = 0
		for attachment: AttachmentData in CATALOG.choices:
			if _rules.unlock_level(attachment) == level:
				count += 1
		assert_gt(count, 0, "level %d unlocks something" % level)
	for attachment: AttachmentData in CATALOG.choices:
		assert_true(_rules.unlock_levels.has(attachment.id), "%s has an authored unlock level" % attachment.id)


func test_medal_bonuses_match_the_challenge_medal_names() -> void:
	var rule := ChallengeRule.new()
	rule.medals = Vector3i(10, 20, 30)
	assert_eq(_rules.medal_bonus(rule.medal(30)), 400)
	assert_eq(_rules.medal_bonus(rule.medal(20)), 200)
	assert_eq(_rules.medal_bonus(rule.medal(10)), 100)
	assert_eq(_rules.medal_bonus(rule.medal(0)), 0)


# --- Store ---


func test_xp_is_per_weapon_and_survives_a_reload() -> void:
	var store := ProgressStore.new(PATH)
	assert_eq(store.xp(RIFLE), 0)
	assert_eq(store.level(RIFLE), 1)
	store.add_xp(RIFLE, 450)
	store.add_xp(SMG, 50)
	var reloaded := ProgressStore.new(PATH)
	assert_eq(reloaded.xp(RIFLE), 450)
	assert_eq(reloaded.level(RIFLE), 2)
	assert_eq(reloaded.xp(SMG), 50)
	assert_eq(reloaded.xp_to_next(RIFLE), 550)


func test_a_built_weapon_shares_its_base_weapon_xp() -> void:
	var store := ProgressStore.new(PATH)
	var build := WeaponBuild.new(RIFLE)
	build.set_attachment(WeaponTypes.Slot.BARREL, SHORT_BARREL)
	store.add_xp(build.get_stats(), 120)
	assert_eq(store.xp(RIFLE), 120, "fitted stats count for the base weapon")


func test_attachments_unlock_with_the_weapon_level() -> void:
	var store := ProgressStore.new(PATH)
	assert_true(store.is_unlocked(RIFLE, SHORT_BARREL), "level 1 option")
	assert_true(store.is_unlocked(RIFLE, RED_DOT))
	assert_false(store.is_unlocked(RIFLE, LONG_BARREL), "needs level 3")
	assert_true(store.is_unlocked(RIFLE, null), "no attachment is always allowed")
	var unlocked: Array[AttachmentData] = store.add_xp(RIFLE, 1000, CATALOG)
	assert_eq(store.level(RIFLE), 3)
	assert_true(unlocked.has(LONG_BARREL), "reported as newly unlocked")
	assert_false(unlocked.has(SHORT_BARREL), "already had it")
	assert_false(unlocked.has(SCOPE_8X), "level 5")
	assert_true(store.is_unlocked(RIFLE, LONG_BARREL))
	assert_false(store.is_unlocked(SMG, LONG_BARREL), "levels are per weapon")


func test_unlock_all_is_saved_and_the_force_flag_is_not() -> void:
	var store := ProgressStore.new(PATH)
	store.set_unlock_all(true)
	assert_true(ProgressStore.new(PATH).is_unlocked(RIFLE, SCOPE_8X))
	store.set_unlock_all(false)
	assert_false(ProgressStore.new(PATH).is_unlocked(RIFLE, SCOPE_8X))
	ProgressStore.set_forced_unlock_all(true)
	assert_true(ProgressStore.new(PATH).is_unlocked(RIFLE, SCOPE_8X))
	ProgressStore.set_forced_unlock_all(false)
	assert_false(ProgressStore.new(PATH).unlock_all(), "forcing never wrote the file")


func test_sanitized_build_drops_only_locked_attachments() -> void:
	var store := ProgressStore.new(PATH)
	var build := WeaponBuild.new(RIFLE)
	build.set_attachment(WeaponTypes.Slot.BARREL, LONG_BARREL)
	build.set_attachment(WeaponTypes.Slot.OPTIC, RED_DOT)
	var clean: WeaponBuild = store.sanitized(build)
	assert_null(clean.get_attachment(WeaponTypes.Slot.BARREL), "locked long barrel removed")
	assert_eq(clean.get_attachment(WeaponTypes.Slot.OPTIC), RED_DOT, "unlocked red dot kept")
	assert_eq(build.get_attachment(WeaponTypes.Slot.BARREL), LONG_BARREL, "the original build is untouched")


func test_bad_or_foreign_files_are_ignored() -> void:
	var file := ConfigFile.new()
	file.set_value("format", "version", 99)
	file.set_value("xp", RIFLE.resource_path, 5000)
	file.save(PATH)
	assert_eq(ProgressStore.new(PATH).xp(RIFLE), 0, "unknown version")
	file.set_value("format", "version", 1)
	file.set_value("xp", RIFLE.resource_path, "lots")
	file.save(PATH)
	assert_eq(ProgressStore.new(PATH).xp(RIFLE), 0, "non-integer XP")


# --- Earning XP in play ---


const RANGE: PackedScene = preload("res://range/range.tscn")


func _range() -> Array:
	var scene := RANGE.instantiate() as RangeBuilder
	add_child_autoqfree(scene)
	await wait_physics_frames(4)
	var session := get_tree().get_first_node_in_group(ProgressionSession.GROUP) as ProgressionSession
	session.store = ProgressStore.new(PATH)
	var weapons := get_tree().get_first_node_in_group(WeaponController.GROUP) as WeaponController
	var system := get_tree().get_first_node_in_group(ProjectileSystem.GROUP) as ProjectileSystem
	return [scene, session, weapons, system]


## A killing hit from the player's current weapon (an open scoring shot).
func _player_kill(target: TargetDummy, weapons: WeaponController, system: ProjectileSystem, zone: TargetSettings.Zone) -> void:
	var shot: int = system.begin_damage_event(true)
	var hit := ProjectileHit.new()
	hit.shot_id = shot
	hit.spec = weapons.get_current_data().projectile
	hit.damage = 5000.0
	target.receive_hit(hit, zone)
	system.end_damage_event(shot)


func test_dummy_kills_credit_the_weapon_that_fired() -> void:
	var parts: Array = await _range()
	var session: ProgressionSession = parts[1]
	var weapons: WeaponController = parts[2]
	var system: ProjectileSystem = parts[3]
	var awards: Array[int] = []
	session.xp_awarded.connect(func(_d: WeaponData, amount: int, _r: String) -> void: awards.append(amount))
	var dummy := get_tree().get_first_node_in_group(&"target_dummy") as TargetDummy
	_player_kill(dummy, weapons, system, TargetSettings.Zone.TORSO)
	assert_eq(awards, [_rules.dummy_kill_xp] as Array[int])
	assert_eq(session.store.xp(weapons.get_current_data().definition()), _rules.dummy_kill_xp)
	assert_eq(ProgressStore.new(PATH).xp(weapons.get_current_data().definition()), _rules.dummy_kill_xp, "saved at once")
	var extra := ProjectileHit.new()
	extra.shot_id = system.begin_damage_event(true)
	extra.spec = weapons.get_current_data().projectile
	extra.damage = 50.0
	dummy.receive_hit(extra, TargetSettings.Zone.TORSO)
	assert_eq(awards.size(), 1, "a down target can't be killed twice")


func test_non_player_and_weaponless_kills_earn_nothing() -> void:
	var parts: Array = await _range()
	var session: ProgressionSession = parts[1]
	var system: ProjectileSystem = parts[3]
	var awards: Array[int] = []
	session.xp_awarded.connect(func(_d: WeaponData, amount: int, _r: String) -> void: awards.append(amount))
	var dummies: Array[Node] = get_tree().get_nodes_in_group(&"target_dummy")
	var bot_round := ProjectileHit.new()
	bot_round.shot_id = system.begin_damage_event(false)
	bot_round.spec = (load("res://weapons/data/wayline_pistol.tres") as WeaponData).projectile.duplicate() as ProjectileSpec
	bot_round.damage = 5000.0
	(dummies[0] as TargetDummy).receive_hit(bot_round, TargetSettings.Zone.TORSO)
	var frag := ProjectileHit.new()
	frag.shot_id = system.begin_damage_event(true)
	frag.spec = ProjectileSpec.new()
	frag.damage = 5000.0
	(dummies[1] as TargetDummy).receive_hit(frag, TargetSettings.Zone.TORSO)
	assert_eq(awards.size(), 0, "non-scoring rounds and grenade splash credit no weapon")


func test_bot_eliminations_and_headshots() -> void:
	var parts: Array = await _range()
	var scene: RangeBuilder = parts[0]
	var session: ProgressionSession = parts[1]
	var weapons: WeaponController = parts[2]
	var system: ProjectileSystem = parts[3]
	var practice := BotPractice.new()
	practice.requested_count = 2
	scene.add_child(practice)
	practice.set_physics_process(false)
	await wait_physics_frames(3)
	var awards: Array[int] = []
	session.xp_awarded.connect(func(_d: WeaponData, amount: int, _r: String) -> void: awards.append(amount))
	_player_kill(practice.bots[0], weapons, system, TargetSettings.Zone.TORSO)
	_player_kill(practice.bots[1], weapons, system, TargetSettings.Zone.HEAD)
	assert_eq(awards, [_rules.kill_xp, _rules.kill_xp + _rules.headshot_bonus_xp] as Array[int])


func test_level_up_reports_new_unlocks() -> void:
	var parts: Array = await _range()
	var session: ProgressionSession = parts[1]
	var weapons: WeaponController = parts[2]
	var levels: Array[int] = []
	var unlocked: Array[AttachmentData] = []
	session.leveled_up.connect(func(_d: WeaponData, level: int, list: Array[AttachmentData]) -> void:
		levels.append(level)
		unlocked.append_array(list))
	var definition: WeaponData = weapons.get_current_data().definition()
	session.award(definition, 399, "test")
	assert_eq(levels.size(), 0)
	session.award(definition, 1, "test")
	assert_eq(levels, [2] as Array[int])
	assert_true(unlocked.has(preload("res://weapons/attachments/data/ported.tres")), "a level 2 unlock")
	var hud := scene_hud(parts[0])
	await wait_process_frames(2)
	assert_string_contains(" ".join(hud.xp_toast.get_lines()), "LEVEL 2")


func scene_hud(scene: Node) -> Hud:
	return scene.get_node("Hud") as Hud


func test_challenge_xp_goes_to_the_most_used_weapon_with_the_medal_bonus() -> void:
	var parts: Array = await _range()
	var session: ProgressionSession = parts[1]
	var weapons: WeaponController = parts[2]
	var primary: WeaponData = weapons.get_logic(0).data
	var secondary: WeaponData = weapons.get_logic(1).data
	for _shot: int in 3:
		weapons.shot_fired.emit(secondary)
	weapons.shot_fired.emit(primary)
	var rule := ChallengeRule.new()
	rule.medals = Vector3i(1, 2, 3)
	rule.shots_allowed = 0
	var attempt := ChallengeAttempt.new(rule)
	attempt.hits = 2
	session.award_challenge(attempt)
	var expected: int = _rules.challenge_xp + _rules.medal_bonus("Silver")
	assert_eq(attempt.xp_award, expected)
	assert_eq(attempt.xp_weapon, secondary.definition().display_name)
	assert_eq(session.store.xp(secondary.definition()), expected)
	assert_eq(session.store.xp(primary.definition()), 0)


func test_perf_probe_runs_award_nothing() -> void:
	var parts: Array = await _range()
	var session: ProgressionSession = parts[1]
	var weapons: WeaponController = parts[2]
	session.awarding = false
	session.award(weapons.get_current_data().definition(), 500, "test")
	assert_eq(session.store.xp(weapons.get_current_data().definition()), 0)


# --- Locks ---


func test_locked_attachments_cannot_be_fitted_in_play_until_unlocked() -> void:
	var parts: Array = await _range()
	var session: ProgressionSession = parts[1]
	var weapons: WeaponController = parts[2]
	weapons.request_primary(RIFLE)
	await wait_physics_frames(60)
	assert_eq(weapons.get_current_data().definition(), RIFLE)
	assert_false(weapons.request_attachment(WeaponTypes.Slot.BARREL, LONG_BARREL), "level 3 barrel locked at level 1")
	assert_true(weapons.request_attachment(WeaponTypes.Slot.BARREL, SHORT_BARREL), "level 1 barrel allowed")
	assert_true(weapons.request_attachment(WeaponTypes.Slot.BARREL, null), "removing is always allowed")
	session.award(RIFLE, 1000, "test")
	assert_true(weapons.request_attachment(WeaponTypes.Slot.BARREL, LONG_BARREL), "unlocked mid-session")


func test_debug_cycling_skips_locked_attachments() -> void:
	var parts: Array = await _range()
	var weapons: WeaponController = parts[2]
	weapons.request_primary(RIFLE)
	await wait_physics_frames(60)
	var debug := get_tree().get_first_node_in_group(&"attachment_debug")
	if debug == null:
		debug = get_tree().root.find_child("AttachmentDebug", true, false)
	var seen: Array[AttachmentData] = []
	for _press: int in 4:
		debug.call("cycle", WeaponTypes.Slot.BARREL)
		await wait_physics_frames(2)
		seen.append(weapons.get_requested_attachment(WeaponTypes.Slot.BARREL))
	assert_true(seen.has(SHORT_BARREL))
	assert_false(seen.has(LONG_BARREL), "locked barrels never come up")
	assert_true(seen.has(null), "the cycle still returns to none")


func test_play_builds_leave_locked_attachments_off_but_keep_the_loadout() -> void:
	var config := LoadoutConfig.new()
	config.select(WeaponTypes.Role.PRIMARY, RIFLE)
	config.set_attachment(RIFLE, WeaponTypes.Slot.BARREL, LONG_BARREL)
	config.set_attachment(RIFLE, WeaponTypes.Slot.OPTIC, RED_DOT)
	var builds: Array[WeaponBuild] = GameFlow.play_builds(config, ProgressStore.new(PATH))
	assert_null(builds[0].get_attachment(WeaponTypes.Slot.BARREL))
	assert_eq(builds[0].get_attachment(WeaponTypes.Slot.OPTIC), RED_DOT)
	assert_eq(config.get_build(RIFLE).get_attachment(WeaponTypes.Slot.BARREL), LONG_BARREL, "the saved choice is kept")
	ProgressStore.new(PATH).add_xp(RIFLE, 1000)
	builds = GameFlow.play_builds(config, ProgressStore.new(PATH))
	assert_eq(builds[0].get_attachment(WeaponTypes.Slot.BARREL), LONG_BARREL, "returns once unlocked")


func _armory() -> Armory:
	var config := LoadoutConfig.new()
	config.select(WeaponTypes.Role.PRIMARY, RIFLE)
	config.set_attachment(RIFLE, WeaponTypes.Slot.BARREL, LONG_BARREL)
	var armory := Armory.new()
	armory.config = config
	armory.progress = ProgressStore.new(PATH)
	armory.save_path = "user://test_progress_loadout.cfg"
	add_child_autoqfree(armory)
	return armory


func _item(picker: OptionButton, attachment: AttachmentData) -> int:
	for index: int in picker.item_count:
		if picker.get_item_metadata(index) == attachment:
			return index
	return -1


func test_armory_shows_level_locks_and_unlock_all() -> void:
	ProgressStore.new(PATH).add_xp(RIFLE, 450)
	var armory: Armory = _armory()
	await wait_process_frames(2)
	assert_eq(armory.level_text(RIFLE), "Level 2   ·   450 XP   ·   550 to level 3")
	var barrels: OptionButton = armory.attachment_pickers[WeaponTypes.Slot.BARREL]
	var long_index: int = _item(barrels, LONG_BARREL)
	assert_true(barrels.is_item_disabled(long_index), "locked shown disabled")
	assert_string_contains(barrels.get_item_text(long_index), "Lv 3")
	assert_false(barrels.is_item_disabled(_item(barrels, SHORT_BARREL)))
	assert_eq(barrels.selected, long_index, "a saved locked choice still shows as fitted")
	assert_false(armory.set_attachment(WeaponTypes.Slot.OPTIC, SCOPE_8X), "can't pick a locked optic")
	assert_true(armory.set_attachment(WeaponTypes.Slot.OPTIC, RED_DOT))
	armory.set_unlock_all(true)
	assert_true(ProgressStore.new(PATH).unlock_all(), "saved at once")
	assert_false(armory.attachment_pickers[WeaponTypes.Slot.BARREL].is_item_disabled(_item(armory.attachment_pickers[WeaponTypes.Slot.BARREL], LONG_BARREL)))
	assert_true(armory.set_attachment(WeaponTypes.Slot.OPTIC, SCOPE_8X), "unlock all allows everything")
	assert_true(armory.unlock_all_toggle.button_pressed)
	DirAccess.remove_absolute("user://test_progress_loadout.cfg")


func test_max_level_text() -> void:
	ProgressStore.new(PATH).add_xp(RIFLE, 9999)
	var armory: Armory = _armory()
	await wait_process_frames(1)
	assert_eq(armory.level_text(RIFLE), "Level 5   ·   9999 XP   ·   max level")
