extends GutTest
## Cosmetic equipment feedback: counts and fuse readout, the in-hand
## grenade, the flash whiteout timeline and the flash pop.

const RANGE: PackedScene = preload("res://range/range.tscn")
const FLASH: EquipmentData = preload("res://equipment/data/glare_flash.tres")

var _range: RangeBuilder
var _hud: Hud
var _equipment: EquipmentController
var _grenades: GrenadeSystem


func before_each() -> void:
	_range = RANGE.instantiate() as RangeBuilder
	add_child_autoqfree(_range)
	await wait_physics_frames(4)
	_hud = _range.get_node("Hud") as Hud
	_equipment = get_tree().get_first_node_in_group(EquipmentController.GROUP) as EquipmentController
	_grenades = get_tree().get_first_node_in_group(GrenadeSystem.GROUP) as GrenadeSystem


func after_each() -> void:
	Input.action_release(&"throw_lethal")


func test_counts_and_fuse_readout_follow_the_slots() -> void:
	await wait_process_frames(2)
	assert_string_contains(_hud.equipment_view.get_counts_text(), "SHRIKE F-1 ×2")
	assert_string_contains(_hud.equipment_view.get_counts_text(), "GLARE T-2 ×2")
	assert_eq(_hud.equipment_view.get_fuse_text(), "")
	Input.action_press(&"throw_lethal")
	await wait_physics_frames(30)
	await wait_process_frames(1)
	assert_string_contains(_hud.equipment_view.get_fuse_text(), "FUSE 3.")
	Input.action_release(&"throw_lethal")
	await wait_physics_frames(2)
	await wait_process_frames(2)
	assert_eq(_hud.equipment_view.get_fuse_text(), "", "hidden once thrown")
	assert_string_contains(_hud.equipment_view.get_counts_text(), "SHRIKE F-1 ×1")


func test_grenade_shows_in_hand_only_while_held() -> void:
	var hand := get_tree().root.find_child("GrenadeHandView", true, false) as GrenadeHandView
	await wait_process_frames(1)
	assert_false(hand.is_showing())
	Input.action_press(&"throw_lethal")
	await wait_physics_frames(3)
	await wait_process_frames(1)
	assert_true(hand.is_showing())
	Input.action_release(&"throw_lethal")
	await wait_physics_frames(2)
	await wait_process_frames(1)
	assert_false(hand.is_showing())


func test_whiteout_holds_then_fades_and_is_not_shortened() -> void:
	var overlay: FlashOverlay = _hud.flash_overlay
	overlay.flash(2.0, 1.0)
	assert_eq(overlay.get_alpha(), 1.0)
	overlay._process(0.7)
	assert_eq(overlay.get_alpha(), 1.0, "still fully white inside the hold")
	overlay.flash(0.5, 1.0)
	overlay._process(0.6)
	assert_almost_eq(overlay.get_alpha(), 1.0 - (0.65 - 0.4) / 0.6, 0.001, "a weaker flash doesn't cut the first one short")
	overlay._process(1.0)
	assert_eq(overlay.get_alpha(), 0.0, "gone after the duration")
	overlay.flash(0.0, 1.0)
	assert_eq(overlay.get_alpha(), 0.0, "no whiteout when out of sight")


func test_a_flash_in_view_whites_out_the_screen_but_never_moves_the_aim() -> void:
	var player: PlayerController = _equipment.player
	var aim_before: Basis = player.get_aim_basis()
	_grenades.detonate_at(player.get_eye_position() - aim_before.z * 3.0, Vector3.UP, FLASH)
	assert_eq(_hud.flash_overlay.get_alpha(), 1.0)
	assert_eq(player.get_aim_basis(), aim_before)


func test_flash_grenade_shows_a_white_pop() -> void:
	var effects := _range.get_node("ExplosionEffects") as ExplosionEffects
	_grenades.detonate_at(Vector3(0.0, 1.0, -20.0), Vector3.UP, FLASH)
	await wait_process_frames(2)
	assert_eq(effects.get_flash_count(), 1)
