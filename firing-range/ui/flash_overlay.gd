class_name FlashOverlay
extends CanvasLayer
## Cosmetic whiteout from a flash grenade. Holds full white for part of the
## duration, then fades. Above the HUD, below the pause menu. It never
## touches aim, input or any hit result.

## Share of the duration spent fully white before the fade.
@export_range(0.0, 1.0, 0.05) var hold_fraction: float = 0.4
@export var color: Color = Color(1.0, 1.0, 0.98)

var _rect: ColorRect
var _duration: float = 0.0
var _elapsed: float = 0.0
var _peak: float = 0.0


func _ready() -> void:
	layer = 150
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.color = Color(color, 0.0)
	add_child(_rect)
	_rect.visible = false


## Starts (or extends) a whiteout of `seconds` at `strength` 0..1.
func flash(seconds: float, strength: float) -> void:
	if seconds <= 0.0:
		return
	if get_alpha() > 0.0 and seconds < _duration - _elapsed:
		return
	_duration = seconds
	_elapsed = 0.0
	_peak = clampf(strength, 0.0, 1.0)
	_apply()


func clear() -> void:
	_duration = 0.0
	_apply()


## Current overlay opacity, 0 when inactive.
func get_alpha() -> float:
	if _duration <= 0.0 or _elapsed >= _duration:
		return 0.0
	var progress: float = _elapsed / _duration
	if progress <= hold_fraction:
		return _peak
	return _peak * (1.0 - (progress - hold_fraction) / maxf(1.0 - hold_fraction, 0.0001))


func _process(delta: float) -> void:
	if _duration <= 0.0:
		return
	_elapsed += delta
	if _elapsed >= _duration:
		_duration = 0.0
	_apply()


func _apply() -> void:
	var alpha: float = get_alpha()
	_rect.visible = alpha > 0.0
	_rect.color = Color(color, alpha)
