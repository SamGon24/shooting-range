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
	for index: int in clampi(requested_count, 1, LIMIT):
		var bay := BAY.instantiate() as NavigationRegion3D
		bay.position = Vector3(-12 + (index % 4) * 8, 0, -13 if index < 4 else -25)
		add_child(bay)
		var bot := RangeBot.new()
		bot.configure(bay, difficulty, EQUIPMENT, session_seed + index)
		bay.add_child(bot)
		bots.append(bot)

func _on_player_attack(data: WeaponData) -> void:
	if data.delivery.kind != DeliveryData.Kind.MELEE:
		for bot: RangeBot in bots:
			bot.hear(_health.player.global_position)

func _physics_process(_delta: float) -> void:
	# Six 60 Hz ticks per decision. Eight slots require at most two rays/tick.
	var rays := 0
	for index: int in range(_phase, bots.size(), 6):
		var bot: RangeBot = bots[index]
		var before: int = bot.sight_queries
		bot.decide(_health, _system)
		rays += bot.sight_queries - before
	peak_sight_queries = maxi(peak_sight_queries, rays)
	_phase = (_phase + 1) % 6
