extends Node3D
## Quality-scaled cubed-sphere terrain with shared WorldMath elevation and dry-world mode.

signal quality_changed(preset_name: String)

const MAX_HEIGHT: float = 290.0
const OCEAN_OFFSET: float = 0.0
const DRY_WORLD: bool = false

enum Quality { LOW, MEDIUM, HIGH }

var current_quality: Quality = Quality.MEDIUM
var _noise_moisture := FastNoiseLite.new()

var _terrain_material := StandardMaterial3D.new()
var _ocean_material := StandardMaterial3D.new()
var _chunks: Array[MeshInstance3D] = []
var _ocean_mesh: MeshInstance3D

# 6 cube face normals + right/up bases
const FACE_DIRS: Array[Vector3] = [
	Vector3.UP,
	Vector3.DOWN,
	Vector3.LEFT,
	Vector3.RIGHT,
	Vector3.FORWARD,
	Vector3.BACK,
]

var _active_res: int = 160
var _subdiv_per_face: int = 1

func _ready() -> void:
	_setup_noise()
	_setup_materials()
	if not DRY_WORLD:
		_create_ocean()
	apply_quality(Quality.MEDIUM)

func _setup_noise() -> void:
	_noise_moisture.seed = 1337
	_noise_moisture.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_moisture.frequency = 0.00038
	_noise_moisture.fractal_octaves = 2

func _setup_materials() -> void:
	_terrain_material.vertex_color_use_as_albedo = true
	_terrain_material.roughness = 0.88
	_terrain_material.metallic = 0.02

	_ocean_material.albedo_color = Color(0.06, 0.34, 0.48, 0.82)
	_ocean_material.roughness = 0.14
	_ocean_material.metallic = 0.08
	_ocean_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

func _create_ocean() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = WorldMath.PLANET_RADIUS + OCEAN_OFFSET
	sphere.height = (WorldMath.PLANET_RADIUS + OCEAN_OFFSET) * 2.0
	sphere.radial_segments = 64
	sphere.rings = 32
	_ocean_mesh = MeshInstance3D.new()
	_ocean_mesh.mesh = sphere
	_ocean_mesh.material_override = _ocean_material
	_ocean_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ocean_mesh)

func apply_quality(preset: Quality) -> void:
	current_quality = preset
	match preset:
		Quality.LOW:
			_subdiv_per_face = 1
			_active_res = 128
			_ocean_material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			_ocean_material.albedo_color = Color(0.07, 0.31, 0.45, 1.0)
			quality_changed.emit("LOW")
		Quality.MEDIUM:
			_subdiv_per_face = 1
			_active_res = 160
			_ocean_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_ocean_material.albedo_color = Color(0.06, 0.36, 0.50, 0.84)
			quality_changed.emit("MEDIUM")
		Quality.HIGH:
			_subdiv_per_face = 1
			_active_res = 192
			_ocean_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_ocean_material.albedo_color = Color(0.05, 0.38, 0.53, 0.80)
			quality_changed.emit("HIGH")
	_rebuild_planet()

func _rebuild_planet() -> void:
	for c in _chunks:
		c.queue_free()
	_chunks.clear()

	for face_up in FACE_DIRS:
		var axis_a := Vector3(face_up.y, face_up.z, face_up.x)
		var axis_b := face_up.cross(axis_a)
		for ix in range(_subdiv_per_face):
			for iy in range(_subdiv_per_face):
				var u0: float = -1.0 + 2.0 * float(ix) / float(_subdiv_per_face)
				var u1: float = -1.0 + 2.0 * float(ix + 1) / float(_subdiv_per_face)
				var v0: float = -1.0 + 2.0 * float(iy) / float(_subdiv_per_face)
				var v1: float = -1.0 + 2.0 * float(iy + 1) / float(_subdiv_per_face)
				var chunk := _build_chunk(face_up, axis_a, axis_b, u0, u1, v0, v1, _active_res)
				add_child(chunk)
				_chunks.append(chunk)

func get_elevation(unit_dir: Vector3) -> float:
	return WorldMath.get_elevation(unit_dir)

func get_surface_radius(unit_dir: Vector3) -> float:
	return WorldMath.get_surface_radius(unit_dir)

func get_surface_normal(unit_dir: Vector3) -> Vector3:
	return WorldMath.get_surface_normal(unit_dir)

func _get_biome_color(_elev: float, unit_dir: Vector3) -> Color:
	var biome := int(WorldMath.get_vegetation_biome(unit_dir))
	match biome:
		WorldMath.VegetationBiome.OCEAN:
			return Color(0.34, 0.30, 0.24)
		WorldMath.VegetationBiome.BEACH:
			return Color(0.72, 0.65, 0.46)
		WorldMath.VegetationBiome.GRASSLAND:
			return Color(0.43, 0.52, 0.23)
		WorldMath.VegetationBiome.FOREST:
			return Color(0.18, 0.36, 0.14)
		WorldMath.VegetationBiome.FOOTHILL:
			return Color(0.29, 0.40, 0.22)
		WorldMath.VegetationBiome.MOUNTAIN:
			return Color(0.43, 0.41, 0.37)
		_:
			return Color(0.82, 0.84, 0.85)

func _build_chunk(face_up: Vector3, axis_a: Vector3, axis_b: Vector3, u0: float, u1: float, v0: float, v1: float, res: int) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var cols: Array[Color] = []
	var stride: int = res + 1

	for y in range(stride):
		var tv: float = float(y) / float(res)
		var v: float = lerpf(v0, v1, tv)
		for x in range(stride):
			var tu: float = float(x) / float(res)
			var u: float = lerpf(u0, u1, tu)
			var cube_pt: Vector3 = face_up + u * axis_a + v * axis_b
			var unit_dir: Vector3 = cube_pt.normalized()
			var elev: float = get_elevation(unit_dir)
			verts.append(unit_dir * get_surface_radius(unit_dir))
			cols.append(_get_biome_color(elev, unit_dir))

	for y in range(res):
		for x in range(res):
			var i0: int = y * stride + x
			var i1: int = i0 + 1
			var i2: int = i0 + stride
			var i3: int = i2 + 1

			st.set_color(cols[i0]); st.add_vertex(verts[i0])
			st.set_color(cols[i2]); st.add_vertex(verts[i2])
			st.set_color(cols[i1]); st.add_vertex(verts[i1])

			st.set_color(cols[i1]); st.add_vertex(verts[i1])
			st.set_color(cols[i2]); st.add_vertex(verts[i2])
			st.set_color(cols[i3]); st.add_vertex(verts[i3])

	st.generate_normals()
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = st.commit()
	mesh_inst.material_override = _terrain_material
	# Give rendered ground a real static collision surface.
	mesh_inst.create_trimesh_collision()
	return mesh_inst
