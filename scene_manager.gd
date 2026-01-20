extends Node3D

@export_file("*.json") var json_path := "res://data/entorno.json"
@export var palette: Array[Color] = [
	Color(0.86, 0.31, 0.32),
	Color(0.24, 0.6, 0.88),
	Color(0.31, 0.76, 0.47)
]
@export var obstacle_height: float = 50.0
@export var obstacle_texture: Texture2D
@export var obstacle_uv_scale: float = 0.1
@export var robot: Node3D
@export var goal: Node3D

func _ready() -> void:
	var data: Dictionary = _load_json()
	if data.is_empty():
		return

	var obstacles: Array = data.get("obstacles", [])
	if obstacles is Array:
		_build_obstacles(obstacles)
	_position_robot(data)
	_position_goal(data)
	if robot != null and robot.has_method("begin_auto_align"):
		robot.call_deferred("begin_auto_align")


func _load_json() -> Dictionary:
	if not FileAccess.file_exists(json_path):
		push_warning("JSON not found: %s" % json_path)
		return {}

	var file: FileAccess = FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		push_warning("Cannot open %s" % json_path)
		return {}

	var parser := JSON.new()
	var err: int = parser.parse(file.get_as_text())
	if err != OK:
		push_warning("JSON parse error %s at line %d" % [parser.get_error_message(), parser.get_error_line()])
		return {}

	var data: Variant = parser.data
	if not (data is Dictionary):
		push_warning("JSON root must be an object.")
		return {}

	return data


func _build_obstacles(obstacles: Array) -> void:
	print_debug("_build_obstacles")
	var obstacles_root: Node3D = Node3D.new()
	obstacles_root.name = "Obstacles"
	add_child(obstacles_root)

	var color_index: int = 0
	var contador: int = 0
	for obstacle in obstacles:
		contador += 1
		print_debug("obstaculo: %d" % contador)
		if not (obstacle is Dictionary):
			continue

		var face: PackedVector2Array = _read_face(obstacle)
		if face.size() < 3:
			continue

		var height := _read_height(obstacle)
		var mesh: ArrayMesh = _extrude_face(face, height)
		if mesh == null:
			continue

		var instance: MeshInstance3D = MeshInstance3D.new()
		instance.name = obstacle.get("name", "Obstacle")
		instance.mesh = mesh
		instance.material_override = _make_material(color_index)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

		var body := RigidBody3D.new()
		body.name = "%sBody" % instance.name
		body.freeze = true
		body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		body.collision_layer = 2
		body.collision_mask = 0
		body.transform = instance.transform
		instance.transform = Transform3D.IDENTITY

		var shape := CollisionShape3D.new()
		var trimesh := mesh.create_trimesh_shape()
		if trimesh is ConcavePolygonShape3D:
			trimesh.backface_collision = true
		shape.shape = trimesh
		body.add_child(shape)
		body.add_child(instance)
		obstacles_root.add_child(body)
		color_index += 1


func _read_face(obstacle: Dictionary) -> PackedVector2Array:
	var face := PackedVector2Array()
	if not obstacle.has("points"):
		return face

	for point_dict in obstacle["points"]:
		if not (point_dict is Dictionary):
			continue
		if not (point_dict.has("x") and point_dict.has("z")):
			continue

		face.append(Vector2(
			float(point_dict["x"]),
			float(point_dict["z"])
		))

	if face.size() > 1 and face[0].is_equal_approx(face[face.size() - 1]):
		face.resize(face.size() - 1)

	if face.size() > 2 and _signed_area_2d(face) < 0.0:
		face.reverse()

	return face


func _read_height(obstacle: Dictionary) -> float:
	var raw: Variant = obstacle.get("height", obstacle_height)
	var height: float = obstacle_height
	if raw is int or raw is float:
		height = float(raw)
	elif raw is String and raw.is_valid_float():
		height = raw.to_float()
	return maxf(height, 0.001)


func _extrude_face(face: PackedVector2Array, height: float) -> ArrayMesh:
	var h: float = maxf(height, 0.001)
	var tri := Geometry2D.triangulate_polygon(face)
	if tri.is_empty():
		push_warning("Could not triangulate polygon with %d points" % face.size())
		return null

	var top := PackedVector3Array()
	var bottom := PackedVector3Array()
	var face_uvs := PackedVector2Array()
	top.resize(face.size())
	bottom.resize(face.size())
	face_uvs.resize(face.size())
	var uv_scale: float = maxf(obstacle_uv_scale, 0.0001)
	for i in face.size():
		top[i] = Vector3(face[i].x, h, face[i].y)
		bottom[i] = Vector3(face[i].x, 0.0, face[i].y)
		face_uvs[i] = Vector2(face[i].x, face[i].y) * uv_scale

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()

	var add_tri := func(a: Vector3, b: Vector3, c: Vector3, n: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2) -> void:
		verts.append_array([a, b, c])
		normals.append_array([n, n, n])
		uvs.append_array([uv_a, uv_b, uv_c])

	# Top face (upwards)
	for i in range(0, tri.size(), 3):
		var a := top[tri[i + 0]]
		var b := top[tri[i + 1]]
		var c := top[tri[i + 2]]
		var uv_a := face_uvs[tri[i + 0]]
		var uv_b := face_uvs[tri[i + 1]]
		var uv_c := face_uvs[tri[i + 2]]
		add_tri.call(a, b, c, Vector3.UP, uv_a, uv_b, uv_c)

	# Bottom face (downwards)
	for i in range(0, tri.size(), 3):
		var a := bottom[tri[i + 2]]
		var b := bottom[tri[i + 1]]
		var c := bottom[tri[i + 0]]
		var uv_a := face_uvs[tri[i + 2]]
		var uv_b := face_uvs[tri[i + 1]]
		var uv_c := face_uvs[tri[i + 0]]
		add_tri.call(a, b, c, Vector3.DOWN, uv_a, uv_b, uv_c)

	# Sides
	var loop := face.duplicate()
	if loop.size() > 1 and not loop[0].is_equal_approx(loop[loop.size() - 1]):
		loop.append(loop[0])

	for i in range(loop.size() - 1):
		var p0 := loop[i]
		var p1 := loop[i + 1]
		var p_top := Vector3(p0.x, h, p0.y)
		var p_top_n := Vector3(p1.x, h, p1.y)
		var p_bot := Vector3(p0.x, 0.0, p0.y)
		var p_bot_n := Vector3(p1.x, 0.0, p1.y)
		var edge := Vector3(p1.x - p0.x, 0.0, p1.y - p0.y)
		var outward := Vector3(edge.z, 0.0, -edge.x)
		if outward.length() < 0.0001:
			outward = Vector3(0, 0, 1)
		else:
			outward = outward.normalized()

		# Triangles wound CCW as seen from outside (outward normal).
		var edge_len: float = p0.distance_to(p1)
		var u0: float = 0.0
		var u1: float = edge_len * uv_scale
		var v0: float = 0.0
		var v1: float = h * uv_scale
		add_tri.call(p_bot, p_top, p_top_n, outward, Vector2(u0, v0), Vector2(u0, v1), Vector2(u1, v1))
		add_tri.call(p_bot, p_top_n, p_bot_n, outward, Vector2(u0, v0), Vector2(u1, v1), Vector2(u1, v0))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _signed_area_2d(points: PackedVector2Array) -> float:
	var area := 0.0
	var count := points.size()
	if count < 3:
		return 0.0
	for i in count:
		var j := (i + 1) % count
		area += points[i].x * points[j].y - points[i].y * points[j].x
	return area * 0.5


func _position_robot(data: Dictionary) -> void:
	if robot == null:
		return
	if not data.has("start"):
		return

	var start_val: Variant = data["start"]
	if not (start_val is Dictionary):
		return

	var start: Dictionary = start_val
	if not (start.has("x") and start.has("z")):
		return

	var current_pos: Vector3 = robot.global_position
	var target_pos := Vector3(
		float(start["x"]),
		current_pos.y,
		float(start["z"])
	)
	robot.global_position = target_pos


func _position_goal(data: Dictionary) -> void:
	if goal == null:
		return
	if not data.has("goal"):
		return

	var goal_val: Variant = data["goal"]
	if not (goal_val is Dictionary):
		return

	var goal_dict: Dictionary = goal_val
	if not (goal_dict.has("x") and goal_dict.has("z")):
		return

	var current_pos: Vector3 = goal.global_position
	var y_val := current_pos.y
	if goal_dict.has("y"):
		y_val = float(goal_dict["y"])
	var target_pos := Vector3(
		float(goal_dict["x"]),
		y_val,
		float(goal_dict["z"])
	)
	goal.global_position = target_pos


func _make_material(index: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_receive_shadows = true
	material.roughness = 0.65
	material.metallic = 0.0
	if obstacle_texture != null:
		material.albedo_texture = obstacle_texture
		material.albedo_color = Color(1, 1, 1)
	elif palette.is_empty():
		material.albedo_color = Color(0.8, 0.3, 0.3)
	else:
		material.albedo_color = palette[index % palette.size()]
	return material
