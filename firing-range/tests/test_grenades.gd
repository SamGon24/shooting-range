extends GutTest
## Pooled grenade flight, bounce, fuse and both effects, stepped by hand.

const TICK: float = 1.0 / 60.0
const FRAG: EquipmentData = preload("res://equipment/data/shrike_frag.tres")
const FLASH: EquipmentData = preload("res://equipment/data/glare_flash.tres")
const RANGE: PackedScene = preload("res://range/range.tscn")

var _world: Node3D
var _projectiles: ProjectileSystem
var _grenades: GrenadeSystem
var _gravity: Vector3
var _detonations: Array[Vector3] = []


func before_each() -> void:
	_detonations.clear()
	_world = Node3D.new()
	add_child_autofree(_world)
	_projectiles = ProjectileSystem.new()
	_world.add_child(_projectiles)
	_projectiles.set_physics_process(false)
	_world.add_child(ExplosionSystem.new())
	_world.add_child(TargetHits.new())
	_grenades = GrenadeSystem.new()
	_world.add_child(_grenades)
	_grenades.set_physics_process(false)
	_grenades.detonated.connect(func(point: Vector3, _data: EquipmentData) -> void: _detonations.append(point))
	_gravity = Vector3.DOWN * 9.81
	await wait_physics_frames(2)


func _slab(size: Vector3, centre: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	body.position = centre
	_world.add_child(body)
	return body


func _long_fuse(data: EquipmentData) -> EquipmentData:
	var copy := data.duplicate() as EquipmentData
	copy.fuse_seconds = 30.0
	return copy


func _step(ticks: int) -> void:
	for _tick: int in ticks:
		_grenades.advance(TICK)


# --- Throw arc ---


func test_launch_velocity_adds_the_pitch_bonus_and_inherits_motion() -> void:
	var level := Basis.IDENTITY
	var velocity: Vector3 = ThrowMath.launch_velocity(level, FRAG)
	assert_almost_eq(velocity.length(), FRAG.throw_speed, 0.0001)
	assert_almost_eq(rad_to_deg(asin(velocity.normalized().y)), FRAG.throw_pitch_bonus_degrees, 0.001, "a level throw still arcs up")
	assert_lt(velocity.z, 0.0, "thrown forward (-Z)")
	var running: Vector3 = ThrowMath.launch_velocity(level, FRAG, Vector3(3.0, 0.0, 0.0))
	assert_almost_eq(running.x, 3.0 * FRAG.inherit_velocity, 0.0001)


func test_free_flight_matches_the_analytic_parabola() -> void:
	var origin := Vector3(0.0, 80.0, 0.0)
	var velocity: Vector3 = ThrowMath.launch_velocity(Basis.from_euler(Vector3(deg_to_rad(20.0), 0.6, 0.0)), FRAG)
	var slot: int = _grenades.throw(origin, velocity, _long_fuse(FRAG), 30.0)
	for tick: int in range(1, 121):
		_grenades.advance(TICK)
		if tick % 30 == 0:
			var t: float = float(tick) * TICK
			var expected: Vector3 = ThrowMath.position_at(origin, velocity, _gravity, t)
			assert_almost_eq(_grenades.get_slot_position(slot).distance_to(expected), 0.0, 0.001, "on the parabola at %.2f s" % t)


func test_bounces_and_comes_to_rest_on_the_floor() -> void:
	_slab(Vector3(100.0, 1.0, 100.0), Vector3(0.0, -0.5, 0.0))
	await wait_physics_frames(2)
	var data: EquipmentData = _long_fuse(FRAG)
	var slot: int = _grenades.throw(Vector3(0.0, 1.5, 0.0), ThrowMath.launch_velocity(Basis.IDENTITY, data), data, 30.0)
	var lowest: float = INF
	for _tick: int in 300:
		_grenades.advance(TICK)
		lowest = minf(lowest, _grenades.get_slot_position(slot).y)
	assert_true(_grenades.is_resting(slot), "settles within five seconds")
	assert_gt(lowest, 0.0, "never sinks through the floor")
	assert_almost_eq(_grenades.get_slot_position(slot).y, data.radius_m, 0.01, "rests on the surface")
	var travel: float = Vector2(_grenades.get_slot_position(slot).x, _grenades.get_slot_position(slot).z).length()
	assert_between(travel, 5.0, 40.0, "rolls a plausible distance after landing")


func test_cannot_pass_through_a_thin_wall() -> void:
	_slab(Vector3(20.0, 20.0, 0.02), Vector3(0.0, 1.0, -4.0))
	await wait_physics_frames(2)
	var data: EquipmentData = _long_fuse(FRAG)
	var slot: int = _grenades.throw(Vector3(0.0, 1.5, 0.0), Vector3(0.0, 0.0, -30.0), data, 30.0)
	_step(60)
	assert_gt(_grenades.get_slot_position(slot).z, -4.0, "bounced back off the 2 cm wall")


# --- Fuse ---


func test_fuse_timing_uncooked_cooked_and_overcooked() -> void:
	_slab(Vector3(100.0, 1.0, 100.0), Vector3(0.0, -0.5, 0.0))
	await wait_physics_frames(2)
	for fuse: float in [FRAG.fuse_seconds, 2.0]:
		_detonations.clear()
		_grenades.throw(Vector3(0.0, 1.5, 0.0), Vector3(0.0, 2.0, -5.0), FRAG, fuse)
		var ticks: int = roundi(fuse * 60.0)
		_step(ticks - 1)
		assert_eq(_detonations.size(), 0, "not before %.1f s" % fuse)
		_step(1)
		assert_eq(_detonations.size(), 1, "on the tick the %.1f s fuse ends" % fuse)
	_detonations.clear()
	assert_eq(_grenades.throw(Vector3(1.0, 1.5, 0.0), Vector3.ZERO, FRAG, 0.0), -1)
	assert_eq(_detonations.size(), 1, "an overcooked grenade goes off in hand")
	assert_eq(_detonations[0], Vector3(1.0, 1.5, 0.0))
	assert_eq(_grenades.get_active_count(), 0)


func test_frag_damages_through_the_shared_explosion_armor_first() -> void:
	var dummy := TargetDummy.new()
	dummy.ragdoll_enabled = false
	dummy.armor_plates = 1
	dummy.position = Vector3(0.0, 0.0, -3.0)
	_world.add_child(dummy)
	var sources: Array[DamageSource.Kind] = []
	var zones: Array[TargetSettings.Zone] = []
	dummy.damaged.connect(func(hit: ProjectileHit, zone: TargetSettings.Zone, _amount: float) -> void:
		sources.append(hit.source)
		zones.append(zone))
	var finished: Array[int] = []
	_projectiles.shot_finished.connect(func(id: int) -> void: finished.append(id))
	await wait_physics_frames(2)
	var shot: int = _projectiles.begin_damage_event(true)
	_grenades.throw(Vector3(0.0, 0.3, -1.0), Vector3.ZERO, FRAG, 0.05, shot)
	_step(5)
	assert_eq(sources, [DamageSource.Kind.SPLASH] as Array[DamageSource.Kind])
	assert_eq(zones, [TargetSettings.Zone.TORSO] as Array[TargetSettings.Zone])
	var expected: float = FRAG.explosion.damage_at_distance(Vector3(0.0, 0.3, -1.0).distance_to(dummy.zones[1].global_position))
	assert_almost_eq(dummy.state.armor, maxf(50.0 - expected, 0.0), 0.01, "armor first")
	assert_eq(finished, [shot] as Array[int], "the throw closes its damage event once")


# --- Flash ---


func test_flash_intensity_falloff_and_facing() -> void:
	var flash: FlashData = FLASH.flash
	var eye := Vector3.ZERO
	assert_eq(flash.intensity(Vector3(0, 0, -3), eye, Vector3.FORWARD), 1.0, "close and facing")
	assert_almost_eq(flash.intensity(Vector3(0, 0, 3), eye, Vector3.FORWARD), flash.behind_factor, 0.0001, "close, behind")
	assert_almost_eq(flash.intensity(Vector3(3, 0, 0), eye, Vector3.FORWARD), lerpf(flash.behind_factor, 1.0, 0.5), 0.0001, "to the side")
	assert_eq(flash.intensity(Vector3(0, 0, -flash.radius_m - 1.0), eye, Vector3.FORWARD), 0.0, "out of range")
	assert_lt(flash.intensity(Vector3(0, 0, -12), eye, Vector3.FORWARD), flash.intensity(Vector3(0, 0, -6), eye, Vector3.FORWARD))
	assert_eq(flash.duration(1.0), flash.max_seconds)
	assert_eq(flash.duration(0.01), 0.0, "too weak to matter")


func _practice() -> BotPractice:
	var scene := RANGE.instantiate() as RangeBuilder
	scene.bot_practice = true
	add_child_autoqfree(scene)
	var practice := BotPractice.new()
	practice.requested_count = 1
	practice.difficulty = BotPractice.LEVELS[2]
	scene.add_child(practice)
	return practice


func test_flash_blinds_a_facing_bot_which_cannot_see_or_shoot_until_it_recovers() -> void:
	var practice: BotPractice = _practice()
	practice.set_physics_process(false)
	await wait_physics_frames(3)
	var bot: RangeBot = practice.bots[0]
	var health: PlayerHealth = practice._health
	var grenades := get_tree().get_first_node_in_group(GrenadeSystem.GROUP) as GrenadeSystem
	bot.global_position = bot.bay.global_position + Vector3.BACK * 2.0
	bot.facing = Vector3.BACK
	health.player.global_position = bot.global_position + Vector3.BACK * 8.0
	await wait_physics_frames(3)
	grenades.detonate_at(bot.eye_position() + Vector3.BACK * 2.5, Vector3.UP, FLASH)
	assert_almost_eq(bot.blind_left, FLASH.flash.max_seconds, 0.001, "full strength: close and facing it")
	var sight_before: int = bot.sight_queries
	for _decision: int in 20:
		bot.decide(health, practice._system)
	assert_eq(bot.shots_fired, 0, "no shots while blind")
	assert_eq(bot.sight_queries, sight_before, "no sight checks while blind")
	assert_eq(bot.brain.continuous_sight, 0.0)
	await wait_physics_frames(roundi(FLASH.flash.max_seconds * 60.0) + 2)
	assert_false(bot.is_blind(), "recovers after the authored duration")
	for _decision: int in 40:
		bot.decide(health, practice._system)
	assert_gt(bot.brain.continuous_sight, 0.0, "sees the player again")


func test_flash_behind_cover_or_out_of_range_does_not_blind() -> void:
	var practice: BotPractice = _practice()
	practice.set_physics_process(false)
	await wait_physics_frames(3)
	var bot: RangeBot = practice.bots[0]
	var grenades := get_tree().get_first_node_in_group(GrenadeSystem.GROUP) as GrenadeSystem
	bot.global_position = bot.bay.global_position + Vector3.FORWARD * 2.0
	bot.facing = Vector3.BACK
	await wait_physics_frames(3)
	# The bay's cover stands between the bot and a flash on the near side.
	grenades.detonate_at(bot.bay.global_position + Vector3.BACK * 2.5 + Vector3.UP * 1.2, Vector3.UP, FLASH)
	assert_false(bot.is_blind(), "cover blocks the flash")
	grenades.detonate_at(bot.eye_position() + Vector3.BACK * (FLASH.flash.radius_m + 2.0), Vector3.UP, FLASH)
	assert_false(bot.is_blind(), "too far away")


func test_flash_reports_the_player_whiteout_only_with_line_of_sight() -> void:
	var practice: BotPractice = _practice()
	practice.set_physics_process(false)
	await wait_physics_frames(3)
	var health: PlayerHealth = practice._health
	var grenades := get_tree().get_first_node_in_group(GrenadeSystem.GROUP) as GrenadeSystem
	var reports: Array[float] = []
	grenades.player_flashed.connect(func(seconds: float, _strength: float) -> void: reports.append(seconds))
	var eye: Vector3 = health.player.get_eye_position()
	var forward: Vector3 = -health.player.get_aim_basis().z
	grenades.detonate_at(eye + forward * 3.0, Vector3.UP, FLASH)
	assert_almost_eq(reports[0], FLASH.flash.max_seconds, 0.001, "facing a close flash")
	var wall := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6.0, 6.0, 0.2)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	wall.add_child(collider)
	wall.global_transform = Transform3D(Basis.looking_at(forward), eye + forward * 1.5)
	practice.add_child(wall)
	await wait_physics_frames(2)
	grenades.detonate_at(eye + forward * 3.0, Vector3.UP, FLASH)
	assert_eq(reports[1], 0.0, "a wall between the flash and the eye blocks it")
