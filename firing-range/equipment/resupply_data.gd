class_name ResupplyData
extends Resource
## Ammo crate tuning. Walking within reach refills grenades and magazines;
## a crate is only used up when something was actually missing.

## Horizontal distance from the crate centre to the player's feet.
@export_range(0.5, 5.0, 0.1, "suffix:m") var reach_m: float = 1.5
@export_range(0.0, 300.0, 1.0, "suffix:s") var recharge_seconds: float = 30.0
@export var refill_equipment: bool = true
@export var refill_magazines: bool = true
@export var size_m: Vector3 = Vector3(0.9, 0.5, 0.6)
