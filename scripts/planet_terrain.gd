extends Node3D
## Cubed-sphere terrain with distance-based LOD, biomes, ocean, and graphics presets.

signal quality_changed(preset_name: String)

const RADIUS: float = 30000.0
const MAX_HEIGHT: float = 290.0
const OCEAN_OFFSET: float = 0.0

enum Quality { LOW, MEDIUM, HIGH }

var current_quality: Quality = Quality.MEDIUM
var _noise_continental := FastNoiseLite.new()
var _noise_detail := FastNoiseLite.new()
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

var _active_res: int = 28
var _subdiv_per_face: int = 2

func _ready() -> void:
	_setup_noise()
	_setup_materials()
	_create_ocean()
	apply_quality(Quality.MEDIUM)

func _setup_noise() -> void:
	_noise_continental.seed = 4201
	_noise_continental.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_continental.frequency = 0.00028
	_noise_continental.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise_continental.fractal_octaves = 4

	_noise_detail.seed = 9001
	_noise_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_detail.frequency = 0.0014
	_noise_detail.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_noise_detail.fractal_octaves = 3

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
	sphere.radius = RADIUS + OCEAN_OFFSET
	sphere.height = (RADIUS + OCEAN_OFFSET) * 2.0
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
			_subdiv_per_face = 2
			_active_res = 40
			_ocean_material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			_ocean_material.albedo_color = Color(0.07, 0.31, 0.45, 1.0)
			quality_changed.emit("LOW")
		Quality.MEDIUM:
			_subdiv_per_face = 3
			_active_res = 48
			_ocean_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_ocean_material.albedo_color = Color(0.06, 0.36, 0.50, 0.84)
			quality_changed.emit("MEDIUM")
		Quality.HIGH:
			_subdiv_per_face = 4
			_active_res = 56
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

func _get_biome_color(elev: float, unit_dir: Vector3) -> Color:
	var p := unit_dir * RADIUS
	var moist: float = _noise_moisture.get_noise_3d(p.x, p.y, p.z) * 0.5 + 0.5
	var deep_water := Color(0.045, 0.16, 0.27)
	var shallow_water := Color(0.09, 0.31, 0.40)
	var sand := Color(0.76, 0.69, 0.49)
	var meadow := Color(0.32, 0.53, 0.22)
	var forest := Color(0.18, 0.38, 0.16)
	var dry_grass := Color(0.54, 0.56, 0.26)
	var rock := Color(0.43, 0.41, 0.37)
	var moss := Color(0.27, 0.39, 0.20)
	var snow := Color(0.90, 0.92, 0.95)

	if elev < -45.0:
		return deep_water.lerp(shallow_water, smoothstep(-65.0, -35.0, elev))
	if elev < -8.0:
		return shallow_water.lerp(sand, smoothstep(-15.0, 5.0, elev))
	if elev < 18.0:
		var shore_grass := dry_grass.lerp(meadow, clampf(moist * 1.35, 0.0, 1.0))
		return sand.lerp(shore_grass, smoothstep(5.0, 18.0, elev))

	var grass := dry_grass.lerp(meadow, clampf(moist * 1.4, 0.0, 1.0))
	var lowland_color := grass.lerp(forest, clampf((moist - 0.48) * 1.8, 0.0, 1.0))
	if elev < 95.0:
		var foothill := moss.lerp(rock, smoothstep(65.0, 125.0, elev))
		return lowland_color.lerp(foothill, smoothstep(78.0, 98.0, elev))
	if elev < 190.0:
		return moss.lerp(rock, smoothstep(95.0, 175.0, elev))
	if elev < 255.0:
		return rock.lerp(snow, smoothstep(225.0, 275.0, elev))
	return snow

func _build_chunk(face_up: Vector3, axis_a: Vector3, axis_b: Vector3, u0: float, u1: float, v0: float, v1: float, res: int) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var norms: Array[Vector3] = []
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
			verts.append(unit_dir * (RADIUS + elev))
			norms.append(WorldMath.get_surface_normal(unit_dir))
			cols.append(_get_biome_color(elev, unit_dir))

	for y in range(res):
		for x in range(res):
			var i0: int = y * stride + x
			var i1: int = i0 + 1
			var i2: int = i0 + stride
			var i3: int = i2 + 1

			st.set_normal(norms[i0]); st.set_color(cols[i0]); st.add_vertex(verts[i0])
			st.set_normal(norms[i2]); st.set_color(cols[i2]); st.add_vertex(verts[i2])
			st.set_normal(norms[i1]); st.set_color(cols[i1]); st.add_vertex(verts[i1])

			st.set_normal(norms[i1]); st.set_color(cols[i1]); st.add_vertex(verts[i1])
			st.set_normal(norms[i2]); st.set_color(cols[i2]); st.add_vertex(verts[i2])
			st.set_normal(norms[i3]); st.set_color(cols[i3]); st.add_vertex(verts[i3])
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = st.commit()
	mesh_inst.material_override = _terrain_material
	return mesh_inst
