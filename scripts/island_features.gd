extends Node3D
## Visible island infrastructure: three surface streams and a walkable mountain trail.

var _water := StandardMaterial3D.new()
var _path := StandardMaterial3D.new()

func _ready() -> void:
	_water.albedo_color = Color(0.10, 0.42, 0.58, 0.92)
	_water.roughness = 0.18
	_water.metallic = 0.04
	_water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_water.cull_mode = BaseMaterial3D.CULL_DISABLED
	_path.albedo_color = Color(0.43, 0.34, 0.22)
	_path.roughness = 1.0
	_path.cull_mode = BaseMaterial3D.CULL_DISABLED
	_create_streams()
	_create_trails()

func _dir(p: Vector2) -> Vector3:
	return WorldMath.direction_at_local(p.x, p.y)

func _surface(p: Vector2, lift: float = 0.12) -> Vector3:
	var d := _dir(p)
	return d * (WorldMath.get_surface_radius(d) + lift)

func _ribbon(points: PackedVector2Array, width: float, material: Material, name_value: String, lift: float) -> void:
	if points.size() < 2:
		return
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in range(points.size()):
		var before: Vector2 = points[maxi(0, i - 1)]
		var after: Vector2 = points[mini(points.size() - 1, i + 1)]
		var tangent := (after - before).normalized()
		var side := Vector2(-tangent.y, tangent.x) * width * 0.5
		var left_point := points[i] + side
		var right_point := points[i] - side
		vertices.append(_surface(left_point, lift))
		vertices.append(_surface(right_point, lift))
		normals.append(WorldMath.get_surface_normal(_dir(left_point)))
		normals.append(WorldMath.get_surface_normal(_dir(right_point)))
		if i < points.size() - 1:
			var base := i * 2
			indices.append_array(PackedInt32Array([base, base + 2, base + 1, base + 1, base + 2, base + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.name = name_value
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func _create_streams() -> void:
	var origin := Vector2(150.0, 0.0)
	for i in range(3):
		var a := 2.45 + float(i) * 0.85
		var start := origin + Vector2(cos(a), sin(a)) * 18.0
		var finish := Vector2(cos(a + 1.1), sin(a + 1.1)) * 188.0
		var points := PackedVector2Array()
		for step in range(41):
			var t := float(step) / 40.0
			var p := start.lerp(finish, t)
			points.append(p)
		_ribbon(points, 2.4 if i == 1 else 1.8, _water, "Stream_%d" % (i + 1), 0.24)

func _create_trails() -> void:
	# Main footpath crosses the island and climbs the outer-edge mountain by a gentle switchback.
	var main := PackedVector2Array([
		Vector2(-174, -22), Vector2(-145, -16), Vector2(-112, -9),
		Vector2(-82, 2), Vector2(-48, 10), Vector2(-15, 17),
		Vector2(18, 23), Vector2(48, 20), Vector2(62, 12), Vector2(75, 0)
	])
	# Two broad switchback loops gradually tighten toward the summit, keeping the climb walkable.
	for step in range(1, 49):
		var t := float(step) / 48.0
		var radius := lerpf(75.0, 3.0, t)
		var angle := PI + TAU * 2.0 * t
		main.append(Vector2(150.0, 0.0) + Vector2(cos(angle), sin(angle)) * radius)
	_ribbon(main, 3.2, _path, "Island_Main_Trail", 0.32)
	# A second cross-island route gives access to the southern forest and stream crossings.
	var cross := PackedVector2Array([
		Vector2(-160, 76), Vector2(-126, 66), Vector2(-92, 55),
		Vector2(-58, 43), Vector2(-24, 31), Vector2(12, 18),
		Vector2(48, 6), Vector2(82, -8), Vector2(116, -22),
		Vector2(150, -38), Vector2(178, -54)
	])
	_ribbon(cross, 2.4, _path, "Island_Cross_Trail", 0.34)
