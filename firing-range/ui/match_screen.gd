class_name MatchScreen
extends Control

const RULES: Array[ModeRule] = [
	preload("res://modes/data/survival.tres"),
	preload("res://modes/data/teams.tres"),
	preload("res://modes/data/gun_game.tres")
]
signal selected(rule: ModeRule)
signal continue_wave
signal back
var run: MatchState

func _ready() -> void:
	GameInput.clear()
	var rows := VBoxContainer.new()
	rows.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rows.add_theme_constant_override("separation", 12)
	MenuStyle.backdrop(self).add_child(rows)
	var controls: Array[Control] = []
	if run == null:
		rows.add_child(MenuStyle.label("Game Modes", 32))
		for rule: ModeRule in RULES:
			var button := MenuStyle.button(rule.title, selected.emit.bind(rule))
			rows.add_child(button)
			controls.append(button)
			rows.add_child(MenuStyle.label(rule.objective, 16, MenuStyle.MUTED))
	else:
		rows.add_child(MenuStyle.label(run.rule.title, 20))
		var intermission: bool = run.phase == MatchState.Phase.INTERMISSION
		var headline := "Victory" if run.phase == MatchState.Phase.WON else "Defeat"
		rows.add_child(MenuStyle.label("Wave cleared" if intermission else headline, 36, MenuStyle.ACCENT))
		rows.add_child(MenuStyle.label(run.summary()))
		rows.add_child(MenuStyle.label(standings(run)))
		if intermission:
			rows.add_child(MenuStyle.label("Next wave starts with full health and fresh magazines.", 16, MenuStyle.MUTED))
			var next := MenuStyle.button("Start wave %d" % [run.wave + 2], continue_wave.emit)
			rows.add_child(next)
			controls.append(next)
	var leave := MenuStyle.button("Main menu", back.emit)
	rows.add_child(leave)
	controls.append(leave)
	SettingsPanel.wire_focus(controls)
	controls[0].grab_focus()

static func standings(state: MatchState) -> String:
	var personal := "Your eliminations   %d     Deaths   %d" % [state.kills[0], state.deaths[0]]
	if state.rule.kind == ModeRule.Kind.SURVIVAL:
		return "%s\nWave sizes    %s" % [personal, " → ".join(Array(state.rule.waves))]
	if state.rule.kind == ModeRule.Kind.LADDER:
		var stages := PackedStringArray()
		for i: int in state.rule.weapons.size():
			stages.append("%d. %s" % [i + 1, state.rule.weapons[i].display_name])
		return personal + "\n" + "\n".join(stages)
	var lines := PackedStringArray(["Eliminations / deaths"])
	for slot: int in state.population() + 1:
		var name_tag := "You · Blue" if slot == 0 else "%s %d" % ["Blue" if state.team(slot) == 0 else "Orange", slot]
		lines.append("%s     %d / %d" % [name_tag, state.kills[slot], state.deaths[slot]])
	return "\n".join(lines)

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_echo() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()
