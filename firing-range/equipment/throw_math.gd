class_name ThrowMath
extends RefCounted
## Pure throw maths. Grenades have no drag, and the step below is exact for
## constant gravity, so a free arc matches the analytic parabola.


## Launch velocity: the aim direction tilted up by the throw bonus, at
## `speed`, plus a share of the thrower's velocity.
static func launch_velocity(aim: Basis, data: EquipmentData, thrower_velocity: Vector3 = Vector3.ZERO) -> Vector3:
	var forward: Vector3 = -aim.z
	var right: Vector3 = aim.x
	var direction: Vector3 = forward.rotated(right.normalized(), deg_to_rad(data.throw_pitch_bonus_degrees)) if not right.is_zero_approx() else forward
	return direction.normalized() * data.throw_speed + thrower_velocity * data.inherit_velocity


## Analytic position after `t` seconds of free flight.
static func position_at(origin: Vector3, velocity: Vector3, gravity: Vector3, t: float) -> Vector3:
	return origin + velocity * t + gravity * (0.5 * t * t)


## One exact free-flight step: [new position, new velocity].
static func step(position: Vector3, velocity: Vector3, gravity: Vector3, delta: float) -> PackedVector3Array:
	return PackedVector3Array([position + velocity * delta + gravity * (0.5 * delta * delta), velocity + gravity * delta])


## Velocity after hitting a surface with `normal`.
static func bounce(velocity: Vector3, normal: Vector3, data: EquipmentData) -> Vector3:
	var normal_part: Vector3 = normal * velocity.dot(normal)
	var tangent: Vector3 = velocity - normal_part
	return tangent * data.tangential_keep - normal_part * data.restitution
