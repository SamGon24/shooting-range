class_name GrenadeHandView
extends Node3D
## Cosmetic greybox grenade shown while one is in hand.
## Reads EquipmentController; hidden by shrinking, like the plate view.
## Held in the off hand at the lower left, clear of every viewmodel.

const HIDDEN_SCALE: float = 0.001
const HELD_POSITION: Vector3 = Vector3(-0.22, -0.19, -0.5)

@export var equipment: EquipmentController
@export var frag_color: Color = Color(0.22, 0.26, 0.2)
@export var flash_color: Color = Color(0.55, 0.58, 0.62)

var _mesh: MeshInstance3D
var _material: StandardMaterial3D


func _ready() -> void:
	var body := CylinderMesh.new()
	body.top_radius = 0.026
	body.bottom_radius = 0.03
	body.height = 0.075
	body.radial_segments = 10
	_material = StandardMaterial3D.new()
	_material.roughness = 0.8
	body.material = _material
	_mesh = MeshInstance3D.new()
	_mesh.mesh = body
	_mesh.layers = WeaponView.VIEWMODEL_LAYER
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	_apply(-1)


func _process(_delta: float) -> void:
	_apply(equipment.holding if equipment != null else -1)


func is_showing() -> bool:
	return _mesh.scale.x > HIDDEN_SCALE * 2.0


func _apply(holding: int) -> void:
	if holding < 0:
		_mesh.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * HIDDEN_SCALE), HELD_POSITION)
		return
	_material.albedo_color = flash_color if equipment.get_data(holding).is_flash() else frag_color
	_mesh.transform = Transform3D(Basis(Vector3.RIGHT, -0.3), HELD_POSITION)
