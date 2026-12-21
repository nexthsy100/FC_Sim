class_name BallSim25D
extends RefCounted

static func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback


const GRAVITY_Y: float = 9.81
const DRAG_COEFF: float = 0.018
const AIR_DENSITY: float = 1.225
const BALL_MASS: float = 0.43
const LIFT_COEFF_PER_SPIN: float = 1.35
const MAX_LIFT_COEFFICIENT: float = 0.28
const TOPSPIN_RAD_PER_FACTOR: float = 24.0
const KNUCKLE_WOBBLE_AMP: float = 1.15

# ── 세기(0~100) → 공의 속도/상승 속도 ─────────────────────────────────
# FC 기준으로 평균 세기 60~70 이 가장 이상적이 되도록 맞춘 곡선이다(기준 거리 REFERENCE_DISTANCE_M, 인스텝 중앙 타격).
# 이보다 약하면 낮고 느린 공(바운드 후 굴러감), 이보다 세면 크로스바 위로 뜬다.
# 발 모양/접촉점/회전에 따라 이상적인 세기가 달라지는 정도는 아래 SHOT_* 배율과 build_kick_state 의 match 문에서 정한다.
# tools/power_sim.gd 가 실제 공 물리로 발 모양별 이상적 구간을 측정한다.
const POWER_SPEED_MIN: float = 6.0
const POWER_SPEED_MAX: float = 34.0
const POWER_SPEED_EXP: float = 0.8
const POWER_UP_MIN: float = 2.0
const POWER_UP_MAX: float = 11.0
const POWER_UP_EXP: float = 1.3
## 거리 보정: 공→골대 거리가 기준 거리와 다르면 속도/상승 속도를 sqrt(거리비)로 키워 궤적 모양을 같게 유지한다.
const REFERENCE_DISTANCE_M: float = 22.0
const DISTANCE_SCALE_MIN: float = 0.55
const DISTANCE_SCALE_MAX: float = 1.8
## 발 모양별 보정. 인스텝(중앙 타격)은 톱스핀 때문에 같은 세기에서 감아차기보다 낮게 날아가므로 상승 속도를 키워
## 이상적인 세기 구간이 감아차기와 비슷한 60~70 부근에 오게 한다.
const INSTEP_UP_MULT: float = 1.16
## 아웃사이드는 뒷회전(백스핀) 양력이 커서 더 일찍 뜨므로 상승 속도를 줄여 이상적인 세기 구간을 60~70 부근으로 올린다.
const OUTSIDE_UP_MULT: float = 0.92
const KNUCKLE_UP_MULT: float = 0.62
const KNUCKLE_SPEED_MULT: float = 1.04
const DIPPING_TOPSPIN_FACTOR: float = 0.72
const DIPPING_SPEED_MULT: float = 1.04
const BACKSPIN_FACTOR: float = -0.82
const BACKSPIN_UP_MULT: float = 1.12
const TOE_POKE_SPEED_MULT: float = 1.13
const TOE_POKE_UP_MULT: float = 0.72
const TOE_POKE_SPIN_MULT: float = 0.12
## 발 안쪽/바깥쪽 킥의 고유 회전 특성. 트리벨라는 같은 접촉점에서도 회전이 조금 더 강하게 전달된다.
const INSIDE_CURVE_SPIN_MULT: float = 1.0
const OUTSIDE_TRIVELA_SPIN_MULT: float = 1.12

const REAL_GOAL_WIDTH: float = 7.32
const REAL_GOAL_HEIGHT: float = 2.44
const REAL_GOAL_DEPTH: float = 2.00
const REAL_POST_RADIUS: float = 0.06
const REAL_PLAYER_HEIGHT: float = 1.78
const REAL_KEEPER_HEIGHT: float = 1.88
const REAL_BALL_RADIUS: float = 0.11
const BALL_AREA: float = PI * REAL_BALL_RADIUS * REAL_BALL_RADIUS

# 바닥 접촉 물리: 접촉점의 미끄러짐을 마찰 충격량으로 줄이고, 그 충격량을 회전에도 전달한다.
# 구형 공의 관성모멘트 I = 2/5 * m * r^2, 접촉점 유효질량 계수는 1 + 2.5 = 3.5이다.
const GROUND_FRICTION: float = 0.52
const GROUND_ROLLING_RESISTANCE: float = 0.025
# 잔디의 유한한 접촉 패치가 사이드스핀을 진행 방향의 횡력으로 전달하는 보정값.
const GROUND_SIDE_SPIN_GRIP: float = 0.12
# 착지 후 사이드스핀을 게임에서 명확히 체감할 수 있도록 횡가속도로 전달한다.
# rad/s당 0.07 m/s², 최대 3.5 m/s².
const GROUND_SIDE_SPIN_ACCEL_PER_RAD: float = 0.07
const GROUND_SIDE_SPIN_MAX_ACCEL: float = 3.5
const GROUND_SIDE_SPIN_DAMPING: float = 8.0
const GROUND_BOUNCE: float = 0.28

static func compute_ground_friction(
	linear_vel: Vector3,
	angular_vel: Vector3,
	delta: float,
	ball_radius: float = REAL_BALL_RADIUS,
	friction: float = GROUND_FRICTION
) -> Dictionary:
	var dt := maxf(delta, 0.0)
	if dt <= 0.0 or ball_radius <= 0.0:
		return {"linear_velocity": linear_vel, "angular_velocity": angular_vel}

	var contact_offset := Vector3(0.0, -ball_radius, 0.0)
	# 바닥 접촉점의 속도 = 공 중심 속도 + 회전으로 인한 접선 속도
	var contact_slip := linear_vel + angular_vel.cross(contact_offset)
	contact_slip.y = 0.0
	var horizontal_velocity := Vector3(linear_vel.x, 0.0, linear_vel.z)

	# 충돌 순간의 하향 속도 또는 지속적인 중력 지지력으로 수직 충격량을 근사한다.
	var normal_impulse := BALL_MASS * maxf(GRAVITY_Y * dt, maxf(-linear_vel.y, 0.0))
	var inertia := 0.4 * BALL_MASS * ball_radius * ball_radius
	var tangent_impulse := Vector3.ZERO

	if contact_slip.length_squared() > 0.000001:
		tangent_impulse = -contact_slip * (BALL_MASS / 3.5)
		var max_friction_impulse := maxf(friction, 0.0) * normal_impulse
		if tangent_impulse.length() > max_friction_impulse:
			tangent_impulse = tangent_impulse.normalized() * max_friction_impulse

	# 잔디의 구름 저항은 미끄럼이 거의 없는 구간에서도 공을 서서히 감속시킨다.
	if horizontal_velocity.length_squared() > 0.000001:
		var rolling_impulse := -horizontal_velocity.normalized() * (
			normal_impulse * GROUND_ROLLING_RESISTANCE
		)
		tangent_impulse += rolling_impulse

	var next_linear := linear_vel + tangent_impulse / BALL_MASS
	if horizontal_velocity.length_squared() > 0.000001:
		# 회전 방향에 따라 진행 방향의 좌/우로 명확한 횡가속도를 부여한다.
		# 부호는 공중 마그누스 힘과 같은 회전 방향을 유지한다.
		var lateral_axis := Vector3.UP.cross(horizontal_velocity.normalized())
		var side_spin_accel := clampf(
			angular_vel.y * GROUND_SIDE_SPIN_ACCEL_PER_RAD,
			-GROUND_SIDE_SPIN_MAX_ACCEL,
			GROUND_SIDE_SPIN_MAX_ACCEL
		)
		next_linear += lateral_axis * side_spin_accel * dt

	var next_angular := angular_vel
	if inertia > 0.000001:
		next_angular += contact_offset.cross(tangent_impulse) / inertia
	# 잔디와 공 표면의 비틀림 마찰로 수직축 사이드스핀도 서서히 소실된다.
	next_angular.y = move_toward(next_angular.y, 0.0, dt * GROUND_SIDE_SPIN_DAMPING)

	return {
		"linear_velocity": next_linear,
		"angular_velocity": next_angular
	}


static func _smooth_blend(edge_start: float, edge_end: float, value: float) -> float:
	var t := clampf((value - edge_start) / maxf(edge_end - edge_start, 0.0001), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

static func get_kick_launch_height(ball_height_mode: String, custom_height_m: float = -1.0) -> float:
	if custom_height_m >= 0.0:
		return clampf(custom_height_m, 0.0, 1.4)
	match ball_height_mode:
		"ground":
			return 0.0
		"mid":
			return 0.55
		"high":
			return 1.15
		_:
			return 0.0

static func compute_y_contact_effect(y_norm: float, power_0_100: float) -> Dictionary:
	var yn: float = clampf(y_norm, -1.0, 1.0)
	var p: float = clampf(power_0_100, 0.0, 100.0) / 100.0

	var up_vel_delta: float = -yn * lerpf(2.6, 5.2, p)
	var topspin_from_y: float = yn * 0.42
	var speed_mult_from_y: float = lerpf(1.06, 0.92, clampf(-yn, 0.0, 1.0)) if yn < 0.0 else lerpf(1.0, 1.08, yn)

	var height_band_label: String = "중간 높이 (Y=0.00)"
	if yn <= -0.55:
		height_band_label = "높은 띄우기 / 로빙 (Y %.2f)" % yn
	elif yn <= -0.15:
		height_band_label = "약간 띄움 / 커브 (Y %.2f)" % yn
	elif yn >= 0.55:
		height_band_label = "낮게 깔아차기 / 톱스핀 (Y %+.2f)" % yn
	elif yn >= 0.15:
		height_band_label = "낮은 탄도 (Y %+.2f)" % yn
	else:
		height_band_label = "정중앙 타격 (Y %+.2f)" % yn

	return {
		"up_vel_delta": up_vel_delta,
		"topspin_from_y": topspin_from_y,
		"speed_mult_from_y": speed_mult_from_y,
		"height_band_label": height_band_label
	}

static func build_kick_state(
	aim_dir_xz: Vector3,
	power_0_100: float,
	foot_mode: String,
	spin_sign: float,
	ball_height_mode: String = "ground",
	custom_height_m: float = -1.0,
	contact_y_norm: float = -0.20,
	kicker_attributes: Dictionary = {}
) -> Dictionary:
	var dir := Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z).normalized()
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	var impact_x := clampf(spin_sign, -1.0, 1.0)
	var accuracy_rating := clampf(_as_float(kicker_attributes.get("free_kick_accuracy", 60)), 40.0, 99.0)
	var accuracy_error_sign := _as_float(kicker_attributes.get("accuracy_error_sign", 1.0))
	var accuracy_error := lerpf(0.045, 0.004, (accuracy_rating - 40.0) / 59.0) * accuracy_error_sign
	# 좌우 접촉점 편차와 키커의 프리킥 정확도에 따른 미세 오차를 반영한다.
	dir = dir.rotated(Vector3.UP, impact_x * 0.035 + accuracy_error).normalized()

	var p: float = clampf(power_0_100, 0.0, 100.0)
	# 접촉점에서 선택된 구질과 실제 상하 임팩트 위치가 서로 어긋나지 않게 보정한다.
	var effective_contact_y := clampf(contact_y_norm, -1.0, 1.0)
	if foot_mode == "lob" and effective_contact_y > -0.55:
		effective_contact_y = -0.55
	elif foot_mode == "low_driven" and effective_contact_y < 0.55:
		effective_contact_y = 0.55
	var y_eff := compute_y_contact_effect(effective_contact_y, p)

	var power_rating := clampf(_as_float(kicker_attributes.get("shot_power", kicker_attributes.get("long_shooting", kicker_attributes.get("shooting", 60)))), 40.0, 99.0)
	var curve_rating := clampf(_as_float(kicker_attributes.get("curve", 60)), 40.0, 99.0)
	var power_factor := lerpf(0.92, 1.07, (power_rating - 40.0) / 59.0)
	var curve_factor := lerpf(0.78, 1.18, (curve_rating - 40.0) / 59.0)
	var speed: float = lerpf(POWER_SPEED_MIN, POWER_SPEED_MAX, pow(p / 100.0, POWER_SPEED_EXP)) * _as_float(y_eff["speed_mult_from_y"]) * power_factor
	var up_vel: float = lerpf(POWER_UP_MIN, POWER_UP_MAX, pow(p / 100.0, POWER_UP_EXP)) + _as_float(y_eff["up_vel_delta"])

	# 접촉점 기반 연속 회전 모델:
	# 좌우로 중심에서 멀리 맞힐수록 사이드스핀이 점진적으로 커지고,
	# 상하 접촉점은 발사 탄도와 탑/백스핀을 연속적으로 바꾼다.
	var x_abs := absf(impact_x)
	var side_spin_blend := _smooth_blend(0.06, 0.95, x_abs)
	var omega_y: float = impact_x * lerpf(5.0, 48.0, side_spin_blend)
	var topspin_factor: float = _as_float(y_eff["topspin_from_y"])
	var is_knuckleball: bool = false
	var shot_type_label: String = "인스텝 파워 슛"
	var foot_style_label: String = "인스텝 (INSTEP)"

	# 위쪽을 맞히면 뜨는 로빙 성향, 아래쪽을 맞히면 낮게 뻗는 드라이브 성향이
	# 경계에서 갑자기 바뀌지 않고 접촉점 이동에 따라 서서히 강해진다.
	var lob_blend := _smooth_blend(0.35, 0.95, maxf(-effective_contact_y, 0.0))
	var driven_blend := _smooth_blend(0.35, 0.95, maxf(effective_contact_y, 0.0))
	up_vel += lob_blend * 1.8
	up_vel = lerpf(up_vel, 0.45, driven_blend)
	speed *= lerpf(1.0, 0.88, lob_blend)
	speed *= lerpf(1.0, 1.08, driven_blend)
	topspin_factor += driven_blend * 0.28 - lob_blend * 0.30

	match foot_mode:
		"inside":
			foot_style_label = "인사이드 (INSIDE CURVE)"
			shot_type_label = "인사이드 감아차기"
			omega_y *= INSIDE_CURVE_SPIN_MULT
		"outside":
			foot_style_label = "아웃사이드 (OUTSIDE TRIVELA)"
			shot_type_label = "아웃사이드 트리벨라"
			omega_y *= OUTSIDE_TRIVELA_SPIN_MULT
		"lob":
			foot_style_label = "로빙 (LOB / CHIP)"
			shot_type_label = "로빙 킥"
		"low_driven":
			foot_style_label = "깔아차기 (LOW DRIVEN)"
			shot_type_label = "깔아차기"
		"dipping":
			foot_style_label = "발등 (DIPPING SHOT)"
			shot_type_label = "뚝 떨어지는 슛"
			topspin_factor = DIPPING_TOPSPIN_FACTOR
			omega_y = 0.0
			speed *= DIPPING_SPEED_MULT
			up_vel = maxf(up_vel, 4.2)
		"backspin_float":
			foot_style_label = "발등 (BACKSPIN FLOAT)"
			shot_type_label = "백스핀 플로팅 슛"
			topspin_factor = BACKSPIN_FACTOR
			omega_y = 0.0
			up_vel *= BACKSPIN_UP_MULT
		"toe_poke":
			foot_style_label = "발끝 (TOE POKE)"
			shot_type_label = "토 킥"
			topspin_factor *= TOE_POKE_SPIN_MULT
			omega_y *= TOE_POKE_SPIN_MULT
			speed *= TOE_POKE_SPEED_MULT
			up_vel *= TOE_POKE_UP_MULT
		_:
			if p >= 85.0 and x_abs < 0.14 and absf(effective_contact_y) < 0.20:
				is_knuckleball = true
				omega_y = 0.0
				topspin_factor = 0.0
				up_vel *= KNUCKLE_UP_MULT
				speed *= KNUCKLE_SPEED_MULT
				shot_type_label = "무회전 슛"

	# 선수의 커브 능력치는 회전량을 증폭하지만, 임팩트 위치에 따른 회전 방향은 바꾸지 않는다.

	omega_y *= curve_factor
	if foot_mode == "dipping" or foot_mode == "backspin_float":
		topspin_factor *= curve_factor
	elif foot_mode == "toe_poke":
		var toe_curve_factor := lerpf(0.92, 1.06, (curve_rating - 40.0) / 59.0)
		topspin_factor *= toe_curve_factor
	# 실제 공의 각속도(rad/s): X축 탑/백스핀 + Y축 사이드스핀.
	# +omega_y 입력은 기존 조작에서 우측으로 휘는 방향을 유지하도록 -Y축으로 매핑한다.
	var spin_angular_velocity := Vector3(-topspin_factor * TOPSPIN_RAD_PER_FACTOR, -omega_y, 0.0)
	# 거리 보정(기준 거리에서는 1.0). 속도와 상승 속도를 함께 키워 거리가 달라도 같은 세기가 같은 모양의 궤적이 되게 한다.
	var distance_m := _as_float(kicker_attributes.get("distance_m", REFERENCE_DISTANCE_M))
	var distance_scale := sqrt(clampf(distance_m / REFERENCE_DISTANCE_M, DISTANCE_SCALE_MIN, DISTANCE_SCALE_MAX))
	speed *= distance_scale
	up_vel *= distance_scale
	var h_offset_m := get_kick_launch_height(ball_height_mode, custom_height_m)
	# 임팩트 지점은 공의 초기 높이를 순간 이동시키지 않고 발사각/회전에 반영한다.
	var total_launch_height_m: float = clampf(h_offset_m, 0.0, 1.45)
	up_vel = maxf(0.25, up_vel + (h_offset_m / 1.15) * 1.6)
	var init_vel := dir * speed + Vector3(0.0, up_vel, 0.0)

	return {
		"init_vel": init_vel,
		"omega_y": omega_y,
		"topspin_factor": topspin_factor,
		"spin_angular_velocity": spin_angular_velocity,
		"spin_rpm": spin_angular_velocity.length() * 60.0 / TAU,
		"is_knuckleball": is_knuckleball,
		"shot_type_label": shot_type_label,
		"foot_style_label": foot_style_label,
		"h_offset_m": total_launch_height_m,
		"height_band_label": String(y_eff["height_band_label"])
	}

static func compute_air_acceleration(vel: Vector3, spin_angular_velocity: Vector3, is_knuckleball: bool, flight_time: float) -> Vector3:
	var spd := vel.length()
	var accel := Vector3.ZERO

	if spd > 0.05:
		# 공기저항: 속도 제곱에 비례하는 항력(방향은 진행 반대).
		accel += -vel * (DRAG_COEFF * spd)

	# 마그누스 효과: 실제 각속도 벡터와 진행 속도 벡터의 외적으로 힘의 방향을 구한다.
	# S = |omega|R/v, 회전량/공 크기/속도를 함께 반영하고 양력계수는 물리적으로 제한한다.
	if spd > 0.25 and spin_angular_velocity.length_squared() > 0.0001:
		var magnus_vector := spin_angular_velocity.cross(vel)
		var perpendicular_spin := magnus_vector.length() / maxf(spd, 0.1)
		# 진행 방향과 평행한 회전은 마그누스 힘을 만들지 않도록 수직 회전 성분만 반영한다.
		var spin_parameter := perpendicular_spin * REAL_BALL_RADIUS / maxf(spd, 0.1)
		var lift_coefficient := clampf(LIFT_COEFF_PER_SPIN * spin_parameter, 0.0, MAX_LIFT_COEFFICIENT)
		if magnus_vector.length_squared() > 0.000001 and lift_coefficient > 0.0:
			var magnus_accel := 0.5 * AIR_DENSITY * BALL_AREA * lift_coefficient * spd * spd / BALL_MASS
			accel += magnus_vector.normalized() * magnus_accel

	if is_knuckleball and spd > 2.0:
		var horiz := Vector3(vel.x, 0.0, vel.z)
		if horiz.length_squared() > 0.01:
			var side_vec := Vector3(-horiz.normalized().z, 0.0, horiz.normalized().x)
			var wobble := sin(flight_time * 9.5) * cos(flight_time * 4.3) * KNUCKLE_WOBBLE_AMP
			accel += side_vec * wobble

	return accel

static func predict_trajectory_points(
	start_pos: Vector3,
	init_vel: Vector3,
	spin_angular_velocity: Vector3,
	is_knuckleball: bool,
	ball_radius: float,
	max_time: float = 2.6,
	step_dt: float = 1.0 / 60.0,
	wall_z: float = 99999.0,
	wall_half_width: float = 0.0,
	wall_height: float = 0.0,
	wall_center_x: float = 0.0,
	keeper_z: float = 99999.0,
	keeper_x: float = 0.0,
	keeper_radius: float = 0.30,
	keeper_height: float = REAL_KEEPER_HEIGHT
) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var pos := start_pos
	var vel := init_vel
	var simulated_spin := spin_angular_velocity
	var is_grounded := false
	var t: float = 0.0
	pts.append(pos)
	var safe_dt := clampf(step_dt, 1.0 / 240.0, 1.0 / 30.0)
	while t < max_time:
		var dt := minf(safe_dt, max_time - t)
		t += dt
		if is_grounded:
			vel.y = 0.0
			var ground_result := compute_ground_friction(vel, simulated_spin, dt, ball_radius)
			vel = ground_result["linear_velocity"]
			simulated_spin = ground_result["angular_velocity"]
			pos += vel * dt
			pos.y = ball_radius
			pts.append(pos)
			if Vector3(vel.x, 0.0, vel.z).length() < 0.08 and simulated_spin.length() < 0.8:
				break
			continue

		var air_acc := compute_air_acceleration(vel, simulated_spin, is_knuckleball, t)
		var total_acc := air_acc + Vector3(0.0, -GRAVITY_Y, 0.0)
		vel += total_acc * dt
		var previous := pos
		pos += vel * dt
		# 프리킥 수비벽을 통과하는 가이드 궤적을 표시하지 않도록 벽 면에서 예측을 종료한다.
		if wall_half_width > 0.0 and previous.z > wall_z and pos.z <= wall_z:
			var denom := previous.z - pos.z
			var alpha := (previous.z - wall_z) / maxf(denom, 0.0001)
			var crossing := previous.lerp(pos, alpha)
			if absf(crossing.x - wall_center_x) <= wall_half_width + ball_radius and crossing.y <= wall_height + ball_radius and crossing.y >= ball_radius:
				pts.append(crossing)
				break
		# 골키퍼의 현재 위치를 원통형 근사 충돌 영역으로 검사한다.
		var keeper_front_z := keeper_z + keeper_radius + ball_radius
		if previous.z > keeper_front_z and pos.z <= keeper_front_z:
			var keeper_alpha := (previous.z - keeper_front_z) / maxf(previous.z - pos.z, 0.0001)
			var keeper_crossing := previous.lerp(pos, keeper_alpha)
			if absf(keeper_crossing.x - keeper_x) <= keeper_radius + ball_radius and keeper_crossing.y <= keeper_height + ball_radius and keeper_crossing.y >= ball_radius:
				pts.append(keeper_crossing)
				break
		if pos.y <= ball_radius and vel.y <= 0.0:
			# 실제 공의 반발계수와 같은 1차 바운스를 거친 뒤, 낮은 바운스는 구름 상태로 전환한다.
			pos.y = ball_radius
			var impact_velocity := vel
			vel.y = maxf(-vel.y * GROUND_BOUNCE, 0.0)
			if vel.y < 0.35:
				is_grounded = true
				var ground_result := compute_ground_friction(impact_velocity, simulated_spin, dt, ball_radius)
				vel = ground_result["linear_velocity"]
				vel.y = 0.0
				simulated_spin = ground_result["angular_velocity"]
		pts.append(pos)
	return pts
