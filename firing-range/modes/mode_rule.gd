class_name ModeRule
extends Resource

enum Kind { SURVIVAL, TEAMS, LADDER }

@export var id: StringName
@export var title: String
@export_multiline var objective: String
@export var kind: Kind
@export_range(1, 8) var bot_count := 4
@export var waves := PackedInt32Array()
@export_range(1, 50) var score_limit := 10
@export var weapons: Array[WeaponData] = []
