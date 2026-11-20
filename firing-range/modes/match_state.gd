class_name MatchState
extends RefCounted
## Slot zero is the player. Bot slots are one-based and stable within a round.
enum Phase { PLAYING, INTERMISSION, WON, LOST }
const UNKNOWN := -1
const PLAYER := 0
var rule: ModeRule
var phase := Phase.PLAYING
var wave := 0
var remaining := 0
var rank := 0
var blue := 0
var orange := 0
var kills := PackedInt32Array()
var deaths := PackedInt32Array()
var _down: Dictionary[int, bool] = {}

func _init(selected: ModeRule) -> void:
	rule = selected
	kills.resize(BotPractice.LIMIT + 1)
	deaths.resize(kills.size())
	remaining = population()

func population() -> int:
	return clampi(rule.waves[wave] if rule.kind == ModeRule.Kind.SURVIVAL else rule.bot_count, 1, BotPractice.LIMIT)

func team(slot: int) -> int:
	if slot == PLAYER or (rule.kind == ModeRule.Kind.TEAMS and slot <= floori(population() / 2.0)):
		return 0
	return 1

func weapon() -> WeaponData:
	return rule.weapons[rank] if rule.kind == ModeRule.Kind.LADDER else null

func respawn(slot: int) -> void:
	_down.erase(slot)

func next_wave() -> void:
	if phase == Phase.INTERMISSION:
		wave += 1
		_down.clear()
		remaining = population()
		phase = Phase.PLAYING

## An uncredited death still costs a life. A repeated event for the same life
## cannot change the score, and projectiles arriving after a result are ignored.
func elimination(victim: int, scorer: int, fired_with: WeaponData = null) -> void:
	if phase != Phase.PLAYING or victim < 0 or victim > population() or _down.has(victim):
		return
	_down[victim] = true
	deaths[victim] += 1
	var credited: bool = scorer >= 0 and scorer <= population() and team(scorer) != team(victim)
	if credited:
		kills[scorer] += 1
	match rule.kind:
		ModeRule.Kind.SURVIVAL:
			if victim == PLAYER:
				phase = Phase.LOST
			else:
				remaining -= 1
				if remaining == 0:
					phase = Phase.WON if wave + 1 == rule.waves.size() else Phase.INTERMISSION
		ModeRule.Kind.TEAMS:
			if credited:
				if team(scorer) == 0:
					blue += 1
				else:
					orange += 1
				if maxi(blue, orange) >= rule.score_limit:
					phase = Phase.WON if blue > orange else Phase.LOST
		ModeRule.Kind.LADDER:
			if credited and scorer == PLAYER and fired_with == weapon():
				if rank + 1 == rule.weapons.size():
					phase = Phase.WON
				else:
					rank += 1
			elif deaths[PLAYER] >= rule.score_limit:
				phase = Phase.LOST

func summary() -> String:
	match rule.kind:
		ModeRule.Kind.SURVIVAL:
			return "Wave %d/%d   ·   %d remaining" % [wave + 1, rule.waves.size(), remaining]
		ModeRule.Kind.TEAMS:
			return "Blue %d   ·   Orange %d   ·   First to %d" % [blue, orange, rule.score_limit]
		_:
			return "Weapon %d/%d   ·   %s   ·   %d lives" % [rank + 1, rule.weapons.size(), weapon().display_name, rule.score_limit - deaths[PLAYER]]
