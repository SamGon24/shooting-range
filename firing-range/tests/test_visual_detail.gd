extends GutTest

const RANGE: PackedScene = preload("res://range/range.tscn")
var original_detail: bool

func before_each() -> void:
	original_detail = ViewSettings.low_detail
	ViewSettings.low_detail = false

func after_each() -> void:
	ViewSettings.low_detail = original_detail
	DirAccess.remove_absolute("/tmp/gut_visual_settings.cfg")

func triangles(root: Node) -> int:
	var count: int = 0
	if root is MeshInstance3D:
		var mesh: Mesh = (root as MeshInstance3D).mesh
		if mesh != null:
			count += mesh.get_faces().size() / 3
	for child: Node in root.get_children():
		count += triangles(child)
	return count

func test_all_weapons_and_attachments_stay_below_triangle_budget() -> void:
	var catalogues: Array[WeaponCatalog] = [preload("res://weapons/data/primary_catalog.tres"), preload("res://weapons/data/secondary_catalog.tres")]
	for catalogue: WeaponCatalog in catalogues:
		for weapon: WeaponData in catalogue.primaries + catalogue.secondaries:
			var model := weapon.viewmodel_scene.instantiate() as Node3D
			DetailVisual.weapon(model)
			add_child_autofree(model)
			assert_lte(triangles(model), 6000, weapon.display_name)
			assert_gt(triangles(model), 0)
			var maximum: int = triangles(model)
			var attachments: AttachmentCatalog = preload("res://weapons/attachments/data/catalog.tres")
			for slot: int in WeaponTypes.SLOT_NAMES.size():
				var largest: int = 0
				for attachment: AttachmentData in attachments.for_slot(slot as WeaponTypes.Slot, weapon.weapon_class):
					if attachment.part_scene == null:
						continue
					var part := attachment.part_scene.instantiate() as Node3D
					DetailVisual.weapon(part)
					add_child_autofree(part)
					largest = maxi(largest, triangles(part))
				maximum += largest
			assert_lte(maximum, 6000, "largest possible attachment meshes: " + weapon.display_name)
			gut.p(weapon.display_name + " fitted ceiling: " + str(maximum) + " triangles")

func test_detail_is_cached_and_live_fallback_preserves_shapes_and_mounts() -> void:
	var scene := RANGE.instantiate() as RangeBuilder
	add_child_autoqfree(scene)
	await wait_physics_frames(4)
	var dummy := get_tree().get_first_node_in_group(&"target_dummy") as TargetDummy
	var prop := get_tree().get_first_node_in_group(&"physics_prop") as PhysicsProp
	gut.p("Humanoid: " + str(triangles(dummy._pivot)) + " triangles; crate: " + str(triangles(prop)))
	assert_lte(triangles(dummy._pivot), 3000)
	for node: Node in get_tree().get_nodes_in_group(&"physics_prop"):
		assert_lte(triangles(node), 1000, "every crate and barrel stays within budget")
	gut.p("Barrel: " + str(triangles(get_tree().get_nodes_in_group(&"physics_prop")[1])) + " triangles")
	var zone: TargetHitZone = dummy.zones[0]
	var visual := zone.get_child(1) as MeshInstance3D
	var collider := zone.get_child(0) as CollisionShape3D
	var shape: Shape3D = collider.shape
	var size: Vector3 = (shape as BoxShape3D).size
	var high: Mesh = visual.mesh
	var low: Mesh = visual.get_meta(&"detail_low") as Mesh
	assert_same(high, DetailGeometry.part(low, "head"))
	assert_same(high, DetailGeometry.part(low.duplicate() as Mesh, "head"), "equivalent instances share meshes across scene entries")
	var corpse_visual := dummy.ragdoll.parts[0].get_child(1) as MeshInstance3D
	assert_same(corpse_visual.mesh, high)
	ViewSettings.low_detail = true
	assert_same(visual.mesh, low)
	assert_same(corpse_visual.mesh, low)
	assert_same(collider.shape, shape)
	assert_eq((shape as BoxShape3D).size, size)
	assert_eq(zone.collision_layer, 1)
	ViewSettings.low_detail = false
	assert_same(visual.mesh, high)
	assert_same(corpse_visual.mesh, high)

func test_low_detail_setting_round_trip_and_panel() -> void:
	ViewSettings.low_detail = true
	assert_eq(ViewSettings.save_to_disk("/tmp/gut_visual_settings.cfg"), OK)
	ViewSettings.low_detail = false
	ViewSettings.load_from_disk("/tmp/gut_visual_settings.cfg")
	assert_true(ViewSettings.low_detail)
	var panel := SettingsPanel.new()
	add_child_autofree(panel)
	var toggle := panel.find_child("low_detail", true, false) as CheckButton
	assert_not_null(toggle)
	toggle.button_pressed = false
	assert_false(ViewSettings.low_detail)


func test_batched_bot_and_corpse_keep_team_color_and_live_fallback() -> void:
	var scene := RANGE.instantiate() as RangeBuilder
	scene.map = &"yard"
	scene.bot_practice = true
	add_child_autoqfree(scene)
	var practice := BotPractice.new()
	practice.requested_count = 2
	practice.match_session = true
	practice.allied_count = 1
	scene.add_child(practice)
	await wait_physics_frames(4)
	for bot: RangeBot in practice.bots:
		var visual := bot._pivot.get_node("BotVisual") as MeshInstance3D
		var high: Mesh = visual.mesh
		var low: Mesh = visual.get_meta(&"detail_low") as Mesh
		assert_lte(high.get_faces().size()/3, 3000)
		assert_eq(high.get_surface_count(), 1, "one draw per standing bot")
		var body := bot.zones[1].get_child(1) as MeshInstance3D
		var original: Mesh = body.get_meta(&"detail_low") as Mesh
		var color: Color = (original.surface_get_material(0) as StandardMaterial3D).albedo_color
		assert_eq(color, Color(0.12,0.58,1.0) if bot.team == 0 else Color(1.0,0.34,0.09))
		ViewSettings.low_detail = true
		assert_same(visual.mesh, low)
		ViewSettings.low_detail = false
		assert_same(visual.mesh, high)
