extends GutTest

const SURVIVAL: ModeRule = preload("res://modes/data/survival.tres")
const TEAMS: ModeRule = preload("res://modes/data/teams.tres")
const GUN: ModeRule = preload("res://modes/data/gun_game.tres")

func test_wave_sizes_clear_once_and_last_wave_wins() -> void:
	var run := MatchState.new(SURVIVAL)
	for size: int in [2, 4, 6]:
		assert_eq(run.population(), size)
		for slot: int in range(1, size + 1):
			run.elimination(slot, 0)
			run.elimination(slot, 0)
		if size < 6:
			assert_eq(run.phase, MatchState.Phase.INTERMISSION)
			run.next_wave()
	assert_eq(run.phase, MatchState.Phase.WON)
	assert_eq(run.kills[0], 12)
	run.elimination(0, 1)
	assert_eq(run.deaths[0], 0)
	run = MatchState.new(SURVIVAL)
	run.elimination(0, 1)
	assert_eq(run.phase, MatchState.Phase.LOST)

func test_teammate_kills_contribute_both_sides_can_win() -> void:
	for winner: int in [0, 1]:
		var run := MatchState.new(TEAMS)
		var scorer := 1 if winner == 0 else 4
		var victim := 4 if winner == 0 else 0
		run.elimination(2, 1)
		assert_eq(run.blue, 0)
		for i: int in TEAMS.score_limit:
			run.respawn(victim)
			run.elimination(victim, scorer)
		assert_eq(run.phase, MatchState.Phase.WON if winner == 0 else MatchState.Phase.LOST)
		assert_eq(run.kills[scorer], 10)

func test_ladder_rejects_previous_weapon_and_retains_rank_on_respawn() -> void:
	var run := MatchState.new(GUN)
	for i: int in GUN.weapons.size():
		run.respawn(1)
		run.elimination(1, 0, GUN.weapons[i])
		if i == 0:
			run.respawn(1)
			run.elimination(1, 0, GUN.weapons[0])
			run.elimination(0, 1)
			run.respawn(0)
			assert_eq(run.rank, 1)
	assert_eq(run.phase, MatchState.Phase.WON)
	run = MatchState.new(GUN)
	for i: int in GUN.score_limit:
		run.respawn(0)
		run.elimination(0, 1)
	assert_eq(run.phase, MatchState.Phase.LOST)
