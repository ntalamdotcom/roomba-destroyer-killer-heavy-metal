extends RigidBody3D

@export var front_sensor: Node3D
@export var sensor_angle_deg: float = 30.0
@export var sensor_radius: float = 0.5
@export var move_speed: float = 4.0
@export var turn_speed: float = 2.5
@export var sensor_label: Label
@export var roboc_label: Label
@export var start_button: Button
@export var restart_button: Button
@export var goal: Node3D
@export var goal_label: Label
@export var auto_align_on_start: bool = false
@export var allow_manual_after_align: bool = false
@export var align_tolerance_deg: float = 2.0
@export var advance_distance: float = 1.0

@export var sensors: Array[Node3D] = []

const MODE_IDLE := 0
const MODE_ALIGN := 1
const MODE_TURN_CLEAR := 2
const MODE_ADVANCE := 3

var _mode: int = MODE_IDLE
var _align_dir: float = 0.0
var _using_button: bool = false
var _turn_dir: float = 0.0
var _routine_active: bool = false
var _goal_reached: bool = false
var safe_left: Node3D
var safe_right: Node3D
var safe_left_clear: bool = false
var safe_right_clear: bool = false
var _front_clear: bool = false
var _advance_start: Vector3 = Vector3.ZERO
var _clear_streak: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if goal == null:
		var fallback := get_node_or_null("../Goal")
		if fallback is Node3D:
			goal = fallback
	if start_button == null:
		var btn_fallback := get_node_or_null("../UI/StartAlignButton")
		if btn_fallback is Button:
			start_button = btn_fallback
	if start_button != null:
		_using_button = true
		if not start_button.pressed.is_connected(_on_start_button_pressed):
			start_button.pressed.connect(_on_start_button_pressed)
	if restart_button == null:
		var restart_fallback := get_node_or_null("../UI/RestartButton")
		if restart_fallback is Button:
			restart_button = restart_fallback
	if restart_button != null:
		if not restart_button.pressed.is_connected(_on_restart_button_pressed):
			restart_button.pressed.connect(_on_restart_button_pressed)
	if goal_label == null:
		var label_fallback := get_node_or_null("../UI/GoalReached")
		if label_fallback is Label:
			goal_label = label_fallback
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	_rng.randomize()
	if auto_align_on_start and goal != null and not _using_button:
		_start_alignment()
	_build_sensor_ring()
	_update_sensor_label()
	_update_roboc_label()


func _physics_process(delta: float) -> void:
	if _goal_reached:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		return
	var turn_input := 0.0
	var move_input := 0.0
	_update_clear_flags()
	if _mode == MODE_ALIGN and goal != null:
		var angle := _signed_angle_to_goal()
		var tol := deg_to_rad(maxf(align_tolerance_deg, 0.1))
		if absf(angle) <= tol:
			_start_advance()
		elif _align_dir == 0.0:
			_start_advance()
		elif _align_dir != 0.0 and signf(angle) != _align_dir:
			_start_advance()
		else:
			turn_input = -_align_dir
	elif _mode == MODE_TURN_CLEAR:
		if _front_clear and safe_left_clear and safe_right_clear:
			_start_advance()
		else:
			turn_input = -_turn_dir
	elif _mode == MODE_ADVANCE:
		if _blocked_ahead():
			_clear_streak = 0
			_mode = MODE_TURN_CLEAR
			_set_turn_direction()
		elif global_position.distance_to(_advance_start) >= maxf(advance_distance, 0.01):
			_clear_streak += 1
			if _clear_streak >= 2:
				_clear_streak = 0
				_mode = MODE_ALIGN
				_set_align_direction()
			else:
				_mode = MODE_ADVANCE
				_start_advance()
		else:
			move_input = 1.0
	else:
		if _mode == MODE_IDLE:
			if _routine_active:
				var blocked := _blocked_ahead()
				if blocked:
					_clear_streak = 0
					_mode = MODE_TURN_CLEAR
					_set_turn_direction()
				else:
					_mode = MODE_ALIGN
			else:
				turn_input = Input.get_action_strength("ui_right") - Input.get_action_strength("ui_left")
		elif allow_manual_after_align:
			turn_input = Input.get_action_strength("ui_right") - Input.get_action_strength("ui_left")
			move_input = Input.get_action_strength("ui_up") - Input.get_action_strength("ui_down")

	_apply_movement(turn_input, move_input)
	_update_sensor_label()
	_update_roboc_label()


func _build_sensor_ring() -> void:
	if front_sensor == null:
		return

	for sensor in sensors:
		if sensor != null and sensor != front_sensor:
			sensor.queue_free()
	sensors.clear()

	sensors.append(front_sensor)
	front_sensor.rotation.y = 0.0
	var base_offset := Vector3(0.0, 0.0, -sensor_radius)
	var base_pos := base_offset
	front_sensor.position = Vector3(base_pos.x, front_sensor.position.y, base_pos.z)

	var angle_step: float = maxf(sensor_angle_deg, 1.0)
	var count: int = int(ceil(360.0 / angle_step))
	for i in range(1, count):
		var clone := front_sensor.duplicate()
		clone.name = "sensor_%d" % i
		add_child(clone)
		var angle := deg_to_rad(angle_step * float(i))
		clone.rotation.y = angle
		var offset := Basis(Vector3.UP, angle) * base_offset
		clone.position = Vector3(offset.x, front_sensor.position.y, offset.z)
		sensors.append(clone)

	if front_sensor.has_method("refresh_slice"):
		front_sensor.set("slice_color", Color(0.2, 0.9, 0.2, 0.5))
		front_sensor.call("refresh_slice")
	_assign_safe_sensors()


func _update_sensor_label() -> void:
	if sensor_label == null:
		var fallback := get_node_or_null("../UI/SensorPositions")
		if fallback is Label:
			sensor_label = fallback
	if sensor_label == null:
		return

	var lines: PackedStringArray = PackedStringArray()
	var left_hit := _sensor_hit_name(safe_left)
	safe_left_clear = left_hit == ""
	if left_hit == "":
		left_hit = "none"
	if safe_left != null:
		var pos_left := safe_left.global_position
		lines.append("Safe left: %s (%.2f, %.2f, %.2f) hit: %s clear: %s" % [safe_left.name, pos_left.x, pos_left.y, pos_left.z, left_hit, str(safe_left_clear)])
	else:
		lines.append("Safe left: none clear: false")

	var right_hit := _sensor_hit_name(safe_right)
	safe_right_clear = right_hit == ""
	if right_hit == "":
		right_hit = "none"
	if safe_right != null:
		var pos_right := safe_right.global_position
		lines.append("Safe right: %s (%.2f, %.2f, %.2f) hit: %s clear: %s" % [safe_right.name, pos_right.x, pos_right.y, pos_right.z, right_hit, str(safe_right_clear)])
	else:
		lines.append("Safe right: none clear: false")

	lines.append("")
	lines.append("Sensors (global):")
	for i in sensors.size():
		var sensor := sensors[i]
		if sensor == null:
			continue
		if sensor == safe_left or sensor == safe_right:
			continue
		var pos := sensor.global_position
		var hit_name := _sensor_hit_name(sensor)
		if hit_name == "":
			hit_name = "none"
		lines.append("%s: (%.2f, %.2f, %.2f) hit: %s" % [sensor.name, pos.x, pos.y, pos.z, hit_name])
	sensor_label.text = "\n".join(lines)


func _update_roboc_label() -> void:
	if roboc_label == null:
		var fallback := get_node_or_null("../UI/RoboCPosition")
		if fallback is Label:
			roboc_label = fallback
	if roboc_label == null:
		return
	var pos := global_position
	roboc_label.text = "RoboC: (%.2f, %.2f, %.2f)" % [pos.x, pos.y, pos.z]


func _assign_safe_sensors() -> void:
	safe_left = null
	safe_right = null
	if sensors.size() < 2:
		return
	safe_left = sensors[1]
	safe_right = sensors[sensors.size() - 1]


func _sensor_hit_name(sensor: Node3D) -> String:
	if sensor != null and sensor.has_method("get_last_hit_name"):
		var hit_val: Variant = sensor.get_last_hit_name()
		if hit_val is String:
			return hit_val
	return ""


func _blocked_ahead() -> bool:
	var front_hit := _sensor_hit_name(front_sensor)
	var left_hit := _sensor_hit_name(safe_left)
	var right_hit := _sensor_hit_name(safe_right)
	safe_left_clear = left_hit == ""
	safe_right_clear = right_hit == ""
	_front_clear = front_hit == ""
	return front_hit != "" or left_hit != "" or right_hit != ""


func _update_clear_flags() -> void:
	_blocked_ahead()


func _start_advance() -> void:
	_advance_start = global_position
	_mode = MODE_ADVANCE


func _set_turn_direction() -> void:
	# turn_input = -_turn_dir; right turn => turn_input = 1.0 => _turn_dir = -1.0
	if not safe_left_clear and safe_right_clear:
		_turn_dir = -1.0
	elif not safe_right_clear and safe_left_clear:
		_turn_dir = 1.0
	else:
		_turn_dir = -1.0


func _start_routine() -> void:
	_routine_active = true
	_mode = MODE_ALIGN
	_set_align_direction()


func begin_auto_align() -> void:
	if goal == null:
		var fallback := get_node_or_null("../Goal")
		if fallback is Node3D:
			goal = fallback
	if _using_button:
		return
	if auto_align_on_start and goal != null:
		_start_routine()


func _set_align_direction() -> void:
	var angle := _signed_angle_to_goal()
	var tol := deg_to_rad(maxf(align_tolerance_deg, 0.1))
	if absf(angle) <= tol:
		_align_dir = 0.0
	else:
		_align_dir = signf(angle)


func _start_alignment() -> void:
	_set_align_direction()
	if _align_dir == 0.0:
		_start_advance()
	else:
		_mode = MODE_ALIGN


func _on_start_button_pressed() -> void:
	if _goal_reached:
		return
	if goal == null:
		var fallback := get_node_or_null("../Goal")
		if fallback is Node3D:
			goal = fallback
	if goal == null:
		return
	_start_routine()


func _on_body_entered(body: Node) -> void:
	if _goal_reached or goal == null:
		return
	if body == goal or body.get_parent() == goal:
		_goal_reached = true
		_routine_active = false
		_mode = MODE_IDLE
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		if start_button != null:
			start_button.disabled = true
		if goal_label != null:
			goal_label.text = "Goal alcanzado"


func _on_restart_button_pressed() -> void:
	var new_x: float = _rng.randf_range(-10.0, 10.0)
	var new_z: float = _rng.randf_range(-10.0, 10.0)
	var current := global_position
	global_position = Vector3(new_x, current.y, new_z)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_goal_reached = false
	_routine_active = false
	_mode = MODE_IDLE
	_align_dir = 0.0
	_turn_dir = 0.0
	_clear_streak = 0
	if start_button != null:
		start_button.disabled = false
	if goal_label != null:
		goal_label.text = ""
	_update_sensor_label()
	_update_roboc_label()


func _apply_movement(turn_input: float, move_input: float) -> void:
	if absf(turn_input) > 0.001:
		move_input = 0.0
	var forward := _front_direction()
	linear_velocity = forward * move_input * move_speed
	angular_velocity = Vector3(0.0, -turn_input * turn_speed, 0.0)


func _front_direction() -> Vector3:
	if front_sensor != null:
		var dir := front_sensor.global_position - global_position
		dir.y = 0.0
		if dir.length() > 0.001:
			return dir.normalized()
	var fallback := -global_transform.basis.z
	fallback.y = 0.0
	if fallback.length() < 0.001:
		return Vector3.FORWARD
	return fallback.normalized()


func _signed_angle_to_goal() -> float:
	if goal == null:
		return 0.0
	var to_goal := goal.global_position - global_position
	to_goal.y = 0.0
	if to_goal.length() < 0.001:
		return 0.0
	var front := _front_direction()
	return front.signed_angle_to(to_goal.normalized(), Vector3.UP)
