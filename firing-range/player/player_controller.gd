class_name PlayerController
extends CharacterBody3D
## First-person movement: walk, sprint, crouch, jump and slide.
##
## All gameplay runs in `_physics_process` at the fixed 60 Hz tick, using the
## pure functions in `MovementMath` and the numbers in `MovementSettings`.
## `_process` only places the camera rig between ticks; it never changes
## movement state. Feel effects (bob, FOV kick) live in `CameraFeel` and only
## read from this node.

signal jumped
signal landed(impact_speed: float)
signal stance_changed(new_stance: Stance)
signal slide_started
signal slide_ended
signal mantle_started(height: float)
signal mantle_finished

enum Stance { STAND, CROUCH, SLIDE }

const MAX_PITCH: float = deg_to_rad(89.0)

@export var settings: MovementSettings

## Multiplies mouse sensitivity. Weapons will lower this while aiming.
var look_sensitivity_scale: float = 1.0
## Held equipment scales horizontal movement; equipping it cannot preserve
## an unscaled airborne or sliding speed. Removing it grants no free boost.
var weapon_speed_scale: float = 1.0:
	set(value):
		if is_equal_approx(value, weapon_speed_scale):
			return
		if value < weapon_speed_scale:
			velocity = MovementMath.with_horizontal_speed(velocity, get_horizontal_speed() * value / weapon_speed_scale)
		weapon_speed_scale = value

## When false the player ignores mouse look and gives the cursor back to the
## OS. Automated runs (tests, Movie Maker captures, the perf probe) turn this
## off so they never grab the real mouse; a pause menu can use it too.
var mouse_look_enabled: bool = true:
	set(value):
		mouse_look_enabled = value
		if is_inside_tree():
			_apply_mouse_mode()

## False while dead: movement and look input are ignored, but momentum
## still decays through friction.
var input_enabled: bool = true

## Look angles in radians. Yaw turns around +Y, pitch is positive looking up.
var yaw: float = 0.0
var pitch: float = 0.0
## View kick from weapon recoil, radians, on top of `pitch` and `yaw` (same
## signs). Weapons add to it and let it recover; mouse movement against it
## cancels it first. Bullets and the camera both follow it.
var recoil_pitch: float = 0.0
var recoil_yaw: float = 0.0

var stance: Stance = Stance.STAND
## -1 full left, 0 upright, +1 full right. Gameplay: it moves the eye that
## shots and sight come from, limited so the eye never enters a wall.
var lean: float = 0.0
var is_sprinting: bool = false
## Set by the weapon each tick while aim is held on a weapon that can aim.
## Aiming takes priority over sprint (held, toggled or auto sprint), so
## moving never cancels ADS.
var sprint_blocked: bool = false

var _gravity: float = 9.81
var _capsule: CapsuleShape3D
var _height: float = 1.8
var _previous_height: float = 1.8
var _time_since_grounded: float = 0.0
var _jump_buffer: float = 0.0
var _jump_consumed: bool = false
var _slide_boost_cooldown: float = 0.0
var _was_on_floor: bool = true
var _just_landed: bool = false
## Recoil offset at the start of the physics tick (x pitch, y yaw), so the
## camera can blend a kick between ticks.
var _previous_recoil: Vector2 = Vector2.ZERO
var _previous_lean: float = 0.0
## Controller lean while aiming: -1, 0 or +1, set by clicking the sprint
## button (LS) while aimed.
var _pad_lean: float = 0.0
var _restore_sprint_toggle: bool = false
var _sprint_toggle_before: bool = false
var _mantling: bool = false
var _mantle_elapsed: float = 0.0
var _mantle_duration: float = 0.0
var _mantle_from: Vector3 = Vector3.ZERO
var _mantle_to: Vector3 = Vector3.ZERO
var _lean_probe: SphereShape3D = SphereShape3D.new()
var _lean_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
var _fit_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()

@onready var _collider: CollisionShape3D = $Collider
@onready var _head: Node3D = $Head


func _ready() -> void:
	if settings == null:
		push_error("PlayerController: no MovementSettings assigned; using defaults.")
		settings = MovementSettings.new()

	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity"))

	# The capsule is symmetric, so the body itself never rotates. Take the
	# spawn facing as the initial yaw and keep the look angles as plain floats.
	yaw = global_rotation.y
	global_rotation = Vector3.ZERO

	_capsule = CapsuleShape3D.new()
	_capsule.radius = settings.capsule_radius
	_collider.shape = _capsule
	_height = settings.stand_height
	_previous_height = _height
	_apply_height()

	floor_max_angle = deg_to_rad(settings.floor_max_angle_degrees)
	floor_snap_length = settings.floor_snap_length
	floor_constant_speed = true

	_update_head(1.0)
	reset_physics_interpolation()

	if DisplayServer.get_name() == "headless" or OS.has_feature("movie"):
		mouse_look_enabled = false
	_apply_mouse_mode()


func _unhandled_input(event: InputEvent) -> void:
	if input_enabled and (event is InputEventJoypadButton or event is InputEventJoypadMotion) and event.is_action_pressed("sprint") and sprint_blocked:
		_toggle_pad_lean()
	if not mouse_look_enabled or not input_enabled:
		return
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var motion := event as InputEventMouseMotion
			_apply_look(motion.screen_relative)
	elif event.is_action_pressed("fire") and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED



func _process(_delta: float) -> void:
	_update_head(Engine.get_physics_interpolation_fraction())


func _physics_process(delta: float) -> void:
	_controller_look(delta)
	_previous_height = _height
	_previous_recoil = Vector2(recoil_pitch, recoil_yaw)

	var on_floor: bool = is_on_floor()
	var move_input: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back") if input_enabled else Vector2.ZERO
	var crouch_held: bool = input_enabled and GameInput.held("crouch", ViewSettings.toggle_crouch)
	var crouch_pressed: bool = input_enabled and Input.is_action_just_pressed("crouch")
	var sprint_held: bool = input_enabled and (GameInput.held("sprint", ViewSettings.toggle_sprint) or ViewSettings.auto_sprint)

	if _restore_sprint_toggle:
		# The pad's sprint button was used to lean, not to toggle sprint.
		_restore_sprint_toggle = false
		if ViewSettings.toggle_sprint:
			GameInput.toggles["sprint"] = _sprint_toggle_before
			sprint_held = input_enabled and (_sprint_toggle_before or ViewSettings.auto_sprint)

	_tick_timers(delta, on_floor)
	if input_enabled and Input.is_action_just_pressed("jump"):
		_jump_buffer = settings.jump_buffer_time

	if _mantling:
		_advance_mantle(delta)
		_update_lean(delta)
		return

	_update_stance(on_floor, crouch_held, crouch_pressed)

	# Jumping (or, in the air, holding jump) at a reachable ledge while pushing
	# forward climbs onto it instead.
	var wants_mantle: bool = _jump_buffer > 0.0 or (not on_floor and input_enabled and Input.is_action_pressed("jump"))
	if input_enabled and wants_mantle and stance != Stance.SLIDE and -move_input.y >= settings.sprint_min_forward:
		var ledge: Dictionary = find_ledge()
		if not ledge.is_empty():
			_start_mantle(ledge["target"], ledge["height"])
			_update_lean(delta)
			return

	# Sprint needs forward input and a standing stance. `move_input.y` is
	# negative when pushing forward.
	is_sprinting = (
		sprint_held
		and not sprint_blocked
		and stance == Stance.STAND
		and -move_input.y >= settings.sprint_min_forward
	)

	var wish_dir: Vector3 = Basis(Vector3.UP, yaw) * Vector3(move_input.x, 0.0, move_input.y)
	var input_strength: float = minf(move_input.length(), 1.0)
	var wish_speed: float = settings.target_speed(stance != Stance.STAND, is_sprinting) * input_strength * weapon_speed_scale

	_update_horizontal_velocity(delta, on_floor, wish_dir, wish_speed)
	var jumped_this_tick: bool = _try_jump(on_floor)
	var airborne: bool = jumped_this_tick or not on_floor

	# Gravity is applied as two half steps around the move (velocity Verlet),
	# which makes the jump arc match the analytic parabola at any tick rate.
	if airborne:
		velocity.y -= _gravity * delta * 0.5
		floor_snap_length = 0.0
	else:
		velocity.y = 0.0
		floor_snap_length = settings.floor_snap_length

	var fall_speed: float = maxf(-velocity.y, 0.0)
	var push_velocity: Vector3 = velocity
	move_and_slide()
	for index: int in get_slide_collision_count():
		var contact: KinematicCollision3D = get_slide_collision(index)
		var prop := contact.get_collider() as PhysicsProp
		if prop != null:
			prop.push(-contact.get_normal(), push_velocity, contact.get_position(), delta)

	var on_floor_after: bool = is_on_floor()
	if not on_floor_after:
		velocity.y -= _gravity * delta * 0.5

	_just_landed = on_floor_after and not _was_on_floor
	if _just_landed:
		landed.emit(fall_speed)
	_was_on_floor = on_floor_after

	_update_height(delta)
	_update_lean(delta)


# --- Public read-only API (used by camera feel, debug overlay, later weapons) ---


func get_horizontal_speed() -> float:
	return MovementMath.horizontal_speed(velocity)


func is_grounded() -> bool:
	return _was_on_floor


func is_crouched() -> bool:
	return stance != Stance.STAND


func is_sliding() -> bool:
	return stance == Stance.SLIDE


## Current collider height in metres.
func get_height() -> float:
	return _height


## Eye height above the feet at the last physics tick, in metres.
func get_eye_height() -> float:
	return settings.eye_height_for(_height)


## Gameplay eye position at the last physics tick. This is the origin for
## aiming and bullets; it ignores head bob and every other camera effect, but
## includes lean, which really moves the head.
func get_eye_position() -> Vector3:
	return global_position + Vector3.UP * get_eye_height() + get_lean_offset()


## Sideways eye offset from leaning, metres, in world space.
func get_lean_offset(amount: float = lean) -> Vector3:
	return Basis(Vector3.UP, yaw) * Vector3.RIGHT * (settings.lean_offset * amount)


func is_mantling() -> bool:
	return _mantling


## Mantle progress 0..1, or 0 when not mantling.
func get_mantle_progress() -> float:
	return clampf(_mantle_elapsed / _mantle_duration, 0.0, 1.0) if _mantling and _mantle_duration > 0.0 else 0.0


## The ledge a mantle would climb right now, or {} if none. Returns the
## feet position on top ("target") and the height above the feet ("height").
func find_ledge() -> Dictionary:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var forward: Vector3 = Basis(Vector3.UP, yaw) * Vector3.FORWARD
	var feet: Vector3 = global_position
	var probe_height: float = settings.mantle_min_height - 0.05
	var wall_from: Vector3 = feet + Vector3.UP * probe_height
	var wall_query := PhysicsRayQueryParameters3D.create(wall_from, wall_from + forward * (settings.capsule_radius + settings.mantle_wall_reach), collision_mask, [get_rid()])
	var wall: Dictionary = space.intersect_ray(wall_query)
	if wall.is_empty():
		return {}
	var normal: Vector3 = wall["normal"]
	if absf(normal.y) > 0.3:
		return {}
	var inward: Vector3 = -Vector3(normal.x, 0.0, normal.z).normalized()
	var max_height: float = settings.mantle_max_height(_height)
	var column: Vector3 = (wall["position"] as Vector3) + inward * (settings.capsule_radius + 0.05)
	var top_query := PhysicsRayQueryParameters3D.create(
		Vector3(column.x, feet.y + max_height + 0.05, column.z),
		Vector3(column.x, feet.y + probe_height, column.z),
		collision_mask, [get_rid()])
	var top: Dictionary = space.intersect_ray(top_query)
	if top.is_empty() or (top["normal"] as Vector3).y < cos(floor_max_angle):
		return {}
	var height: float = (top["position"] as Vector3).y - feet.y
	if height < settings.mantle_min_height or height > max_height:
		return {}
	var target := Vector3(column.x, feet.y + height + 0.01, column.z)
	# Room for the current capsule on top, and a clear path up then across.
	_fit_query.shape = _capsule
	_fit_query.transform = Transform3D(Basis.IDENTITY, target + Vector3.UP * (_height * 0.5))
	_fit_query.collision_mask = collision_mask
	_fit_query.exclude = [get_rid()]
	if not space.intersect_shape(_fit_query, 1).is_empty():
		return {}
	var rise := Vector3.UP * (target.y - feet.y)
	if test_move(global_transform, rise):
		return {}
	var raised: Transform3D = global_transform.translated(rise)
	if test_move(raised, Vector3(target.x - feet.x, 0.0, target.z - feet.z)):
		return {}
	return {"target": target, "height": height}


## Gameplay aim orientation (-Z is forward): the look angles plus recoil,
## without any camera effect.
func get_aim_basis() -> Basis:
	return Basis.from_euler(Vector3(_view_pitch(pitch + recoil_pitch), yaw + recoil_yaw, 0.0))


## Kicks the view by recoil, radians (positive pitch is up, positive yaw is
## to the left, as for `pitch` and `yaw`).
func add_recoil(pitch_radians: float, yaw_radians: float) -> void:
	recoil_pitch += pitch_radians
	recoil_yaw += yaw_radians


## Moves the recoil offset back towards zero by up to `radians`, along a
## straight line so pitch and yaw finish together.
func recover_recoil(radians: float) -> void:
	var offset := Vector2(recoil_pitch, recoil_yaw)
	offset = offset.move_toward(Vector2.ZERO, radians)
	recoil_pitch = offset.x
	recoil_yaw = offset.y


func get_stance_name() -> String:
	match stance:
		Stance.CROUCH:
			return "crouch"
		Stance.SLIDE:
			return "slide"
		_:
			return "stand"


## Moves the player and clears momentum, e.g. for a respawn.
func teleport(new_position: Vector3, new_yaw: float = 0.0) -> void:
	_mantling = false
	lean = 0.0
	_previous_lean = 0.0
	_pad_lean = 0.0
	global_position = new_position
	velocity = Vector3.ZERO
	yaw = new_yaw
	pitch = 0.0
	recoil_pitch = 0.0
	recoil_yaw = 0.0
	_previous_recoil = Vector2.ZERO
	_update_head(1.0)
	reset_physics_interpolation()


# --- Internals ---


func _start_mantle(target: Vector3, height: float) -> void:
	_mantling = true
	_mantle_elapsed = 0.0
	_mantle_duration = settings.mantle_duration(height)
	_mantle_from = global_position
	_mantle_to = target
	_jump_buffer = 0.0
	_jump_consumed = true
	is_sprinting = false
	velocity = Vector3.ZERO
	mantle_started.emit(height)


## Rises straight up against the wall, then moves across onto the ledge, on
## a fixed timeline from the Resource. The path was checked before starting.
func _advance_mantle(delta: float) -> void:
	_mantle_elapsed += delta
	var t: float = clampf(_mantle_elapsed / _mantle_duration, 0.0, 1.0)
	var raised := Vector3(_mantle_from.x, _mantle_to.y, _mantle_from.z)
	var rise: float = settings.mantle_rise_fraction
	if t < rise:
		global_position = _mantle_from.lerp(raised, smoothstep(0.0, 1.0, t / rise))
	else:
		global_position = raised.lerp(_mantle_to, smoothstep(0.0, 1.0, (t - rise) / (1.0 - rise)))
	velocity = Vector3.ZERO
	if t >= 1.0 - 0.000001:
		_mantling = false
		var forward: Vector3 = Basis(Vector3.UP, yaw) * Vector3.FORWARD
		velocity = forward * settings.walk_speed * settings.mantle_exit_speed_fraction * weapon_speed_scale
		_jump_consumed = false
		mantle_finished.emit()


func _toggle_pad_lean() -> void:
	_sprint_toggle_before = GameInput.toggles.get("sprint", false)
	_restore_sprint_toggle = true
	if not is_zero_approx(_pad_lean):
		_pad_lean = 0.0
		return
	var strafe: float = Input.get_axis("move_left", "move_right")
	_pad_lean = -1.0 if strafe < -0.2 else 1.0


## Moves `lean` toward the requested side, then limits it so the leaned eye
## stays out of walls. Sprinting, sliding, airborne and mantling stand you up.
func _update_lean(delta: float) -> void:
	_previous_lean = lean
	if not sprint_blocked:
		_pad_lean = 0.0
	var target: float = 0.0
	var can_lean: bool = input_enabled and not _mantling and stance != Stance.SLIDE and not is_sprinting and _was_on_floor
	if can_lean:
		var keys: float = Input.get_action_strength("lean_right") - Input.get_action_strength("lean_left")
		target = keys if not is_zero_approx(keys) else _pad_lean
	else:
		_pad_lean = 0.0
	lean = move_toward(lean, target, delta / settings.lean_seconds)
	if is_zero_approx(lean) or not is_inside_tree():
		return
	var side: float = signf(lean)
	_lean_probe.radius = settings.lean_probe_radius
	_lean_query.shape = _lean_probe
	_lean_query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * get_eye_height())
	_lean_query.motion = get_lean_offset(side)
	_lean_query.collision_mask = collision_mask
	_lean_query.exclude = [get_rid()]
	var fractions: PackedFloat32Array = get_world_3d().direct_space_state.cast_motion(_lean_query)
	var allowed: float = fractions[0] if fractions.size() > 0 else 1.0
	if absf(lean) > allowed:
		lean = side * allowed


func _apply_mouse_mode() -> void:
	if mouse_look_enabled:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _apply_look(relative: Vector2) -> void:
	var radians_per_count: float = deg_to_rad(ViewSettings.mouse_sensitivity) * look_sensitivity_scale
	var pitch_sign: float = -1.0 if ViewSettings.invert_y else 1.0
	# Movement against the recoil offset cancels it first (see
	# RecoilLogic.absorb). The previous-tick offset shifts by the same amount
	# so the camera blend between ticks does not jump.
	var yaw_split: Vector2 = RecoilLogic.absorb(recoil_yaw, -relative.x * radians_per_count)
	var pitch_split: Vector2 = RecoilLogic.absorb(recoil_pitch, -relative.y * radians_per_count * pitch_sign)
	_previous_recoil += Vector2(pitch_split.x - recoil_pitch, yaw_split.x - recoil_yaw)
	recoil_yaw = yaw_split.x
	recoil_pitch = pitch_split.x
	yaw = wrapf(yaw + yaw_split.y, -PI, PI)
	pitch = clampf(pitch + pitch_split.y, -MAX_PITCH, MAX_PITCH)


func _view_pitch(value: float) -> float:
	return clampf(value, -MAX_PITCH, MAX_PITCH)


func _tick_timers(delta: float, on_floor: bool) -> void:
	if on_floor:
		_time_since_grounded = 0.0
		_jump_consumed = false
	else:
		_time_since_grounded += delta
	_jump_buffer = maxf(_jump_buffer - delta, 0.0)
	_slide_boost_cooldown = maxf(_slide_boost_cooldown - delta, 0.0)


func _update_stance(on_floor: bool, crouch_held: bool, crouch_pressed: bool) -> void:
	var speed: float = get_horizontal_speed()

	if stance == Stance.SLIDE:
		if not crouch_held or not on_floor or speed <= settings.slide_end_speed * weapon_speed_scale:
			_end_slide(crouch_held)
		return

	if crouch_held:
		var wants_slide: bool = crouch_pressed or _just_landed
		if on_floor and wants_slide and speed >= settings.slide_min_entry_speed * weapon_speed_scale:
			_start_slide()
		else:
			_set_stance(Stance.CROUCH)
	elif stance == Stance.CROUCH and _can_stand():
		_set_stance(Stance.STAND)


func _start_slide() -> void:
	var boost: float = settings.slide_boost if _slide_boost_cooldown <= 0.0 else 0.0
	velocity = MovementMath.slide_entry_velocity(velocity, boost * weapon_speed_scale, settings.slide_max_speed * weapon_speed_scale)
	_slide_boost_cooldown = settings.slide_boost_cooldown
	_set_stance(Stance.SLIDE)
	slide_started.emit()


func _end_slide(crouch_held: bool) -> void:
	if crouch_held or not _can_stand():
		_set_stance(Stance.CROUCH)
	else:
		_set_stance(Stance.STAND)
	slide_ended.emit()


func _set_stance(new_stance: Stance) -> void:
	if stance == new_stance:
		return
	stance = new_stance
	stance_changed.emit(stance)


func _update_horizontal_velocity(delta: float, on_floor: bool, wish_dir: Vector3, wish_speed: float) -> void:
	if not on_floor:
		velocity = MovementMath.accelerate_capped(velocity, wish_dir, wish_speed, settings.air_accel, delta)
	elif stance == Stance.SLIDE:
		velocity = MovementMath.slide_decay(velocity, settings.slide_deceleration * weapon_speed_scale, delta)
		# Steering only: the wish speed equals the current speed, so this can
		# turn the slide but never speed it up.
		var slide_speed: float = get_horizontal_speed()
		velocity = MovementMath.accelerate_capped(
			velocity, wish_dir, slide_speed, settings.slide_steer_accel, delta
		)
	else:
		velocity = MovementMath.ground_move(
			velocity,
			wish_dir,
			wish_speed,
			settings.ground_accel,
			settings.ground_friction,
			settings.stop_speed,
			delta
		)


func _try_jump(on_floor: bool) -> bool:
	if _jump_buffer <= 0.0 or _jump_consumed:
		return false
	var grounded_enough: bool = on_floor or _time_since_grounded <= settings.coyote_time
	if not grounded_enough:
		return false

	_jump_buffer = 0.0
	_jump_consumed = true
	velocity.y = MovementMath.jump_velocity(settings.jump_height, _gravity)
	if stance == Stance.SLIDE:
		# Slide-jump: keep the horizontal momentum, leave the slide.
		_end_slide(Input.is_action_pressed("crouch"))
	jumped.emit()
	return true


func _update_height(delta: float) -> void:
	var target: float = settings.stand_height if stance == Stance.STAND else settings.crouch_height
	if is_equal_approx(_height, target):
		return
	_height = move_toward(_height, target, settings.crouch_transition_speed * delta)
	_apply_height()


func _apply_height() -> void:
	# Feet stay at the body origin; the capsule grows and shrinks from the top.
	_capsule.height = _height
	_collider.position.y = _height * 0.5


## True if there is room above the head to return to standing height.
func _can_stand() -> bool:
	var rise: float = settings.stand_height - _height
	if rise <= 0.0:
		return true
	return not test_move(global_transform, Vector3.UP * rise)


## Places the camera rig. `fraction` is how far we are between the previous
## physics tick (0) and the current one (1).
func _update_head(fraction: float) -> void:
	var eye: float = settings.eye_height_for(lerpf(_previous_height, _height, fraction))
	var origin: Vector3 = get_global_transform_interpolated().origin
	var recoil: Vector2 = _previous_recoil.lerp(Vector2(recoil_pitch, recoil_yaw), fraction)
	var leaned: float = lerpf(_previous_lean, lean, fraction)
	# The sideways offset is gameplay (see get_eye_position); the roll is
	# purely cosmetic and never reaches the aim basis.
	var roll: float = -deg_to_rad(settings.lean_roll_degrees) * leaned
	_head.global_transform = Transform3D(
		Basis.from_euler(Vector3(_view_pitch(pitch + recoil.x), yaw + recoil.y, roll)), origin + Vector3.UP * eye + get_lean_offset(leaned)
	)


func _controller_look(delta: float, probe: bool = false) -> void:
	if not probe and (not input_enabled or not mouse_look_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not GameInput.controller_active):
		return
	var stick := Vector2(Input.get_axis("look_left", "look_right"), Input.get_axis("look_up", "look_down"))
	if probe:
		stick = Vector2(0.3, 0.2)
	if stick.is_zero_approx():
		return
	var over_target: bool = false
	if ViewSettings.aim_assist > 0.0:
		var origin: Vector3 = get_eye_position()
		var query := PhysicsRayQueryParameters3D.create(origin, origin - get_aim_basis().z * 300.0, 1 | 8)
		query.collide_with_areas = true
		query.exclude = [get_rid()]
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
		var zone := hit.get("collider") as TargetHitZone
		over_target = zone != null and zone.dummy != null and not zone.dummy.state.dead
		if over_target and zone.dummy is RangeBot:
			over_target = (zone.dummy as RangeBot).team != 0
	var rotation_input: Vector2 = ControllerMath.look(stick, delta, Vector2(ViewSettings.stick_x, ViewSettings.stick_y), clampf(ViewSettings.stick_deadzone, 0.0, 0.95), ViewSettings.stick_dynamic, ViewSettings.stick_invert_y, look_sensitivity_scale, ViewSettings.aim_assist, over_target)
	# Same manual-look recoil absorption as the mouse; assist only scales input.
	var horizontal: Vector2 = RecoilLogic.absorb(recoil_yaw, rotation_input.x)
	var vertical: Vector2 = RecoilLogic.absorb(recoil_pitch, rotation_input.y)
	_previous_recoil += Vector2(vertical.x - recoil_pitch, horizontal.x - recoil_yaw)
	recoil_yaw = horizontal.x
	recoil_pitch = vertical.x
	yaw = wrapf(yaw + horizontal.y, -PI, PI)
	pitch = clampf(pitch + vertical.y, -MAX_PITCH, MAX_PITCH)
