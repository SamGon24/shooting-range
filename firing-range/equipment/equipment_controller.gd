class_name EquipmentController
extends Node
## The player's lethal and tactical slots. Press to take a grenade in hand,
## release to throw. A cookable grenade's fuse starts on the press, so
## holding it cooks it; holding past the fuse sets it off in hand. While a
## grenade is in hand (and briefly after a throw) the weapon can't fire or
## aim, and no plate can go in.

signal changed
signal cook_started(slot: EquipmentData.Slot)
signal thrown(slot: EquipmentData.Slot, data: EquipmentData)

const GROUP: StringName = &"equipment_controller"
const ACTIONS: Array[StringName] = [&"throw_lethal", &"throw_tactical"]
## Hand offset from the gameplay eye, in aim space (right, up, forward).
const HAND_OFFSET: Vector3 = Vector3(0.15, -0.1, 0.4)

@export var player: PlayerController
@export var weapons: WeaponController
@export var health: PlayerHealth
@export var lethal: EquipmentData
@export var tactical: EquipmentData

var counts: PackedInt32Array = PackedInt32Array([0, 0])
## Slot in hand, or -1.
var holding: int = -1
## Seconds the grenade in hand has been cooking (0 for a flash).
var cook_elapsed: float = 0.0
var recovery_left: float = 0.0

var _pressed: PackedByteArray = PackedByteArray([0, 0])


func _ready() -> void:
	add_to_group(GROUP)
	# Before the weapons tick, so a grenade press blocks fire on that tick.
	process_physics_priority = -1
	restock()
	if health != null:
		health.respawned.connect(restock)
		health.died.connect(_on_died.unbind(2))


func get_data(slot: int) -> EquipmentData:
	return lethal if slot == EquipmentData.Slot.LETHAL else tactical


func capacity(slot: int) -> int:
	var data: EquipmentData = get_data(slot)
	return data.capacity if data != null else 0


## Refills both slots. Returns true if anything was missing.
func restock() -> bool:
	var missing: bool = false
	for slot: int in 2:
		if counts[slot] < capacity(slot):
			missing = true
		counts[slot] = capacity(slot)
	changed.emit()
	return missing


func is_full() -> bool:
	return counts[0] >= capacity(0) and counts[1] >= capacity(1)


func is_busy() -> bool:
	return holding >= 0 or recovery_left > 0.0


## Seconds left on the fuse of the grenade in hand, or 0.
func fuse_left_in_hand() -> float:
	if holding < 0:
		return 0.0
	var data: EquipmentData = get_data(holding)
	return data.fuse_seconds - (cook_elapsed if data.cookable else 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	for slot: int in 2:
		if event.is_action_pressed(ACTIONS[slot]):
			_pressed[slot] = 1


func _physics_process(delta: float) -> void:
	var pressed: Array[bool] = [false, false]
	for slot: int in 2:
		pressed[slot] = _pressed[slot] == 1 or Input.is_action_just_pressed(ACTIONS[slot])
		_pressed[slot] = 0
	tick(delta, pressed, [Input.is_action_pressed(ACTIONS[0]), Input.is_action_pressed(ACTIONS[1])])


## One fixed tick. Tests drive it directly with `pressed` and `held` per slot.
func tick(delta: float, pressed: Array[bool], held: Array[bool]) -> void:
	recovery_left = maxf(recovery_left - delta, 0.0)
	if holding >= 0:
		var data: EquipmentData = get_data(holding)
		if data.cookable:
			cook_elapsed += delta
		if data.cookable and cook_elapsed >= data.fuse_seconds - 0.00001:
			_release(Vector3.ZERO)
		elif not held[holding]:
			_release(ThrowMath.launch_velocity(player.get_aim_basis(), data, player.velocity))
	else:
		for slot: int in 2:
			if pressed[slot] and _can_start(slot):
				holding = slot
				cook_elapsed = 0.0
				cook_started.emit(slot)
				break
	if weapons != null:
		weapons.hands_busy = is_busy()


func _can_start(slot: int) -> bool:
	if counts[slot] <= 0 or recovery_left > 0.0 or get_data(slot) == null:
		return false
	if health != null and (health.is_dead() or health.plating):
		return false
	return weapons == null or weapons.hands_free()


func hand_position() -> Vector3:
	var aim: Basis = player.get_aim_basis()
	return player.get_eye_position() + aim.x * HAND_OFFSET.x + aim.y * HAND_OFFSET.y - aim.z * HAND_OFFSET.z


## Lets go of the grenade in hand with `velocity` (zero drops it).
func _release(velocity: Vector3) -> void:
	var slot: int = holding
	var data: EquipmentData = get_data(slot)
	var fuse: float = fuse_left_in_hand()
	holding = -1
	cook_elapsed = 0.0
	recovery_left = data.recovery_seconds
	counts[slot] -= 1
	var grenades := get_tree().get_first_node_in_group(GrenadeSystem.GROUP) as GrenadeSystem
	if grenades != null:
		var shot_id: int = -1
		var system := get_tree().get_first_node_in_group(ProjectileSystem.GROUP) as ProjectileSystem
		if data.explosion != null and system != null:
			# A frag counts as one shot in the range stats, like a rocket.
			shot_id = system.begin_damage_event(true)
		grenades.throw(hand_position(), velocity, data, fuse, shot_id, weapons.get_guard_rid() if weapons != null else RID())
	thrown.emit(slot, data)
	changed.emit()


func _on_died() -> void:
	if holding < 0:
		return
	if get_data(holding).cookable and cook_elapsed > 0.0:
		# A cooking grenade can't be put back: it drops at your feet.
		_release(Vector3.ZERO)
	else:
		holding = -1
		cook_elapsed = 0.0
	if weapons != null:
		weapons.hands_busy = false
