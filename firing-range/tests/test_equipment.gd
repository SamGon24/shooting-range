extends GutTest
## The player's lethal and tactical slots in the real player scene: cooking,
## throwing, counts, hands-busy rules, respawn and the controller mapping.

const PLAYER_SCENE: PackedScene = preload("res://player/player.tscn")
const ACTIONS: Array[StringName] = [&"throw_lethal", &"throw_tactical", &"fire", &"aim", &"apply_plate"]

var _world: Node3D
var _player: PlayerController
var _equipment: EquipmentController
var _weapons: WeaponController
var _health: PlayerHealth
var _projectiles: ProjectileSystem
var _grenades: GrenadeSystem
var _thrown: Array[int] = []
var _detonations: Array[Vector3] = []


func before_each() -> void:
	_thrown.clear()
	_detonations.clear()
	_world = Node3D.new()
	add_child_autofree(_world)
	var floor_body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(200.0, 1.0, 200.0)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	floor_body.add_child(collider)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_world.add_child(floor_body)
	_projectiles = ProjectileSystem.new()
	_world.add_child(_projectiles)
	_world.add_child(ExplosionSystem.new())
	_world.add_child(TargetHits.new())
	_grenades = GrenadeSystem.new()
	_world.add_child(_grenades)
	_grenades.thrown.connect(func(slot: int) -> void: _thrown.append(slot))
	_grenades.detonated.connect(func(point: Vector3, _data: EquipmentData) -> void: _detonations.append(point))
	_player = PLAYER_SCENE.instantiate() as PlayerController
	(_player.get_node("Weapons") as WeaponController).loadout_definition = preload("res://tests/fixtures/mvp_loadout.tres")
	_world.add_child(_player)
	_equipment = _player.get_node("Equipment") as EquipmentController
	_weapons = _player.get_node("Weapons") as WeaponController
	_health = _player.get_node("Health") as PlayerHealth
	await wait_physics_frames(5)


func after_each() -> void:
	for action: StringName in ACTIONS:
		Input.action_release(action)


func _tap(action: StringName, held_frames: int = 1) -> void:
	Input.action_press(action)
	await wait_physics_frames(held_frames)
	Input.action_release(action)
	await wait_physics_frames(1)


func test_slots_start_full_with_the_authored_grenades() -> void:
	assert_eq(_equipment.lethal.slot, EquipmentData.Slot.LETHAL)
	assert_eq(_equipment.tactical.slot, EquipmentData.Slot.TACTICAL)
	assert_not_null(_equipment.lethal.explosion, "the lethal slot holds a frag")
	assert_not_null(_equipment.tactical.flash, "the tactical slot holds a flash")
	assert_eq(_equipment.counts[0], _equipment.lethal.capacity)
	assert_eq(_equipment.counts[1], _equipment.tactical.capacity)


func test_tap_throws_one_frag_counted_as_one_shot() -> void:
	var shots: Array[int] = []
	_projectiles.shot_started.connect(func(id: int) -> void: shots.append(id))
	await _tap(&"throw_lethal")
	assert_eq(_thrown.size(), 1)
	assert_eq(_equipment.counts[0], _equipment.lethal.capacity - 1)
	assert_eq(shots.size(), 1, "one throw is one shot in the range stats")
	var slot: int = _thrown[0]
	assert_lt(_grenades.get_slot_velocity(slot).z, 0.0, "thrown where the player looks (-Z)")


func test_cooking_shortens_the_fuse_by_the_time_held() -> void:
	Input.action_press(&"throw_lethal")
	await wait_physics_frames(60)
	assert_eq(_equipment.holding, EquipmentData.Slot.LETHAL)
	assert_almost_eq(_equipment.fuse_left_in_hand(), _equipment.lethal.fuse_seconds - 1.0, 0.04)
	Input.action_release(&"throw_lethal")
	await wait_physics_frames(1)
	assert_eq(_thrown.size(), 1)
	assert_almost_eq(_grenades.get_fuse_left(_thrown[0]), _equipment.lethal.fuse_seconds - 1.0, 0.06, "the cooked time is gone")


func test_holding_past_the_fuse_goes_off_in_hand() -> void:
	_health.follow_range_setting = false
	_health.invulnerable = true
	Input.action_press(&"throw_lethal")
	await wait_physics_frames(roundi(_equipment.lethal.fuse_seconds * 60.0) + 3)
	assert_eq(_detonations.size(), 1, "overcooked")
	assert_lt(_detonations[0].distance_to(_player.get_eye_position()), 1.0, "at the hand")
	assert_eq(_equipment.holding, -1)
	assert_eq(_equipment.counts[0], _equipment.lethal.capacity - 1, "the grenade is used")


func test_flash_does_not_cook() -> void:
	Input.action_press(&"throw_tactical")
	await wait_physics_frames(120)
	assert_eq(_equipment.holding, EquipmentData.Slot.TACTICAL)
	assert_eq(_equipment.fuse_left_in_hand(), _equipment.tactical.fuse_seconds)
	Input.action_release(&"throw_tactical")
	await wait_physics_frames(1)
	# Within a few ticks of flight of the full fuse, not two seconds short.
	assert_almost_eq(_grenades.get_fuse_left(_thrown[0]), _equipment.tactical.fuse_seconds, 0.06, "full fuse after holding")


func test_empty_slot_throws_nothing() -> void:
	for _throw: int in _equipment.lethal.capacity:
		await _tap(&"throw_lethal")
		await wait_physics_frames(ceili(_equipment.lethal.recovery_seconds * 60.0) + 1)
	assert_eq(_equipment.counts[0], 0)
	await _tap(&"throw_lethal")
	assert_eq(_thrown.size(), _equipment.lethal.capacity, "no extra grenade")


func test_grenade_in_hand_blocks_firing_aiming_and_plating() -> void:
	watch_signals(_weapons)
	_health.vitals.armor = 0.0
	Input.action_press(&"throw_lethal")
	await wait_physics_frames(2)
	Input.action_press(&"fire")
	Input.action_press(&"aim")
	await wait_physics_frames(20)
	assert_signal_not_emitted(_weapons, "shot_fired", "no shots with a grenade in hand")
	assert_eq(_weapons.get_current_logic().aim_progress, 0.0)
	assert_false(_health.request_plate(), "no plating with a grenade in hand")
	Input.action_release(&"fire")
	Input.action_release(&"aim")
	Input.action_release(&"throw_lethal")
	await wait_physics_frames(ceili(_equipment.lethal.recovery_seconds * 60.0) + 3)
	assert_false(_weapons.hands_busy, "hands free after the recovery")
	await _tap(&"fire")
	assert_signal_emitted(_weapons, "shot_fired")


func test_no_throw_while_plating_or_dead_and_respawn_restocks() -> void:
	_health.follow_range_setting = false
	_health.invulnerable = false
	_health.vitals.armor = 0.0
	assert_true(_health.request_plate())
	await _tap(&"throw_lethal")
	assert_eq(_thrown.size(), 0, "no throw while plating")
	_health.cancel_plate()
	await wait_physics_frames(30)
	await _tap(&"throw_tactical")
	assert_eq(_equipment.counts[1], _equipment.tactical.capacity - 1)
	var hit := ProjectileHit.new()
	hit.spec = ProjectileSpec.new()
	hit.damage = 500.0
	_health.receive_hit(hit, TargetSettings.Zone.TORSO)
	await wait_physics_frames(ceili(_equipment.tactical.recovery_seconds * 60.0) + 2)
	await _tap(&"throw_lethal")
	assert_eq(_thrown.size(), 1, "no throw while dead")
	await wait_physics_frames(roundi(_health.settings.reset_seconds * 60.0) + 3)
	assert_false(_health.is_dead())
	assert_true(_equipment.is_full(), "respawn restocks both slots")


func test_death_while_cooking_drops_the_grenade() -> void:
	_health.follow_range_setting = false
	_health.invulnerable = false
	Input.action_press(&"throw_lethal")
	await wait_physics_frames(30)
	var hit := ProjectileHit.new()
	hit.spec = ProjectileSpec.new()
	hit.damage = 500.0
	_health.receive_hit(hit, TargetSettings.Zone.TORSO)
	await wait_physics_frames(1)
	assert_eq(_thrown.size(), 1, "dropped, not lost")
	var velocity: Vector3 = _grenades.get_slot_velocity(_thrown[0])
	assert_almost_eq(Vector2(velocity.x, velocity.z).length(), 0.0, 0.001, "with no throw speed, only falling")


# --- Controller mapping ---


func _button(index: JoyButton) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = index
	return event


func test_bumpers_throw_and_no_longer_switch_weapons() -> void:
	assert_true(InputMap.event_is_action(_button(JOY_BUTTON_RIGHT_SHOULDER), &"throw_lethal"))
	assert_true(InputMap.event_is_action(_button(JOY_BUTTON_LEFT_SHOULDER), &"throw_tactical"))
	assert_false(InputMap.event_is_action(_button(JOY_BUTTON_RIGHT_SHOULDER), &"weapon_next"))
	assert_false(InputMap.event_is_action(_button(JOY_BUTTON_LEFT_SHOULDER), &"weapon_prev"))
	assert_true(InputMap.event_is_action(_button(JOY_BUTTON_Y), &"weapon_swap"), "Y still swaps")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_G
	assert_true(InputMap.event_is_action(key, &"throw_lethal"))
	key.physical_keycode = KEY_F
	assert_true(InputMap.event_is_action(key, &"throw_tactical"), "the flash moved from Q to F in Milestone 20")


func test_version_one_bindings_drop_the_bumpers_from_weapon_switching() -> void:
	var path: String = "user://test_bindings_v1.cfg"
	var config := ConfigFile.new()
	config.set_value("format", "version", 1)
	config.set_value("actions", "weapon_next", [GameInput.encode(_button(JOY_BUTTON_RIGHT_SHOULDER)), {"type": "mouse", "code": 5}])
	config.set_value("actions", "weapon_prev", [GameInput.encode(_button(JOY_BUTTON_LEFT_SHOULDER)), {"type": "mouse", "code": 4}])
	config.save(path)
	var saved_next: Array[InputEvent] = InputMap.action_get_events(&"weapon_next")
	var saved_prev: Array[InputEvent] = InputMap.action_get_events(&"weapon_prev")
	GameInput.load_bindings(path)
	assert_false(InputMap.event_is_action(_button(JOY_BUTTON_RIGHT_SHOULDER), &"weapon_next"), "RB migrated off")
	assert_false(InputMap.event_is_action(_button(JOY_BUTTON_LEFT_SHOULDER), &"weapon_prev"), "LB migrated off")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	assert_true(InputMap.event_is_action(wheel, &"weapon_next"), "the mouse wheel binding survives")
	assert_eq(GameInput.conflict(&"throw_lethal", _button(JOY_BUTTON_RIGHT_SHOULDER)), "", "no double binding on RB")
	for entry: Array in [[&"weapon_next", saved_next], [&"weapon_prev", saved_prev]]:
		InputMap.action_erase_events(entry[0])
		for event: InputEvent in entry[1]:
			InputMap.action_add_event(entry[0], event)
	DirAccess.remove_absolute(path)


# --- Resupply crates ---


func _crate(at: Vector3) -> ResupplyCrate:
	var crate := ResupplyCrate.new()
	crate.position = at
	_world.add_child(crate)
	return crate


func test_crate_restocks_grenades_and_magazines_then_recharges() -> void:
	var crate: ResupplyCrate = _crate(Vector3(6.0, 0.0, 0.0))
	await wait_physics_frames(2)
	await _tap(&"throw_lethal")
	await wait_physics_frames(ceili(_equipment.lethal.recovery_seconds * 60.0) + 1)
	await _tap(&"throw_tactical")
	_weapons.get_current_logic().ammo = 3
	_weapons.get_logic(1).ammo = 0
	await wait_physics_frames(10)
	assert_true(crate.is_ready(), "out of reach: not used")
	_player.teleport(Vector3(6.0, 0.0, 1.0))
	await wait_physics_frames(3)
	assert_false(crate.is_ready(), "used on contact")
	assert_true(_equipment.is_full(), "both grenade slots refilled")
	assert_eq(_weapons.get_current_logic().ammo, _weapons.get_current_data().magazine_size)
	assert_eq(_weapons.get_logic(1).ammo, _weapons.get_logic(1).data.magazine_size)
	_weapons.get_current_logic().ammo = 1
	await wait_physics_frames(30)
	assert_eq(_weapons.get_current_logic().ammo, 1, "no second refill while recharging")
	crate.recharge_left = 0.05
	await wait_physics_frames(6)
	assert_eq(_weapons.get_current_logic().ammo, _weapons.get_current_data().magazine_size, "ready again after the recharge")


func test_crate_is_not_used_up_when_nothing_is_missing() -> void:
	var crate: ResupplyCrate = _crate(Vector3(0.0, 0.0, -1.0))
	watch_signals(crate)
	await wait_physics_frames(10)
	assert_true(crate.is_ready())
	assert_signal_not_emitted(crate, "used")


func test_crate_is_solid_to_bullets() -> void:
	var crate: ResupplyCrate = _crate(Vector3(0.0, 0.0, -8.0))
	await wait_physics_frames(3)
	var hits: Array[Object] = []
	_projectiles.projectile_hit.connect(func(hit: ProjectileHit) -> void: hits.append(hit.collider))
	_projectiles.fire(Vector3(0.0, 0.25, 0.0), Vector3.FORWARD, (load("res://weapons/data/halberd_rifle.tres") as WeaponData).projectile)
	await wait_physics_frames(3)
	assert_eq(hits.front(), crate)
