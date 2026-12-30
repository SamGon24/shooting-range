class_name RangeBot
extends TargetDummy

const EMITTER := preload("res://bots/beacon.tscn")
var _pulse: MeshInstance3D
var _flash_left := 0.0
var team := -1
var stay_down := false
var brain: BotBrain
var bay: NavigationRegion3D
## Set instead of a bay on an arena map: goals and navigation come from it.
var arena: ArenaMap
var home: Vector3
var facing := Vector3.BACK
var goal: Vector3
var heard := false
var path := PackedVector3Array()
var waypoint := 0
var _query := PhysicsRayQueryParameters3D.new()
var _excluded: Array[RID] = []
var _side := 1.0
var _level: BotDifficulty
var _equipment: WeaponData
var _seed: int
var _round: ProjectileSpec
## Seconds of flash blindness left: no sight, no shots, until it wears off.
var blind_left := 0.0
var shots_fired := 0
var decisions := 0
var sight_queries := 0

func configure(region: NavigationRegion3D, level: BotDifficulty, equipment: WeaponData, bot_seed: int) -> void:
	bay = region
	_level = level
	_equipment = equipment
	_seed = bot_seed
	_round = equipment.projectile.duplicate() as ProjectileSpec
	_round.stats_eligible = false
	_round.match_team = team
	position = Vector3(2, 0, 1.5)
	armor_plates = 1

## Places the bot on an arena spawn (x, z, yaw degrees) instead of a bay.
func configure_arena(map: ArenaMap, spawn: Vector3, level: BotDifficulty, equipment: WeaponData, bot_seed: int) -> void:
	configure(null, level, equipment, bot_seed)
	arena = map
	position = ArenaLayout.spawn_position(spawn)

func _ready() -> void:
	super()
	_batch_upright_meshes()
	var emitter := EMITTER.instantiate() as MeshInstance3D
	_pivot.add_child(emitter)
	_pulse = emitter.get_node("Pulse") as MeshInstance3D
	home = global_position
	for zone: TargetHitZone in zones:
		_excluded.append(zone.get_rid())
	_query.exclude = _excluded
	_query.collision_mask = 1 | 8
	restored.connect(_reset_bot)
	_reset_bot()

## The six upright boxes have fixed local poses. Draw them together while the
## original colliders and the independent ragdoll meshes retain their roles.
func _batch_upright_meshes() -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	cube.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = cube
	batch.instance_count = zones.size()
	for i: int in zones.size():
		var visual := zones[i].get_child(1) as MeshInstance3D
		var box := visual.mesh as BoxMesh
		var pose: Transform3D = zones[i].transform * visual.transform
		pose.basis = pose.basis * Basis.from_scale(box.size)
		batch.set_instance_transform(i, pose)
		var color: Color = (box.material as StandardMaterial3D).albedo_color
		if team >= 0 and zones[i].zone == TargetSettings.Zone.TORSO:
			color = Color(0.12, 0.58, 1.0) if team == 0 else Color(1.0, 0.34, 0.09)
		batch.set_instance_color(i, color)
		visual.hide()
	var upright := MultiMeshInstance3D.new()
	upright.multimesh = batch
	_pivot.add_child(upright)

func _reset_bot() -> void:
	global_position = home
	reset_physics_interpolation()
	_previous_position = home
	brain = BotBrain.new(_level, _equipment, _seed)
	facing = Vector3.FORWARD if team == 0 else Vector3.BACK
	rotation.y = atan2(facing.x, facing.z)
	_side = 1
	heard = false
	blind_left = 0.0
	path.clear()
	goal = home
	waypoint = 0

func eye_position() -> Vector3:
	return global_position + Vector3.UP * 1.35

## Keeps the longer of the current and the new blindness.
func blind(seconds: float) -> void:
	if not state.dead and seconds > 0.0:
		blind_left = maxf(blind_left, seconds)

func is_blind() -> bool:
	return blind_left > 0.0

func hear(source: Vector3) -> void:
	var offset: Vector3 = source - global_position
	if not state.dead and offset.length_squared() <= BotBrain.HEARING_RANGE * BotBrain.HEARING_RANGE:
		heard = true
		offset.y = 0
		if not offset.is_zero_approx():
			facing = offset.normalized()

func advance(delta: float) -> void:
	if stay_down and state.dead:
		return
	super(delta)

func receive_hit(hit: ProjectileHit, zone: TargetSettings.Zone) -> void:
	if team >= 0 and hit.spec != null:
		var source_team: int = 0 if hit.spec.stats_eligible else hit.spec.match_team
		if source_team == team:
			return
	super(hit, zone)

func round_spec() -> ProjectileSpec:
	return _round

func decide(health: PlayerHealth, system: ProjectileSystem, opponent: RangeBot = null) -> void:
	if state.dead:
		return
	decisions += 1
	var eye: Vector3 = eye_position()
	var target: Vector3 = health.get_torso_zone().global_position
	var target_live: bool = team != 0 and not health.is_dead()
	if opponent != null:
		target = opponent.zones[1].global_position
		target_live = not opponent.state.dead
	var offset: Vector3 = target - eye
	var seen := false
	if target_live and not is_blind() and BotBrain.in_view(facing, offset):
		_query.from = eye
		_query.to = target
		sight_queries += 1
		var obstruction: Dictionary = get_world_3d().direct_space_state.intersect_ray(_query)
		var zone := obstruction.get("collider") as TargetHitZone
		seen = obstruction.is_empty() or (zone != null and zone.dummy == opponent)
	var previous: BotBrain.State = brain.state
	var arrived: bool = waypoint >= path.size()
	var shoot: bool = brain.think(seen, heard, arrived)
	heard = false
	if seen:
		facing = Vector3(offset.x, 0, offset.z).normalized()
	var yaw: float = atan2(facing.x, facing.z)
	if not is_equal_approx(yaw, rotation.y):
		rotation.y = yaw
	if shoot and not is_blind():
		var miss: Vector2 = brain.aim_offset()
		var direction: Vector3 = (offset + facing.cross(Vector3.UP) * miss.x + Vector3.UP * miss.y).normalized()
		# Start just outside this dummy's zones. The projectile handles subsequent collisions.
		var mask: int = system.collision_mask if team == 0 else ProjectileSystem.HOSTILE_MASK
		if system.fire(eye + direction * 0.55, direction, _round, mask) >= 0:
			shots_fired += 1
			_flash_left = 0.08
			_pulse.scale = Vector3.ONE
	if previous != brain.state or (arrived and brain.state == BotBrain.State.PATROL):
		_plan_route()

func _plan_route() -> void:
	path.clear()
	waypoint = 0
	if arena != null:
		_plan_arena_route()
		return
	match brain.state:
		BotBrain.State.TAKE_COVER:
			goal = bay.global_position + Vector3(0, 0, -1.5)
		BotBrain.State.PATROL, BotBrain.State.REPOSITION:
			_side *= -1
			goal = bay.global_position + Vector3(2.2 * _side, 0, 2.4 if brain.state == BotBrain.State.PATROL else -1.7)
		_:
			return
	var map: RID = bay.get_navigation_map()
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		path = NavigationServer3D.map_get_path(map, global_position, goal, true)

## Arena goals: the nearest cover point, another cover point within reach,
## or a patrol point, drawn with the bot's own seeded RNG.
func _plan_arena_route() -> void:
	match brain.state:
		BotBrain.State.TAKE_COVER:
			goal = arena.cover_goal(global_position)
		BotBrain.State.REPOSITION:
			goal = arena.reposition_goal(global_position, brain.rng)
		BotBrain.State.PATROL:
			goal = arena.patrol_goal(brain.rng)
		_:
			return
	var map: RID = arena.navigation_map()
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		path = NavigationServer3D.map_get_path(map, global_position, goal, true)

func _physics_process(delta: float) -> void:
	blind_left = maxf(blind_left - delta, 0.0)
	if _flash_left > 0:
		_flash_left -= delta
		if _flash_left <= 0:
			_pulse.scale = Vector3.ONE * 0.32
	if not state.dead and waypoint < path.size():
		var dest: Vector3 = path[waypoint]
		dest.y = home.y
		global_position = global_position.move_toward(dest, 2.8 * delta)
		if global_position.is_equal_approx(dest):
			waypoint += 1
	super(delta)
