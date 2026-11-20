extends SceneTree
## Run from the project root after changing the bay footprint.
func _initialize() -> void:
	var nav := NavigationMesh.new()
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.agent_radius = 0.5
	nav.region_min_size = 0.0
	var geometry := NavigationMeshSourceGeometryData3D.new()
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(7, 0.5, 9)
	geometry.add_faces(floor_mesh.get_faces(), Transform3D(Basis(), Vector3.DOWN * 0.25))
	var wall := BoxMesh.new()
	wall.size = Vector3(1.6, 2.0, 0.6)
	geometry.add_faces(wall.get_faces(), Transform3D(Basis(), Vector3.UP))
	NavigationServer3D.bake_from_source_geometry_data(nav, geometry)
	if nav.get_polygon_count() == 0:
		quit(1)
		return
	quit(ResourceSaver.save(nav, "res://bots/data/bay_nav.tres"))
