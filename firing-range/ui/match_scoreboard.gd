class_name MatchScoreboard
extends CanvasLayer

var session: MatchSession
var _text := Label.new()
var expanded := false

func _ready() -> void:
	layer = 8
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 10
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_text)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	session.changed.connect(_refresh)
	GameInput.device_changed.connect(_refresh)
	_refresh()

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_echo() and event.is_action_pressed("match_scoreboard"):
		expanded = not expanded
		_refresh()
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED and is_node_ready():
		_refresh()

func _refresh() -> void:
	var run: MatchState = session.run
	var detail := MatchScreen.standings(run) if expanded else "Your eliminations   %d     Deaths   %d" % [run.kills[0], run.deaths[0]]
	var prompt: String = GameInput.prompt("match_scoreboard").trim_suffix(" - Physical")
	_text.text = "  %s   ·   %s  \n%s\n[%s] Scoreboard" % [run.rule.title, run.summary(), detail, prompt]
