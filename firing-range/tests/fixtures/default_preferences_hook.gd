extends GutHookScript
## Pre-run hook: tests run against default preferences, not the player's saved
## user://settings.cfg (auto sprint, toggles and so on change movement and
## weapon behaviour). Only the in-memory values change; nothing is saved.
##
## Progress goes to a throwaway file, cleared first, and every attachment is
## unlocked, so tests never read or write the player's user://progress.cfg
## and attachment tests behave as before. Lock tests turn this off locally.

const TEST_PROGRESS_PATH: String = "user://test_progress.cfg"


func run() -> void:
	ProgressStore.set_default_path(TEST_PROGRESS_PATH)
	DirAccess.remove_absolute(TEST_PROGRESS_PATH)
	ProgressStore.set_forced_unlock_all(true)
	var view_settings: Node = Engine.get_main_loop().root.get_node_or_null("ViewSettings")
	if view_settings == null:
		return
	var defaults: Node = (load("res://player/view_settings.gd") as GDScript).new() as Node
	for key: String in view_settings.get("KEYS"):
		view_settings.set(key, defaults.get(key))
	defaults.free()
