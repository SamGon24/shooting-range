class_name EquipmentData
extends Resource
## One throwable: slot, carry count, throw, fuse and what happens at the end
## of the fuse. Distances in metres, speeds in m/s, times in seconds.

enum Slot { LETHAL, TACTICAL }

@export var display_name: String = ""
@export var slot: Slot = Slot.LETHAL
@export_range(1, 6) var capacity: int = 2

@export_group("Throw")
@export_range(1.0, 40.0, 0.5, "suffix:m/s") var throw_speed: float = 15.0
## Added to the aim pitch, so a level throw still arcs.
@export_range(0.0, 30.0, 0.5, "suffix:°") var throw_pitch_bonus_degrees: float = 8.0
## Fraction of the thrower's own velocity the grenade inherits.
@export_range(0.0, 1.0, 0.05) var inherit_velocity: float = 1.0
## Hands stay busy this long after a throw.
@export_range(0.0, 2.0, 0.05, "suffix:s") var recovery_seconds: float = 0.5

@export_group("Fuse")
@export_range(0.2, 10.0, 0.05, "suffix:s") var fuse_seconds: float = 3.5
## True: the fuse starts when the button goes down, so holding it "cooks"
## the grenade, and holding past the fuse detonates it in hand.
@export var cookable: bool = true

@export_group("Bounce")
@export_range(0.01, 0.2, 0.005, "suffix:m") var radius_m: float = 0.045
## Share of the normal speed kept after a bounce.
@export_range(0.0, 1.0, 0.05) var restitution: float = 0.35
## Share of the along-surface speed kept after a bounce.
@export_range(0.0, 1.0, 0.05) var tangential_keep: float = 0.7
## Below this speed on a floor-like surface, the grenade comes to rest.
@export_range(0.0, 3.0, 0.05, "suffix:m/s") var rest_speed: float = 0.8

@export_group("Effect")
## Frag: radial damage and impulse through the shared ExplosionSystem.
@export var explosion: ExplosionData
## Flash: whiteout for the player and blindness for bots.
@export var flash: FlashData


func is_flash() -> bool:
	return flash != null
