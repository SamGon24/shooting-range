class_name ProgressionSession
extends Node
## Awards weapon XP during play and saves it. Only the player's own scoring
## shots earn XP: bot rounds, debug rounds and other non-scoring shots never
## do. A kill credits the weapon whose projectile made it; a grenade kill
## credits no weapon. Finishing a challenge credits the weapon that fired
## most during the run.

signal xp_awarded(definition: WeaponData, amount: int, reason: String)
signal leveled_up(definition: WeaponData, level: int, unlocked: Array[AttachmentData])

const GROUP: StringName = &"progression_session"
const CATALOG: AttachmentCatalog = preload("res://weapons/attachments/data/catalog.tres")

var store: ProgressStore
## False during perf probes, so benchmark kills never reach the save file.
var awarding: bool = true
var _weapons: WeaponController
var _projectiles: ProjectileSystem
var _shots: Dictionary[WeaponData, int] = {}


func _ready() -> void:
	add_to_group(GROUP)
	if store == null:
		store = ProgressStore.new()
	awarding = not OS.get_cmdline_user_args().has("--perf-probe")
	get_tree().node_added.connect(_on_node_added)
	_bind.call_deferred()


func _bind() -> void:
	_weapons = get_tree().get_first_node_in_group(WeaponController.GROUP) as WeaponController
	_projectiles = get_tree().get_first_node_in_group(ProjectileSystem.GROUP) as ProjectileSystem
	if _weapons != null and not _weapons.shot_fired.is_connected(_on_shot):
		_weapons.shot_fired.connect(_on_shot)
	if _weapons != null and awarding:
		# Probes keep every attachment available for their fixed workloads.
		_weapons.unlock_check = func(definition: WeaponData, attachment: AttachmentData) -> bool: return store.is_unlocked(definition, attachment)
	for node: Node in get_tree().get_nodes_in_group(&"target_dummy"):
		_bind_target(node as TargetDummy)


func _on_node_added(node: Node) -> void:
	if node is TargetDummy:
		_bind_target.call_deferred(node)


func _bind_target(dummy: TargetDummy) -> void:
	if dummy == null or not is_instance_valid(dummy):
		return
	var callback: Callable = _on_damaged.bind(dummy)
	if not dummy.damaged.is_connected(callback):
		dummy.damaged.connect(callback)


func _on_shot(data: WeaponData) -> void:
	var definition: WeaponData = data.definition()
	_shots[definition] = _shots.get(definition, 0) + 1


func _on_damaged(hit: ProjectileHit, zone: TargetSettings.Zone, _amount: float, dummy: TargetDummy) -> void:
	# `damaged` fires once on the killing hit; later hits on a corpse don't.
	if not dummy.state.dead or _projectiles == null or _weapons == null:
		return
	if not _projectiles.is_scoring_shot(hit.shot_id):
		return
	var definition: WeaponData = _weapons.definition_for_spec(hit.spec)
	if definition == null:
		return
	var rules: ProgressionRules = store.rules
	if dummy is RangeBot:
		var headshot: bool = zone == TargetSettings.Zone.HEAD
		award(definition, rules.kill_xp + (rules.headshot_bonus_xp if headshot else 0), "Headshot" if headshot else "Elimination")
	else:
		award(definition, rules.dummy_kill_xp, "Target down")


## XP for a finished challenge: completion plus the medal bonus.
func award_challenge(attempt: ChallengeAttempt) -> void:
	var definition: WeaponData = most_used_weapon()
	if definition == null:
		return
	var medal: String = attempt.rule.medal(attempt.score())
	var amount: int = store.rules.challenge_xp + store.rules.medal_bonus(medal)
	attempt.xp_award = amount
	attempt.xp_weapon = definition.display_name
	award(definition, amount, "Challenge" if store.rules.medal_bonus(medal) == 0 else "%s medal" % medal)


func most_used_weapon() -> WeaponData:
	var best: WeaponData = null
	var count: int = 0
	for definition: WeaponData in _shots:
		if _shots[definition] > count:
			best = definition
			count = _shots[definition]
	if best == null and _weapons != null and _weapons.get_current_data() != null:
		best = _weapons.get_current_data().definition()
	return best


func award(definition: WeaponData, amount: int, reason: String) -> void:
	if not awarding or definition == null or amount <= 0:
		return
	var before: int = store.level(definition)
	var unlocked: Array[AttachmentData] = store.add_xp(definition, amount, CATALOG)
	xp_awarded.emit(definition, amount, reason)
	var after: int = store.level(definition)
	if after > before:
		leveled_up.emit(definition, after, unlocked)
