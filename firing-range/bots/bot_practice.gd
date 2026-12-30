class_name BotPractice
extends Node3D

const BAY := preload("res://bots/practice_bay.tscn")
const EQUIPMENT: WeaponData = preload("res://weapons/data/wayline_pistol.tres")
const LIMIT := 8
const LEVELS: Array[BotDifficulty] = [
	preload("res://bots/data/easy.tres"), preload("res://bots/data/normal.tres"), preload("res://bots/data/hard.tres")
]

var difficulty: BotDifficulty = LEVELS[1]
var requested_count := 4
var allied_count := 0
var match_session := false
var single_life := false
var session_seed := 1700
var bots: Array[RangeBot] = []
var peak_sight_queries := 0
var _phase := 0
var _health: PlayerHealth
var _system: ProjectileSystem

func _ready() -> void:
	add_to_group(&"bot_practice")
	_health = get_tree().get_first_node_in_group(PlayerHealth.GROUP) as PlayerHealth
	_system = get_tree().get_first_node_in_group(ProjectileSystem.GROUP) as ProjectileSystem
	var weapons := get_tree().get_first_node_in_group(WeaponController.GROUP) as WeaponController
	weapons.shot_fired.connect(_on_player_attack)
	var arena := get_tree().get_first_node_in_group(ArenaMap.GROUP) as ArenaMap
	if arena != null:
		_place_on_arena(arena)
		return
	for index: int in clampi(requested_count, 1, LIMIT):
		var bay := BAY.instantiate() as NavigationRegion3D
		bay.position = Vector3(-12 + (index % 4) * 8, 0, -13 if index < 4 else -25)
		if allied_count > 0 and index >= allied_count:
			bay.position = Vector3(-12 + (index - allied_count) * 8, 0, -25)
		add_child(bay)
		var bot := RangeBot.new()
		if match_session:
			bot.team = 0 if index < allied_count else 1
			bot.stay_down = single_life
		bot.configure(bay, difficulty, EQUIPMENT, session_seed + index)
		bay.add_child(bot)
		bots.append(bot)

## Arena maps use team spawns instead of bays: Blue allies take the Blue
## spawns after the player's, everyone else the Orange spawns.
func _place_on_arena(arena: ArenaMap) -> void:
	var blue: int = 1
	var orange: int = 0
	for index: int in clampi(requested_count, 1, LIMIT):
		var bot := RangeBot.new()
		if match_session:
			bot.team = 0 if index < allied_count else 1
			bot.stay_down = single_life
		var spawn: Vector3
		if bot.team == 0:
			spawn = arena.spawn(0, blue)
			blue += 1
		else:
			spawn = arena.spawn(1, orange)
			orange += 1
		bot.configure_arena(arena, spawn, difficulty, EQUIPMENT, session_seed + index)
		arena.add_child(bot)
		bots.append(bot)


func _on_player_attack(data: WeaponData) -> void:
	if data.delivery.kind != DeliveryData.Kind.MELEE:
		for bot: RangeBot in bots:
			if bot.team != 0:
				bot.hear(_health.player.global_position)

func _physics_process(_delta: float) -> void:
	# Six 60 Hz ticks per decision. Eight slots require at most two rays/tick.
	var rays := 0
	for index: int in range(_phase, bots.size(), 6):
		var bot: RangeBot = bots[index]
		if bot.state.dead:
			continue
		var before: int = bot.sight_queries
		bot.decide(_health, _system, _opponent(bot) if allied_count > 0 else null)
		rays += bot.sight_queries - before
	peak_sight_queries = maxi(peak_sight_queries, rays)
	_phase = (_phase + 1) % 6

## The player competes for the same nearest-opponent slot as the Blue bots.
## Visibility is still tested once, in the selected bot's existing decision.
func _opponent(bot: RangeBot) -> RangeBot:
	var nearest: RangeBot
	var distance := INF
	var origin := bot.global_position
	if bot.team == 1 and not _health.is_dead():
		distance = origin.distance_squared_to(_health.player.global_position)
	for candidate: RangeBot in bots:
		if candidate.team == bot.team or candidate.state.dead:
			continue
		var candidate_distance: float = origin.distance_squared_to(candidate.global_position)
		if candidate_distance < distance:
			nearest = candidate
			distance = candidate_distance
	return nearest
