class_name ArenaLayout
extends Resource
## One arena map as data: floor, walls, solid blocks, spawns and the points
## bots use. The builder, the navigation bake and the tests all read this,
## so the map has a single source. Metres; spawns are (x, z, yaw degrees),
## points are (x, z) on the floor.

@export var title: String = ""
@export var floor_size: Vector2 = Vector2(48.0, 36.0)
@export_range(1.0, 10.0, 0.5, "suffix:m") var wall_height: float = 4.0
## Solid greybox blocks: centre and full size, index for index.
@export var block_centres: PackedVector3Array = PackedVector3Array()
@export var block_sizes: PackedVector3Array = PackedVector3Array()
## Player and Blue allies; the player takes the first or the safest.
@export var blue_spawns: PackedVector3Array = PackedVector3Array()
## Opponents (Orange, Survival waves and Bot Practice).
@export var orange_spawns: PackedVector3Array = PackedVector3Array()
## Floor points behind cover, used to take cover and reposition.
@export var cover_points: PackedVector2Array = PackedVector2Array()
## Open floor points bots walk between when nothing is happening.
@export var patrol_points: PackedVector2Array = PackedVector2Array()
@export var resupply_positions: PackedVector2Array = PackedVector2Array()
@export var navigation_mesh: NavigationMesh


func block_count() -> int:
	return mini(block_centres.size(), block_sizes.size())


## Every solid box in the map, including the floor slab and the four
## perimeter walls, as [centre, size] pairs.
func solids() -> Array[AABB]:
	var boxes: Array[AABB] = []
	var half: Vector2 = floor_size * 0.5
	boxes.append(AABB(Vector3(-half.x, -1.0, -half.y), Vector3(floor_size.x, 1.0, floor_size.y)))
	for side: float in [-1.0, 1.0]:
		boxes.append(AABB(Vector3(side * half.x - (1.0 if side > 0.0 else 0.0), 0.0, -half.y), Vector3(1.0, wall_height, floor_size.y)))
		boxes.append(AABB(Vector3(-half.x, 0.0, side * half.y - (1.0 if side > 0.0 else 0.0)), Vector3(floor_size.x, wall_height, 1.0)))
	for index: int in block_count():
		boxes.append(AABB(block_centres[index] - block_sizes[index] * 0.5, block_sizes[index]))
	return boxes


static func spawn_position(spawn: Vector3) -> Vector3:
	return Vector3(spawn.x, 0.0, spawn.y)


static func spawn_yaw(spawn: Vector3) -> float:
	return deg_to_rad(spawn.z)


static func point(value: Vector2) -> Vector3:
	return Vector3(value.x, 0.0, value.y)
