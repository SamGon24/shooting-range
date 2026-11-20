class_name BotBrain
extends RefCounted

enum State { PATROL, ENGAGE, TAKE_COVER, REPOSITION, RELOAD }
const THINK_SECONDS := 0.1
const SIGHT_RANGE := 45.0
const HEARING_RANGE := 32.0
const CONE_COS := 0.5

var state := State.PATROL
var continuous_sight := 0.0
var ammo: int
var elapsed := 0.0
var cooldown := 0.0
var difficulty: BotDifficulty
var weapon: WeaponData
var rng := RandomNumberGenerator.new()

func _init(level: BotDifficulty, equipment: WeaponData, bot_seed: int) -> void:
	difficulty = level
	weapon = equipment
	rng.seed = bot_seed
	ammo = weapon.magazine_size

static func in_view(forward: Vector3, offset: Vector3) -> bool:
	return offset.length_squared() <= SIGHT_RANGE * SIGHT_RANGE and forward.dot(offset.normalized()) >= CONE_COS

func enter(next: State) -> void:
	state = next
	elapsed = 0.0

## One 10 Hz decision. The caller supplies only in-game perception events.
func think(seen: bool, heard: bool, arrived: bool) -> bool:
	elapsed += THINK_SECONDS
	cooldown = maxf(0.0, cooldown - THINK_SECONDS)
	continuous_sight = continuous_sight + THINK_SECONDS if seen else 0.0
	match state:
		State.RELOAD:
			if elapsed >= weapon.reload_empty_time:
				ammo = weapon.magazine_size
				enter(State.REPOSITION)
		State.TAKE_COVER:
			if arrived or elapsed >= 4.0:
				enter(State.RELOAD if ammo == 0 else State.REPOSITION)
		State.ENGAGE:
			if not seen:
				enter(State.REPOSITION)
			elif ammo == 0 or elapsed >= 3.0:
				enter(State.TAKE_COVER)
			elif cooldown <= 0.00001:
				cooldown = maxf(60.0 / weapon.rounds_per_minute, difficulty.reaction_seconds)
				ammo -= 1
				return true
		State.PATROL, State.REPOSITION:
			var ready: bool = state == State.PATROL or arrived or elapsed >= 2.0
			if ready and seen and continuous_sight >= difficulty.reaction_seconds:
				enter(State.ENGAGE)
			elif heard and state == State.PATROL:
				enter(State.REPOSITION)
			elif state == State.REPOSITION and arrived:
				enter(State.PATROL)
	return false

func aim_offset() -> Vector2:
	var radius: float = lerpf(difficulty.initial_error, difficulty.settled_error, minf(continuous_sight / 2.0, 1.0))
	return Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * radius
