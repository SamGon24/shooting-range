extends GutTest

const NORMAL: BotDifficulty = preload("res://bots/data/normal.tres")
const PISTOL: WeaponData = preload("res://weapons/data/wayline_pistol.tres")

func test_cone_and_distance_reject_out_of_view_avatar() -> void:
	assert_true(BotBrain.in_view(Vector3.BACK, Vector3.BACK * 20))
	assert_false(BotBrain.in_view(Vector3.BACK, Vector3.FORWARD))
	assert_false(BotBrain.in_view(Vector3.BACK, Vector3.RIGHT))
	assert_false(BotBrain.in_view(Vector3.BACK, Vector3.BACK * 46))

func test_sound_investigation_sight_loss_cover_and_reload() -> void:
	var brain := BotBrain.new(NORMAL, PISTOL, 8)
	assert_false(brain.think(false, true, false))
	assert_eq(brain.state, BotBrain.State.REPOSITION)
	for tick: int in 6:
		assert_false(brain.think(true, false, false))
	assert_ne(brain.state, BotBrain.State.ENGAGE)
	brain.think(false, false, true)
	assert_eq(brain.state, BotBrain.State.PATROL)
	for tick: int in 8:
		brain.think(true, false, false)
	assert_eq(brain.state, BotBrain.State.ENGAGE)
	brain.ammo = 1
	brain.cooldown = 0
	assert_true(brain.think(true, false, false))
	brain.think(true, false, false)
	assert_eq(brain.state, BotBrain.State.TAKE_COVER)
	brain.think(false, false, true)
	assert_eq(brain.state, BotBrain.State.RELOAD)
	for tick: int in ceili(PISTOL.reload_empty_time * 10):
		assert_false(brain.think(false, false, false))
	assert_eq(brain.state, BotBrain.State.REPOSITION)
	assert_eq(brain.ammo, PISTOL.magazine_size)

func test_seed_repeats_and_continuous_visibility_reduces_error() -> void:
	var first := BotBrain.new(NORMAL, PISTOL, 321)
	var repeat := BotBrain.new(NORMAL, PISTOL, 321)
	for i: int in 24:
		assert_eq(first.aim_offset(), repeat.aim_offset())
	first.continuous_sight = 2
	assert_lt(first.aim_offset().length(), repeat.aim_offset().length())
