class_name MatchSession
extends Node

signal changed
signal round_ended
var run: MatchState
var practice: BotPractice
var weapons: WeaponController
var health: PlayerHealth
var _shooters: Dictionary[ProjectileSpec, int] = {}

func _ready() -> void:
	for i: int in practice.bots.size():
		var bot: RangeBot = practice.bots[i]
		var slot := i + 1
		_shooters[bot.round_spec()] = slot
		bot.damaged.connect(_on_bot_damage.bind(bot, slot))
		bot.restored.connect(run.respawn.bind(slot))
	health.died.connect(_on_player_death)
	health.respawned.connect(run.respawn.bind(MatchState.PLAYER))
	if run.weapon() != null:
		weapons.equip_match_weapon(run.weapon())

func _on_bot_damage(hit: ProjectileHit, _zone: TargetSettings.Zone, _amount: float, bot: RangeBot, slot: int) -> void:
	if bot.state.dead:
		_record(slot, hit)

func _on_player_death(hit: ProjectileHit, _zone: TargetSettings.Zone) -> void:
	_record(MatchState.PLAYER, hit)

func _record(victim: int, hit: ProjectileHit) -> void:
	if run.phase != MatchState.Phase.PLAYING or hit.spec == null:
		return
	var scorer: int = _shooters.get(hit.spec, MatchState.UNKNOWN)
	var fired_with: WeaponData
	if weapons.projectile_system.is_scoring_shot(hit.shot_id):
		scorer = MatchState.PLAYER
		var current: WeaponData = weapons.get_current_data()
		if current.projectile == hit.spec:
			fired_with = current.definition()
	var previous_rank := run.rank
	run.elimination(victim, scorer, fired_with)
	if run.rank != previous_rank:
		weapons.equip_match_weapon(run.weapon())
	changed.emit()
	if run.phase != MatchState.Phase.PLAYING:
		round_ended.emit()
