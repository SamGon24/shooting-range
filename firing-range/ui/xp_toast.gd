class_name XpToast
extends Control
## Read-only XP gains and level-ups, stacked at the right of the screen.

@export_range(1, 8) var capacity: int = 4
@export var xp_seconds: float = 1.6
@export var level_seconds: float = 3.5
@export var xp_color: Color = Color(0.95, 0.85, 0.45)
@export var level_color: Color = Color(0.5, 0.9, 0.6)

var _labels: Array[Label] = []
var _ages: PackedFloat32Array = PackedFloat32Array()
var _lifetimes: PackedFloat32Array = PackedFloat32Array()
var _next: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ages.resize(capacity)
	_lifetimes.resize(capacity)
	for index: int in capacity:
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.add_theme_font_size_override("font_size", 16)
		label.add_theme_constant_override("outline_size", 5)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.visible = false
		add_child(label)
		_labels.append(label)


func bind(session: ProgressionSession) -> void:
	session.xp_awarded.connect(func(definition: WeaponData, amount: int, reason: String) -> void:
		show_line("+%d XP  %s  ·  %s" % [amount, definition.display_name.to_upper(), reason], xp_color, xp_seconds))
	session.leveled_up.connect(func(definition: WeaponData, level: int, unlocked: Array[AttachmentData]) -> void:
		var names: PackedStringArray = []
		for attachment: AttachmentData in unlocked:
			names.append(attachment.display_name)
		var tail: String = ("  ·  Unlocked: " + ", ".join(names)) if not names.is_empty() else ""
		show_line("%s LEVEL %d%s" % [definition.display_name.to_upper(), level, tail], level_color, level_seconds))


func show_line(text: String, color: Color, seconds: float) -> void:
	var label: Label = _labels[_next]
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.visible = true
	_ages[_next] = 0.0
	_lifetimes[_next] = seconds
	_next = (_next + 1) % capacity
	_layout()


## Visible lines, newest last.
func get_lines() -> PackedStringArray:
	var lines: PackedStringArray = []
	for offset: int in capacity:
		var index: int = (_next + offset) % capacity
		if _labels[index].visible:
			lines.append(_labels[index].text)
	return lines


func _process(delta: float) -> void:
	var changed: bool = false
	for index: int in capacity:
		if not _labels[index].visible:
			continue
		_ages[index] += delta
		var left: float = _lifetimes[index] - _ages[index]
		_labels[index].modulate.a = clampf(left / 0.4, 0.0, 1.0)
		if left <= 0.0:
			_labels[index].visible = false
			changed = true
	if changed:
		_layout()


func _layout() -> void:
	var row: int = 0
	for offset: int in capacity:
		var index: int = (_next + capacity - 1 - offset) % capacity
		var label: Label = _labels[index]
		if not label.visible:
			continue
		label.size = Vector2(620.0, 24.0)
		label.position = Vector2(size.x - 28.0 - 620.0, size.y * 0.42 - 26.0 * float(row))
		row += 1
