class_name ArenaMap
extends Node3D
## A built arena's live data: its navigation region and the spawn, cover and
## patrol points bots and respawns draw on. Geometry is built by the
## RangeBuilder from the same ArenaLayout.

const GROUP: StringName = &"arena_map"

var layout: ArenaLayout
var region: NavigationRegion3D


func _init(arena_layout: ArenaLayout = null) -> void:
	layout = arena_layout


func _ready() -> void:
	add_to_group(GROUP)
	region = NavigationRegion3D.new()
	region.name = "Navigation"
	region.navigation_mesh = layout.navigation_mesh
	region.use_edge_connections = false
	add_child(region)


func navigation_map() -> RID:
	return region.get_navigation_map()


## Spawn (x, z, yaw degrees) for a team: 0 is Blue (the player's side),
## anything else Orange. Wraps if asked for more than the map holds.
func spawn(team: int, index: int) -> Vector3:
	var spawns: PackedVector3Array = layout.blue_spawns if team == 0 else layout.orange_spawns
	return spawns[posmod(index, spawns.size())]


## The Blue spawn farthest from every living opponent, for a respawn.
func safest_blue_spawn(threats: PackedVector3Array) -> Vector3:
	var best: Vector3 = layout.blue_spawns[0]
	var best_distance: float = -1.0
	for spawn_point: Vector3 in layout.blue_spawns:
		var position: Vector3 = ArenaLayout.spawn_position(spawn_point)
		var nearest: float = INF
		for threat: Vector3 in threats:
			nearest = minf(nearest, Vector2(threat.x, threat.z).distance_to(Vector2(position.x, position.z)))
		if nearest > best_distance:
			best_distance = nearest
			best = spawn_point
	return best


## The cover point nearest `from`.
func cover_goal(from: Vector3) -> Vector3:
	return _nearest(layout.cover_points, from)


## A different cover point within reach, chosen by the bot's own RNG so a
## seeded bot repeats its choices.
func reposition_goal(from: Vector3, rng: RandomNumberGenerator, reach: float = 14.0) -> Vector3:
	var options: Array[Vector3] = []
	for value: Vector2 in layout.cover_points:
		var candidate: Vector3 = ArenaLayout.point(value)
		var distance: float = Vector2(candidate.x, candidate.z).distance_to(Vector2(from.x, from.z))
		if distance > 1.5 and distance <= reach:
			options.append(candidate)
	if options.is_empty():
		return cover_goal(from)
	return options[rng.randi_range(0, options.size() - 1)]


func patrol_goal(rng: RandomNumberGenerator) -> Vector3:
	return ArenaLayout.point(layout.patrol_points[rng.randi_range(0, layout.patrol_points.size() - 1)])


func _nearest(points: PackedVector2Array, from: Vector3) -> Vector3:
	var best: Vector3 = from
	var distance: float = INF
	for value: Vector2 in points:
		var candidate: Vector3 = ArenaLayout.point(value)
		var gap: float = Vector2(candidate.x, candidate.z).distance_to(Vector2(from.x, from.z))
		if gap < distance:
			distance = gap
			best = candidate
	return best
