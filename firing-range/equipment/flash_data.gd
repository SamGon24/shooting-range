class_name FlashData
extends Resource
## Flash tuning. Intensity is distance falloff × a facing factor, applied
## only with a clear line of sight. Effects last `max_seconds × intensity`.

@export_range(1.0, 60.0, 0.5, "suffix:m") var radius_m: float = 20.0
## Full strength inside this distance.
@export_range(0.0, 20.0, 0.5, "suffix:m") var inner_radius_m: float = 4.0
@export_range(0.1, 10.0, 0.1, "suffix:s") var max_seconds: float = 3.0
## Facing factor when the flash is directly behind the viewer.
@export_range(0.0, 1.0, 0.05) var behind_factor: float = 0.25
## Effects shorter than this are ignored.
@export_range(0.0, 1.0, 0.01, "suffix:s") var min_seconds: float = 0.15


func falloff(distance_m: float) -> float:
	if distance_m >= radius_m:
		return 0.0
	if distance_m <= inner_radius_m:
		return 1.0
	return clampf((radius_m - distance_m) / maxf(radius_m - inner_radius_m, 0.0001), 0.0, 1.0)


## 0..1 strength for a viewer at `eye` looking along `forward`, before the
## line-of-sight test. Facing the flash gives 1, facing away `behind_factor`.
func intensity(flash_point: Vector3, eye: Vector3, forward: Vector3) -> float:
	var offset: Vector3 = flash_point - eye
	var distance: float = offset.length()
	var strength: float = falloff(distance)
	if strength <= 0.0:
		return 0.0
	var facing: float = 1.0
	if distance > 0.001 and not forward.is_zero_approx():
		var alignment: float = forward.normalized().dot(offset / distance)
		facing = lerpf(behind_factor, 1.0, (alignment + 1.0) * 0.5)
	return strength * facing


func duration(strength: float) -> float:
	var seconds: float = max_seconds * clampf(strength, 0.0, 1.0)
	return seconds if seconds >= min_seconds else 0.0
