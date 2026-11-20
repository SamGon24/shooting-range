class_name EquipmentView
extends Control
## Read-only grenade counts with their keys, and the fuse while one is held.

@export var cook_bar_width: float = 160.0
@export var warn_seconds: float = 1.0
@export var bar_color: Color = Color(1.0, 0.82, 0.4)
@export var warn_color: Color = Color(1.0, 0.3, 0.25)
@export var empty_color: Color = Color(0.0, 0.0, 0.0, 0.45)

var equipment: EquipmentController
var _counts: Label
var _fuse: Label
var _signature: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_counts = _label(14)
	_counts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fuse = _label(15)
	_fuse.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	GameInput.device_changed.connect(func() -> void: _signature = "")


func _label(font_size: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	add_child(label)
	return label


func get_counts_text() -> String:
	return _counts.text


func get_fuse_text() -> String:
	return _fuse.text if _fuse.visible else ""


func _process(_delta: float) -> void:
	if equipment == null:
		return
	var holding: int = equipment.holding
	var cooking: bool = holding >= 0 and equipment.get_data(holding).cookable
	var signature: String = "%d|%d|%d|%.2f" % [equipment.counts[0], equipment.counts[1], holding, equipment.fuse_left_in_hand() if cooking else -1.0]
	if signature == _signature:
		return
	_signature = signature
	_counts.text = "%s ×%d  [%s]     %s ×%d  [%s]" % [
		_name(0), equipment.counts[0], _key(&"throw_lethal"),
		_name(1), equipment.counts[1], _key(&"throw_tactical"),
	]
	_counts.size.x = 420.0
	_counts.position = Vector2(size.x - 28.0 - 420.0, size.y - 142.0)
	_fuse.visible = cooking
	if cooking:
		_fuse.text = "FUSE %.1f s" % equipment.fuse_left_in_hand()
		_fuse.size.x = cook_bar_width + 40.0
		_fuse.position = Vector2((size.x - _fuse.size.x) * 0.5, size.y * 0.58)
	queue_redraw()


func _name(slot: int) -> String:
	var data: EquipmentData = equipment.get_data(slot)
	return data.display_name.to_upper() if data != null else "—"


func _key(action: StringName) -> String:
	return GameInput.prompt(action).replace(" - Physical", "")


func _draw() -> void:
	if equipment == null or equipment.holding < 0 or not equipment.get_data(equipment.holding).cookable:
		return
	var data: EquipmentData = equipment.get_data(equipment.holding)
	var left: float = equipment.fuse_left_in_hand()
	var bar := Rect2(Vector2((size.x - cook_bar_width) * 0.5, size.y * 0.58 + 26.0), Vector2(cook_bar_width, 5.0))
	draw_rect(bar, empty_color)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(left / data.fuse_seconds, 0.0, 1.0), bar.size.y)), warn_color if left <= warn_seconds else bar_color)
