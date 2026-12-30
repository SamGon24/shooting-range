class_name DetailVisual
extends Node
## Event-driven visual-only mesh swap. Original shape, hierarchy, animation
## mounts and meshes remain available for the live low-detail fallback.
var target: MeshInstance3D
var low: Mesh
var high: Mesh

static func bind(instance: MeshInstance3D, detail: Mesh) -> void:
	if instance.has_meta(&"detail_low"):
		return
	var binding := DetailVisual.new()
	binding.target = instance
	binding.low = instance.mesh
	binding.high = detail
	instance.set_meta(&"detail_low", binding.low)
	instance.set_meta(&"detail_high", detail)
	instance.add_child(binding)

static func weapon(root: Node) -> void:
	if root is MeshInstance3D:
		var instance := root as MeshInstance3D
		var tag: String = String(instance.name)
		# Authored sights and transparent optic lenses keep their exact geometry.
		if instance.mesh is BoxMesh and not (tag.contains("Sight") or tag.contains("Scope") or tag.contains("Lens")):
			bind(instance, DetailGeometry.part(instance.mesh, tag))
	for child: Node in root.get_children():
		weapon(child)

func _ready() -> void:
	ViewSettings.changed.connect(_apply)
	_apply()

func _apply() -> void:
	target.mesh = low if ViewSettings.low_detail or "--low-detail" in OS.get_cmdline_user_args() else high
