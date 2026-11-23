class_name ProgressStore
extends RefCounted
## Per-weapon XP and the "unlock all" testing option, in user://progress.cfg.
## Weapons are keyed by their resource path, which is only ever compared
## against authored definitions, never loaded (as LoadoutConfig does).

const PATH: String = "user://progress.cfg"
const VERSION: int = 1
const RULES: ProgressionRules = preload("res://progression/data/progression_rules.tres")

## Process-wide overrides live in Engine metadata rather than `static var`:
## a script with static variables outlives the scene at exit and keeps its
## preloaded rules alive, which the engine reports as leaked resources.
const META_PATH: StringName = &"progress_store_path"
const META_FORCE: StringName = &"progress_store_unlock_all"

var path: String
var rules: ProgressionRules = RULES
var _file: ConfigFile = ConfigFile.new()
var _load_error: Error = OK


func _init(save_path: String = "") -> void:
	path = save_path if not save_path.is_empty() else default_path()
	_load_error = _file.load(path)
	if _load_error == OK and _file.get_value("format", "version", 0) != VERSION:
		_file = ConfigFile.new()
		_load_error = ERR_INVALID_DATA


## Where stores save by default. The GUT pre-run hook points this at a
## throwaway file so tests never touch the player's progress.
static func default_path() -> String:
	return str(Engine.get_meta(META_PATH, PATH))


static func set_default_path(value: String) -> void:
	Engine.set_meta(META_PATH, value)


## When true, every attachment counts as unlocked regardless of the file:
## set by `--unlock-all`, the perf probe and the test hook. Never saved.
static func forced_unlock_all() -> bool:
	return bool(Engine.get_meta(META_FORCE, false)) or OS.get_cmdline_user_args().has("--unlock-all")


static func set_forced_unlock_all(value: bool) -> void:
	Engine.set_meta(META_FORCE, value)


func xp(definition: WeaponData) -> int:
	if definition == null:
		return 0
	var value: Variant = _file.get_value("xp", _key(definition), 0)
	return maxi(value, 0) if value is int else 0


func level(definition: WeaponData) -> int:
	return rules.level_for(xp(definition))


## XP still needed for the next level, or 0 at the cap.
func xp_to_next(definition: WeaponData) -> int:
	var next: int = rules.xp_for_level(level(definition) + 1)
	return maxi(next - xp(definition), 0) if next >= 0 else 0


func unlock_all() -> bool:
	return forced_unlock_all() or bool(_file.get_value("options", "unlock_all", false))


func set_unlock_all(value: bool) -> Error:
	_file.set_value("options", "unlock_all", value)
	return save()


func is_unlocked(definition: WeaponData, attachment: AttachmentData) -> bool:
	if attachment == null or unlock_all():
		return true
	return level(definition) >= rules.unlock_level(attachment)


## Adds XP to a weapon and saves. Returns the attachments this gain
## unlocked (empty when no level was gained).
func add_xp(definition: WeaponData, amount: int, catalog: AttachmentCatalog = null) -> Array[AttachmentData]:
	var unlocked: Array[AttachmentData] = []
	if definition == null or amount <= 0:
		return unlocked
	var before: int = level(definition)
	_file.set_value("xp", _key(definition), xp(definition) + amount)
	save()
	var after: int = level(definition)
	if after > before and catalog != null:
		for attachment: AttachmentData in catalog.choices:
			var at: int = rules.unlock_level(attachment)
			if at > before and at <= after and _fits(definition, attachment):
				unlocked.append(attachment)
	return unlocked


## A copy of `build` without the attachments this weapon hasn't unlocked.
func sanitized(build: WeaponBuild) -> WeaponBuild:
	if build == null:
		return null
	var copy := WeaponBuild.new(build.base)
	for attachment: AttachmentData in build.get_attachments():
		if is_unlocked(build.base, attachment):
			copy.set_attachment(attachment.slot, attachment)
	return copy


func save() -> Error:
	_file.set_value("format", "version", VERSION)
	return _file.save(path)


func _key(definition: WeaponData) -> String:
	return definition.definition().resource_path


func _fits(definition: WeaponData, attachment: AttachmentData) -> bool:
	return attachment.accepts(definition.weapon_class)
