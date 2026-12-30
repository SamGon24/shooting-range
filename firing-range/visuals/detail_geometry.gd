class_name DetailGeometry
extends RefCounted
## Original low-poly meshes baked once from primitives. One surface per part;
## no nodes, colliders, texture downloads or per-frame mesh work.

static var _cache: Dictionary[String, ArrayMesh] = {}
static var _material: StandardMaterial3D
var tool: SurfaceTool = SurfaceTool.new()

func _init() -> void:
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)

func add_colored(mesh: Mesh, pose: Transform3D) -> void:
	add(mesh, pose, Color.WHITE, true)

func add(mesh: Mesh, pose: Transform3D, color: Color, preserve_colors: bool = false) -> void:
	var data: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var indices := PackedInt32Array()
	if data[Mesh.ARRAY_INDEX] != null:
		indices = data[Mesh.ARRAY_INDEX]
	var count: int = indices.size() if not indices.is_empty() else vertices.size()
	for index: int in count:
		var vertex: int = indices[index] if not indices.is_empty() else index
		tool.set_color(data[Mesh.ARRAY_COLOR][vertex] if preserve_colors else color)
		tool.set_normal((pose.basis.inverse().transposed() * normals[vertex]).normalized())
		tool.add_vertex(pose * vertices[vertex])

func box(size: Vector3, centre: Vector3, color: Color, bevel: bool = true) -> void:
	if bevel:
		add(chamfer(size), Transform3D(Basis.IDENTITY, centre), color)
	else:
		var mesh := BoxMesh.new()
		mesh.size = size
		add(mesh, Transform3D(Basis.IDENTITY, centre), color)

func cylinder(radius: float, height: float, centre: Vector3, color: Color, along_z: bool = false) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 1
	var axes := Basis(Vector3.RIGHT, PI * 0.5) if along_z else Basis.IDENTITY
	add(mesh, Transform3D(axes, centre), color)

func finish() -> ArrayMesh:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.76
		_material.metallic = 0.12
	tool.set_material(_material)
	return tool.commit()

static func chamfer(size: Vector3) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: Vector3 = size * 0.5
	var b: float = minf(size.x, minf(size.y, size.z)) * 0.14
	var points: Array[Vector2] = [Vector2(-h.x+b,-h.z), Vector2(h.x-b,-h.z), Vector2(h.x,-h.z+b), Vector2(h.x,h.z-b), Vector2(h.x-b,h.z), Vector2(-h.x+b,h.z), Vector2(-h.x,h.z-b), Vector2(-h.x,-h.z+b)]
	var rings: Array[PackedVector3Array] = []
	for y: float in [-h.y, -h.y+b, h.y-b, h.y]:
		var ring := PackedVector3Array()
		var inset: bool = is_equal_approx(absf(y), h.y)
		for p: Vector2 in points:
			ring.append(Vector3(p.x * (1.0-b/h.x if inset else 1.0), y, p.y * (1.0-b/h.z if inset else 1.0)))
		rings.append(ring)
	for r: int in 3:
		for i: int in 8:
			var j: int = (i+1)%8
			triangle(surface, rings[r][i], rings[r+1][j], rings[r+1][i])
			triangle(surface, rings[r][i], rings[r][j], rings[r+1][j])
	for i: int in 8:
		var j: int = (i+1)%8
		triangle(surface, Vector3(0,-h.y,0), rings[0][j], rings[0][i])
		triangle(surface, Vector3(0,h.y,0), rings[3][i], rings[3][j])
	return surface.commit()

static func triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	# Godot uses clockwise front faces.
	var normal: Vector3 = (c-a).cross(b-a).normalized()
	for v: Vector3 in [a,b,c]:
		surface.set_normal(normal)
		surface.add_vertex(v)

static func part(source: Mesh, tag: String) -> ArrayMesh:
	var size: Vector3 = source.get_aabb().size
	var color := Color(0.22,0.26,0.25)
	var mat := source.surface_get_material(0) as StandardMaterial3D
	if mat != null:
		color = mat.albedo_color
	# Key by authored geometry rather than ObjectID: repeated scene entries
	# reuse meshes instead of retaining one cache entry for every old level.
	var key: String = str(size) + "|" + tag + "|" + str(color)
	if _cache.has(key):
		return _cache[key]
	var g := DetailGeometry.new()
	var dark := Color(0.065,0.08,0.085)
	var accent := Color(0.66,0.47,0.22)
	if tag == "head":
		g.box(size * Vector3(0.78,0.75,0.8), Vector3(0,-size.y*0.1,0), Color(0.50,0.42,0.30))
		g.box(size * Vector3(1,0.48,1), Vector3(0,size.y*0.26,0), color)
		g.box(size * Vector3(0.75,0.14,0.05), Vector3(0,0,size.z*0.48), dark)
	elif tag == "torso":
		g.box(size * Vector3(0.86,1,0.85), Vector3.ZERO, color.darkened(0.25))
		g.box(size * Vector3(0.88,0.72,0.98), Vector3(0,size.y*0.06,0), color)
		for x: float in [-0.27,0,0.27]:
			g.box(size * Vector3(0.22,0.25,0.1), Vector3(size.x*x,-size.y*0.11,size.z*0.46), color.lightened(0.12))
		g.box(size * Vector3(0.35,0.045,0.03), Vector3(0,size.y*0.27,size.z*0.5), accent, false)
	elif tag == "arm" or tag == "leg":
		var leg: bool = tag == "leg"
		g.box(size * Vector3(0.9,0.50,0.9), Vector3(0,size.y*0.24,0), color)
		g.box(size * Vector3(0.8,0.42,0.85), Vector3(0,-size.y*0.22,0), color.darkened(0.15))
		g.box(size * Vector3(0.86,0.16,0.18), Vector3(0,0,size.z*0.4), dark)
		g.box(size * Vector3(0.95,0.15,1), Vector3(0,-size.y*0.42,0), dark if leg else Color(0.42,0.37,0.27))
	elif tag == "crate":
		g.box(size*0.96, Vector3.ZERO, color)
		for y: float in [-0.32,0.32]:
			g.box(size * Vector3(1,0.09,1), Vector3(0,size.y*y,0), dark, false)
		for x: float in [-0.30,0.30]:
			g.box(size*Vector3(0.08,1,1), Vector3(size.x*x,0,0), color.lightened(0.16), false)
		g.box(size*Vector3(0.34,0.18,0.01), Vector3(0,0,-size.z*0.49), accent, false)
	elif tag == "barrel_prop":
		g.cylinder(size.x*0.48,size.y,Vector3.ZERO,color)
		for y: float in [-0.42,-0.25,0.25,0.42]:
			g.cylinder(size.x*0.5,size.y*0.045,Vector3(0,size.y*y,0),dark)
		g.cylinder(size.x*0.06,size.y*0.025,Vector3(size.x*0.2,size.y*0.5,0),accent)
	elif tag.contains("Barrel") or tag.contains("Tube"):
		g.cylinder(minf(size.x,size.y)*0.5,size.z,Vector3.ZERO,color,true)
		for z: float in [-0.4,0.4]:
			g.cylinder(minf(size.x,size.y)*0.54,size.z*0.045,Vector3(0,0,size.z*z),dark,true)
	else:
		g.box(size, Vector3.ZERO, color)
		if tag.contains("Receiver") or tag.contains("Slide"):
			g.box(size * Vector3(0.025,0.25,0.28),Vector3(size.x*0.5,size.y*0.1,-size.z*0.1),dark,false)
			g.box(size * Vector3(0.8,0.035,0.08),Vector3(0,size.y*0.5,size.z*0.28),accent,false)
		if tag.contains("Handguard") or tag.contains("Forend"):
			for i: int in 6:
				var z: float = size.z*(-0.38+float(i)*0.15)
				for x: float in [-0.501,0.501]:
					g.box(size*Vector3(0.01,0.18,0.075),Vector3(size.x*x,0,z),dark,false)
				g.box(size*Vector3(0.85,0.08,0.05),Vector3(0,size.y*0.5,z),dark,false)
		if tag.contains("Magazine") or tag.contains("Grip") or tag.contains("Stock"):
			for i: int in 4:
				g.box(size*Vector3(1.02,0.025,0.75),Vector3(0,size.y*(-0.3+float(i)*0.2),0),dark,false)
		if tag.contains("Shield") or tag.contains("Panel"):
			g.box(size*Vector3(0.5,0.05,0.02),Vector3(0,-size.y*0.2,-size.z*0.51),accent,false)
	var mesh: ArrayMesh = g.finish()
	_cache[key] = mesh
	return mesh
