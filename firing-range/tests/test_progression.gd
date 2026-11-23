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
