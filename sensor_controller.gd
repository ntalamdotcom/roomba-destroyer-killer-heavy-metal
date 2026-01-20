extends Node3D

@export var slice_radius: float = 6.0
@export var slice_angle_deg: float = 60.0
@export var slice_segments: int = 18
@export var slice_color: Color = Color(0.2, 0.6, 1.0, 0.5)
@export var slice_collision_mask: int = 2
@export var collide_with_areas: bool = false
@export var collide_with_bodies: bool = true
@export var slice_y_offset: float = 0.03

var _slice_instance: MeshInstance3D
var _slice_material: StandardMaterial3D
var last_hit_name: String = ""


func _ready() -> void:
	_build_sensor_slice()


func _physics_process(_delta: float) -> void:
	_update_slice_mesh()


func _build_sensor_slice() -> void:
	var existing := get_node_or_null("SensorSlice")
	if existing != null:
		existing.queue_free()

	var mesh := _make_slice_mesh()
	if mesh == null:
		return

	_slice_material = _make_slice_material()
	_slice_instance = MeshInstance3D.new()
	_slice_instance.name = "SensorSlice"
	_slice_instance.mesh = mesh
	_slice_instance.material_override = _slice_material
	_slice_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_slice_instance)


func _update_slice_mesh() -> void:
	if _slice_instance == null:
		return
	_slice_instance.mesh = _make_slice_mesh()
	if _slice_material != null:
		if last_hit_name == "":
			_slice_material.albedo_color = slice_color
		else:
			_slice_material.albedo_color = Color(1.0, 0.2, 0.2, slice_color.a)


func refresh_slice() -> void:
	if _slice_material != null:
		_slice_material.albedo_color = slice_color
	_update_slice_mesh()


func _make_slice_mesh() -> ArrayMesh:
	var radius: float = maxf(slice_radius, 0.001)
	var angle_deg: float = maxf(slice_angle_deg, 1.0)
	var segs: int = max(slice_segments, 1)
	var half := deg_to_rad(angle_deg * 0.5)
	var step: float = (half * 2.0) / float(segs)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()

	var space_state := get_world_3d().direct_space_state
	var origin_global: Vector3 = global_transform.origin
	var basis_global: Basis = global_transform.basis
	var closest_hit := radius
	var closest_name := ""

	for i in range(segs):
		var a0: float = -half + step * float(i)
		var a1: float = a0 + step
		var dir0_local := Vector3(sin(a0), 0.0, -cos(a0))
		var dir1_local := Vector3(sin(a1), 0.0, -cos(a1))
		var hit0 := _ray_clip(radius, dir0_local, origin_global, basis_global, space_state)
		var hit1 := _ray_clip(radius, dir1_local, origin_global, basis_global, space_state)
		if hit0["dist"] < closest_hit:
			closest_hit = hit0["dist"]
			closest_name = hit0["name"]
		if hit1["dist"] < closest_hit:
			closest_hit = hit1["dist"]
			closest_name = hit1["name"]
		var p0: Vector3 = hit0["local"]
		var p1: Vector3 = hit1["local"]
		verts.append_array([Vector3(0.0, slice_y_offset, 0.0), p0 + Vector3(0.0, slice_y_offset, 0.0), p1 + Vector3(0.0, slice_y_offset, 0.0)])
		normals.append_array([Vector3.UP, Vector3.UP, Vector3.UP])

	last_hit_name = closest_name

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _ray_clip(max_radius: float, dir_local: Vector3, origin_global: Vector3, basis_global: Basis, space_state: PhysicsDirectSpaceState3D) -> Dictionary:
	var dir_global := basis_global * dir_local
	var end_global := origin_global + dir_global * max_radius
	var exclude := [self]
	if _slice_instance != null:
		exclude.append(_slice_instance)
	var query := PhysicsRayQueryParameters3D.create(origin_global, end_global, slice_collision_mask, exclude)
	query.collide_with_areas = collide_with_areas
	query.collide_with_bodies = collide_with_bodies
	if query.has_method("set_hit_from_inside"):
		query.set_hit_from_inside(true)
	if query.has_method("set_hit_back_faces"):
		query.set_hit_back_faces(true)
	var hit := space_state.intersect_ray(query)
	if hit.is_empty():
		return {"local": dir_local * max_radius, "dist": max_radius, "name": ""}
	var dist: float = origin_global.distance_to(hit["position"])
	var hit_name := ""
	if hit.has("collider") and hit["collider"] != null:
		hit_name = str(hit["collider"].name)
	return {"local": dir_local * dist, "dist": dist, "name": hit_name}


func get_last_hit_name() -> String:
	return last_hit_name


func _make_slice_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.disable_receive_shadows = true
	material.albedo_color = slice_color
	return material
