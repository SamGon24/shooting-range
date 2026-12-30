extends SceneTree
## Bakes an arena's navigation mesh from its layout and saves it next to it.
## Run from the project root after changing a layout:
##   godot --headless --path . -s res://arena/bake_arena.gd
## The arena tests re-bake in memory and fail if the saved mesh is stale.

const LAYOUTS: PackedStringArray = ["res://arena/data/breaker_yard.tres"]
const NAV_PATHS: PackedStringArray = ["res://arena/data/breaker_yard_nav.tres"]


func _initialize() -> void:
	for index: int in LAYOUTS.size():
		# Read the layout without its (possibly missing) mesh reference.
		var layout := ResourceLoader.load(LAYOUTS[index], "", ResourceLoader.CACHE_MODE_IGNORE) as ArenaLayout
		var mesh: NavigationMesh = bake(layout)
		if mesh.get_polygon_count() == 0 or ResourceSaver.save(mesh, NAV_PATHS[index]) != OK:
			quit(1)
			return
	quit(0)


## The navigation mesh for `layout`: a 0.5 m agent, 2 m tall, stepping at
## most 0.25 m, so low walls, crates and the platform are obstacles and the
## platform top is an island bots never path onto.
static func bake(layout: ArenaLayout) -> NavigationMesh:
	var mesh := NavigationMesh.new()
	mesh.cell_size = 0.25
	mesh.cell_height = 0.25
	mesh.agent_radius = 0.5
	mesh.agent_height = 2.0
	mesh.agent_max_climb = 0.25
	mesh.region_min_size = 0.0
	var geometry := NavigationMeshSourceGeometryData3D.new()
	for box: AABB in layout.solids():
		var shape := BoxMesh.new()
		shape.size = box.size
		geometry.add_faces(shape.get_faces(), Transform3D(Basis.IDENTITY, box.get_center()))
	NavigationServer3D.bake_from_source_geometry_data(mesh, geometry)
	return mesh
