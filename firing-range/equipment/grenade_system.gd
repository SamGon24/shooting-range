class_name GrenadeSystem
extends Node3D
## Simulates every thrown grenade from one node, like ProjectileSystem:
## rows in packed arrays, no node per grenade, one MultiMesh to draw them.
##
## Each physics tick a live grenade falls under gravity (exactly, no drag),
## sweeps a ray from its previous position, bounces off what it hits, comes
## to rest on floors, and goes off when its fuse runs out. A frag goes
## through the shared ExplosionSystem (damage, armor order, props); a flash
## blinds bots and reports the player's whiteout strength.

signal thrown(slot: int)
signal detonated(point: Vector3, data: EquipmentData)
## Cosmetic: the player's whiteout. `seconds` is 0 when out of sight.
signal player_flashed(seconds: float, strength: float)

const GROUP: StringName = &"grenade_system"
## World and targets (1), corpses (4), shields (8).
const SWEEP_MASK: int = 1 | 4 | 8
## World and shields block a flash; target zones are handled per viewer.
const SIGHT_MASK: int = 1 | 8
const FLOOR_NORMAL_Y: float = 0.7

@export_range(1, 32) var capacity: int = 8
@export var mesh_color: Color = Color(0.22, 0.26, 0.2)

var _gravity: Vector3 = Vector3.DOWN * 9.81
var _active: PackedByteArray = PackedByteArray()
var _resting: PackedByteArray = PackedByteArray()
var _positions: PackedVector3Array = PackedVector3Array()
var _previous: PackedVector3Array = PackedVector3Array()
var _velocities: PackedVector3Array = PackedVector3Array()
var _normals: PackedVector3Array = PackedVector3Array()
var _fuses: PackedFloat32Array = PackedFloat32Array()
var _shot_ids: PackedInt64Array = PackedInt64Array()
var _data: Array[EquipmentData] = []
var _excluded: Array[RID] = []
var _active_count: int = 0
var _query: PhysicsRayQueryParameters3D
var _sight: PhysicsRayQueryParameters3D
var _specs: Dictionary[EquipmentData, ProjectileSpec] = {}
var _batch: MultiMesh
var _projectiles: ProjectileSystem
var _explosions: ExplosionSystem


func _ready() -> void:
	add_to_group(GROUP)
	# After the throwers (default priority), before projectiles sweep.
	process_physics_priority = 50
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_gravity = Vector3.DOWN * float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	_active.resize(capacity)
	_resting.resize(capacity)
	_positions.resize(capacity)
	_previous.resize(capacity)
	_velocities.resize(capacity)
	_normals.resize(capacity)
	_fuses.resize(capacity)
	_shot_ids.resize(capacity)
	_data.resize(capacity)
	_excluded.resize(capacity)
	_query = PhysicsRayQueryParameters3D.new()
	_query.collision_mask = SWEEP_MASK
	_sight = PhysicsRayQueryParameters3D.new()
	_sight.collision_mask = SIGHT_MASK
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	var material := StandardMaterial3D.new()
	material.albedo_color = mesh_color
	material.roughness = 0.8
	sphere.material = material
	_batch = MultiMesh.new()
	_batch.transform_format = MultiMesh.TRANSFORM_3D
	_batch.mesh = sphere
	_batch.instance_count = capacity
	for slot: int in capacity:
		_batch.set_instance_transform(slot, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	var view := MultiMeshInstance3D.new()
	view.multimesh = _batch
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)
	_bind.call_deferred()
	_warm_up()


## Pays the grenade mesh's first-draw cost at load, as ParticleWarmup does.
func _warm_up() -> void:
	if not ParticleWarmup.is_needed():
		return
	await ParticleWarmup.settle(self)
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or _active[0] == 1:
		return
	_batch.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * ParticleWarmup.TINY_SCALE), camera.global_position - camera.global_basis.z * 2.0))
	for _frame: int in ParticleWarmup.SETTLE_FRAMES:
		await get_tree().process_frame
	if _active[0] == 0:
		_batch.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))


func _bind() -> void:
	_projectiles = get_tree().get_first_node_in_group(ProjectileSystem.GROUP) as ProjectileSystem
	_explosions = get_tree().get_first_node_in_group(ExplosionSystem.GROUP) as ExplosionSystem


func _physics_process(delta: float) -> void:
	advance(delta)


func _process(_delta: float) -> void:
	if _active_count == 0:
		return
	var fraction: float = Engine.get_physics_interpolation_fraction()
	for slot: int in capacity:
		if _active[slot] == 1:
			_draw(slot, _previous[slot].lerp(_positions[slot], fraction))


## Throws a grenade. `fuse_left` is what remains after any cooking. `shot_id`
## is the thrower's damage event (or -1). Returns the slot, or -1 if full.
func throw(origin: Vector3, velocity: Vector3, data: EquipmentData, fuse_left: float, shot_id: int = -1, exclude: RID = RID()) -> int:
	if data == null:
		return -1
	if fuse_left <= 0.0:
		detonate_at(origin, Vector3.UP, data, shot_id)
		return -1
	var slot: int = _active.find(0)
	if slot < 0:
		# A full pool goes off where it is rather than vanishing silently.
		detonate_at(origin, Vector3.UP, data, shot_id)
		return -1
	_active[slot] = 1
	_resting[slot] = 0
	_positions[slot] = origin
	_previous[slot] = origin
	_velocities[slot] = velocity
	_normals[slot] = Vector3.UP
	_fuses[slot] = fuse_left
	_shot_ids[slot] = shot_id
	_data[slot] = data
	_excluded[slot] = exclude
	_active_count += 1
	_draw(slot, origin)
	thrown.emit(slot)
	return slot


## Steps every live grenade by `delta`. Tests call it directly.
func advance(delta: float) -> void:
	if _active_count == 0:
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for slot: int in capacity:
		if _active[slot] == 0:
			continue
		_previous[slot] = _positions[slot]
		_fuses[slot] -= delta
		if _fuses[slot] <= 0.00001:
			_release(slot)
			detonate_at(_positions[slot], _normals[slot], _data[slot], _shot_ids[slot])
			continue
		if _resting[slot] == 1:
			continue
		_move(slot, delta, space)


func _move(slot: int, delta: float, space: PhysicsDirectSpaceState3D) -> void:
	var data: EquipmentData = _data[slot]
	var from: Vector3 = _positions[slot]
	var next: PackedVector3Array = ThrowMath.step(from, _velocities[slot], _gravity, delta)
	_query.from = from
	_query.to = next[0]
	_query.exclude = [_excluded[slot]] if _excluded[slot].is_valid() else []
	var result: Dictionary = space.intersect_ray(_query)
	if result.is_empty():
		_positions[slot] = next[0]
		_velocities[slot] = next[1]
		return
	var normal: Vector3 = result["normal"]
	_normals[slot] = normal
	_positions[slot] = (result["position"] as Vector3) + normal * data.radius_m
	var velocity: Vector3 = ThrowMath.bounce(next[1], normal, data)
	if normal.y >= FLOOR_NORMAL_Y and velocity.length() <= data.rest_speed:
		velocity = Vector3.ZERO
		_resting[slot] = 1
	_velocities[slot] = velocity


## Sets off `data` at `point` now: a cooked grenade held too long, or a fuse
## that ran out.
func detonate_at(point: Vector3, normal: Vector3, data: EquipmentData, shot_id: int = -1) -> void:
	if data.explosion != null and _explosions != null:
		var hit := ProjectileHit.new()
		hit.position = point
		hit.normal = normal
		hit.spec = _spec_for(data, shot_id)
		hit.source = DamageSource.Kind.SPLASH
		hit.shot_id = shot_id
		hit.travel_distance = data.explosion.arming_distance_m
		_explosions.detonate(hit)
	if data.flash != null:
		_apply_flash(point, data.flash)
	for node: Node in get_tree().get_nodes_in_group(&"target_dummy"):
		if node is RangeBot:
			(node as RangeBot).hear(point)
	if shot_id >= 0 and _projectiles != null:
		_projectiles.end_damage_event(shot_id)
	detonated.emit(point, data)


func _spec_for(data: EquipmentData, shot_id: int) -> ProjectileSpec:
	var scoring: bool = shot_id >= 0
	if not _specs.has(data):
		var spec := ProjectileSpec.new()
		spec.source = DamageSource.Kind.SPLASH
		spec.explosion = data.explosion
		spec.damage = 0.0
		spec.muzzle_velocity = 50.0
		spec.stats_eligible = true
		_specs[data] = spec
	var cached: ProjectileSpec = _specs[data]
	if scoring:
		return cached
	var neutral: ProjectileSpec = cached.duplicate() as ProjectileSpec
	neutral.stats_eligible = false
	return neutral


func _apply_flash(point: Vector3, flash: FlashData) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var health := get_tree().get_first_node_in_group(PlayerHealth.GROUP) as PlayerHealth
	if health != null and not health.is_dead() and health.player != null:
		var eye: Vector3 = health.player.get_eye_position()
		var strength: float = flash.intensity(point, eye, -health.player.get_aim_basis().z)
		if strength > 0.0 and not _clear_line(space, point, eye, null):
			strength = 0.0
		player_flashed.emit(flash.duration(strength), strength)
	for node: Node in get_tree().get_nodes_in_group(&"target_dummy"):
		var bot := node as RangeBot
		if bot == null or bot.state.dead:
			continue
		var bot_eye: Vector3 = bot.eye_position()
		var bot_strength: float = flash.intensity(point, bot_eye, bot.facing)
		if bot_strength > 0.0 and _clear_line(space, point, bot_eye, bot):
			bot.blind(flash.duration(bot_strength))


## True when nothing but the viewer's own body lies between the two points.
func _clear_line(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, viewer: TargetDummy) -> bool:
	_sight.from = from
	_sight.to = to
	var result: Dictionary = space.intersect_ray(_sight)
	if result.is_empty():
		return true
	var zone := result["collider"] as TargetHitZone
	return zone != null and viewer != null and zone.dummy == viewer


func get_active_count() -> int:
	return _active_count


func is_slot_active(slot: int) -> bool:
	return slot >= 0 and slot < capacity and _active[slot] == 1


func is_resting(slot: int) -> bool:
	return is_slot_active(slot) and _resting[slot] == 1


func get_slot_position(slot: int) -> Vector3:
	return _positions[slot]


func get_slot_velocity(slot: int) -> Vector3:
	return _velocities[slot]


func get_fuse_left(slot: int) -> float:
	return _fuses[slot]


func _release(slot: int) -> void:
	_active[slot] = 0
	_active_count -= 1
	_batch.set_instance_transform(slot, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))


func _draw(slot: int, point: Vector3) -> void:
	var radius: float = _data[slot].radius_m if _data[slot] != null else 0.045
	_batch.set_instance_transform(slot, Transform3D(Basis.from_scale(Vector3.ONE * radius), point))
