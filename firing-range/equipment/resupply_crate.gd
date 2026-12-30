class_name ResupplyCrate
extends StaticBody3D
## A solid greybox ammo crate. When the player walks within reach while it
## is charged, it restocks both grenade slots and tops up every carried
## magazine, then recharges. Its stripe is green when ready, grey otherwise.

signal used

const GROUP: StringName = &"resupply_crate"

@export var data: ResupplyData = preload("res://equipment/data/resupply_crate.tres")
@export var body_color: Color = Color(0.32, 0.36, 0.24)
@export var ready_color: Color = Color(0.35, 0.85, 0.35)
@export var spent_color: Color = Color(0.35, 0.35, 0.35)

var recharge_left: float = 0.0
var _stripe: StandardMaterial3D
var _equipment: EquipmentController
var _weapons: WeaponController
var _health: PlayerHealth


func _ready() -> void:
	add_to_group(GROUP)
	collision_layer = 1
	collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = data.size_m
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = data.size_m.y * 0.5
	add_child(collider)
	var box := BoxMesh.new()
	box.size = data.size_m
	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = body_color
	body_material.roughness = 0.9
	box.material = body_material
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	mesh.position.y = data.size_m.y * 0.5
	add_child(mesh)
	DetailVisual.bind(mesh, DetailGeometry.part(box, "crate"))
	var stripe := BoxMesh.new()
	stripe.size = Vector3(data.size_m.x * 1.01, 0.06, data.size_m.z * 1.01)
	_stripe = StandardMaterial3D.new()
	_stripe.roughness = 0.6
	stripe.material = _stripe
	var stripe_mesh := MeshInstance3D.new()
	stripe_mesh.mesh = stripe
	stripe_mesh.position.y = data.size_m.y * 0.7
	add_child(stripe_mesh)
	_refresh_color()
	_bind.call_deferred()


func _bind() -> void:
	_equipment = get_tree().get_first_node_in_group(EquipmentController.GROUP) as EquipmentController
	_weapons = get_tree().get_first_node_in_group(WeaponController.GROUP) as WeaponController
	_health = get_tree().get_first_node_in_group(PlayerHealth.GROUP) as PlayerHealth


func is_ready() -> bool:
	return recharge_left <= 0.0


func _physics_process(delta: float) -> void:
	if recharge_left > 0.0:
		recharge_left = maxf(recharge_left - delta, 0.0)
		if recharge_left == 0.0:
			_refresh_color()
		return
	if _health == null or _health.is_dead() or _health.player == null:
		return
	var offset: Vector3 = _health.player.global_position - global_position
	if Vector2(offset.x, offset.z).length() <= data.reach_m and absf(offset.y) <= 2.0:
		resupply()


## Restocks the player if anything is missing. Returns true if it did.
func resupply() -> bool:
	if not is_ready():
		return false
	var changed: bool = false
	if data.refill_equipment and _equipment != null:
		changed = _equipment.restock() or changed
	if data.refill_magazines and _weapons != null:
		changed = _weapons.refill_magazines() or changed
	if not changed:
		return false
	recharge_left = data.recharge_seconds
	_refresh_color()
	used.emit()
	return true


func _refresh_color() -> void:
	_stripe.albedo_color = ready_color if is_ready() else spent_color
