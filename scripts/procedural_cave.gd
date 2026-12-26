extends Node3D
## Photorealistic-cinematic procedural empty natural cave for ADAM (Godot 4.3 Mobile).
## Features: procedural PBR normal & roughness maps, vertex-colored strata/moss/AO,
## damp floor gradient, sealed arched entrance lip, walkable collision, ZERO interior props.

@export var cave_width: float = 5.6       # inner width (meters)
@export var cave_height: float = 3.9      # inner ceiling height (meters)
@export var cave_depth: float = 8.4       # tunnel depth (+Z entrance to -Z back wall)
@export var shell_thickness: float = 2.9  # thick cliff rock shell
@export var segments_u: int = 28          # arch resolution
@export var segments_v: int = 22          # depth resolution

var _macro_noise := FastNoiseLite.new()
var _strata_noise := FastNoiseLite.new()
var _micro_noise := FastNoiseLite.new()

func _ready() -> void:
	_setup_noise()
	_build_cave()

func _setup_noise() -> void:
	_macro_noise.seed = 7701
	_macro_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_macro_noise.frequency = 0.24
	_macro_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_macro_noise.fractal_octaves = 4

	_strata_noise.seed = 4421
	_strata_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_strata_noise.frequency = 0.72
	_strata_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_strata_noise.fractal_octaves = 3

	_micro_noise.seed = 9183
	_micro_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_micro_noise.frequency = 0.08
	_micro_noise.fractal_octaves = 4

func get_entrance_local_pos() -> Vector3:
	return Vector3(0.0, 0.2, cave_depth * 0.5 + 1.9)

func get_interior_local_pos() -> Vector3:
	return Vector3(0.0, 0.2, -cave_depth * 0.12)

func _create_rock_normal_tex(bump_strength: float) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = 3319
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.055
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = bump_strength
	tex.noise = n
	return tex

func _create_rock_roughness_tex() -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = 5507
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.04
	n.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = n
	return tex

func _build_cave() -> void:
	var normal_outer := _create_rock_normal_tex(5.5)
	var normal_inner := _create_rock_normal_tex(4.2)
	var rough_tex := _create_rock_roughness_tex()

	var inner_mat := StandardMaterial3D.new()
	inner_mat.vertex_color_use_as_albedo = true
	inner_mat.roughness = 0.88
	inner_mat.roughness_texture = rough_tex
	inner_mat.normal_enabled = true
	inner_mat.normal_scale = 1.15
	inner_mat.normal_texture = normal_inner
	inner_mat.metallic = 0.03
	inner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var outer_mat := StandardMaterial3D.new()
	outer_mat.vertex_color_use_as_albedo = true
	outer_mat.roughness = 0.92
	outer_mat.roughness_texture = rough_tex
	outer_mat.normal_enabled = true
	outer_mat.normal_scale = 1.35
	outer_mat.normal_texture = normal_outer
	outer_mat.metallic = 0.02

	var inner_mesh := _generate_chamber(false)
	var outer_mesh := _generate_chamber(true)
	var lip_mesh := _generate_entrance_lip()

	var inner_inst := MeshInstance3D.new()
	inner_inst.name = "CaveInterior"
	inner_inst.mesh = inner_mesh
	inner_inst.material_override = inner_mat
	inner_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(inner_inst)

	var outer_inst := MeshInstance3D.new()
	outer_inst.name = "CaveExteriorCliff"
	outer_inst.mesh = outer_mesh
	outer_inst.material_override = outer_mat
	outer_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(outer_inst)

	var lip_inst := MeshInstance3D.new()
	lip_inst.name = "CaveEntranceLip"
	lip_inst.mesh = lip_mesh
	lip_inst.material_override = outer_mat
	lip_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(lip_inst)

	var floor_mesh := _generate_floor()
	var floor_inst := MeshInstance3D.new()
	floor_inst.name = "CaveFloorVisual"
	floor_inst.mesh = floor_mesh
	floor_inst.material_override = inner_mat
	add_child(floor_inst)

	var wall_body := StaticBody3D.new()
	wall_body.name = "CaveCollision"
	var wall_shape := CollisionShape3D.new()
	wall_shape.shape = inner_mesh.create_trimesh_shape()
	wall_body.add_child(wall_shape)
	add_child(wall_body)

	var floor_body := StaticBody3D.new()
	floor_body.name = "CaveFloorCollision"
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(cave_width * 0.98, 0.65, cave_depth + 2.6)
	floor_shape.shape = box
	floor_shape.position = Vector3(0.0, -0.32, 0.4)
	floor_body.add_child(floor_shape)
	add_child(floor_body)

func _arch_point(u: float, v: float, is_outer: bool) -> Vector3:
	var angle: float = PI * u
	var half_w: float = cave_width * 0.5
	var h: float = cave_height
	var depth_profile: float = 0.90 + 0.16 * sin(v * PI) + 0.10 * v
	if v < 0.18:
		depth_profile *= smoothstep(0.0, 0.18, v)

	var r_x: float = half_w * depth_profile
	var r_y: float = h * depth_profile
	if is_outer:
		var taper: float = 0.86 + 0.42 * (1.0 - v * 0.45)
		r_x += shell_thickness * taper
		r_y += shell_thickness * (taper + 0.18)

	var px: float = -cos(angle) * r_x
	var py: float = sin(angle) * r_y
	var pz: float = lerpf(-cave_depth * 0.5, cave_depth * 0.5, v)
	if is_outer and v > 0.78:
		pz += smoothstep(0.78, 1.0, v) * sin(angle) * 0.95

	var n_macro: float = _macro_noise.get_noise_3d(px, py, pz)
	var n_strata: float = _strata_noise.get_noise_3d(px * 0.6, py * 2.2, pz * 0.6)
	var amp_macro: float = 0.95 if is_outer else 0.34
	var amp_strata: float = 0.38 if is_outer else 0.14

	if py > 0.20:
		var disp: float = n_macro * amp_macro + n_strata * amp_strata
		var radial := Vector2(px, py).normalized()
		px += radial.x * disp
		py += radial.y * disp * 0.78
	else:
		py = 0.0

	return Vector3(px, py, pz)

func _inner_color(p: Vector3, v: float) -> Color:
	var warm_mouth := Color(0.42, 0.37, 0.31)
	var mid_limestone := Color(0.24, 0.23, 0.22)
	var deep_shadow := Color(0.11, 0.11, 0.12)
	var damp_base := Color(0.16, 0.17, 0.15)
	var depth_t: float = smoothstep(0.05, 0.96, v)
	var base := deep_shadow.lerp(mid_limestone, smoothstep(0.0, 0.65, depth_t))
	base = base.lerp(warm_mouth, smoothstep(0.62, 1.0, depth_t))
	var s: float = _strata_noise.get_noise_3d(p.x * 0.7, p.y * 2.4, p.z * 0.7) * 0.5 + 0.5
	base = base.lerp(base * 1.18, s * 0.35)
	var floor_ao: float = 1.0 - smoothstep(0.0, 1.25, p.y)
	base = base.lerp(damp_base, floor_ao * 0.45)
	return base

func _outer_color(p: Vector3, u: float, v: float) -> Color:
	var sandstone := Color(0.49, 0.44, 0.36)
	var weathered_slate := Color(0.32, 0.31, 0.29)
	var moss := Color(0.24, 0.33, 0.19)
	var soil_base := Color(0.36, 0.30, 0.23)
	var strata: float = sin(p.y * 2.1 + _macro_noise.get_noise_3d(p.x, p.y, p.z) * 2.6) * 0.5 + 0.5
	var c := weathered_slate.lerp(sandstone, strata)
	var top_mask: float = smoothstep(0.22, 0.78, sin(PI * u))
	var moss_noise: float = _macro_noise.get_noise_3d(p.x * 1.2, p.y * 1.2, p.z * 1.2) * 0.5 + 0.5
	c = c.lerp(moss, top_mask * clampf(moss_noise * 1.15 - 0.18, 0.0, 0.72))
	var foot_mask: float = 1.0 - smoothstep(0.0, 1.4, p.y)
	c = c.lerp(soil_base, foot_mask * 0.55)
	if v > 0.85:
		c = c.lerp(sandstone * 1.06, smoothstep(0.85, 1.0, v) * 0.25)
	return c

func _generate_chamber(is_outer: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid: Array = []
	var cols: Array = []
	for iv in range(segments_v + 1):
		var v: float = float(iv) / float(segments_v)
		var row: Array[Vector3] = []
		var crow: Array[Color] = []
		for iu in range(segments_u + 1):
			var u: float = float(iu) / float(segments_u)
			var pt := _arch_point(u, v, is_outer)
			row.append(pt)
			crow.append(_outer_color(pt, u, v) if is_outer else _inner_color(pt, v))
		grid.append(row)
		cols.append(crow)
	for iv in range(segments_v):
		for iu in range(segments_u):
			var p00: Vector3 = grid[iv][iu]
			var p10: Vector3 = grid[iv][iu + 1]
			var p01: Vector3 = grid[iv + 1][iu]
			var p11: Vector3 = grid[iv + 1][iu + 1]
			var c00: Color = cols[iv][iu]
			var c10: Color = cols[iv][iu + 1]
			var c01: Color = cols[iv + 1][iu]
			var c11: Color = cols[iv + 1][iu + 1]
			var uv00 := Vector2(float(iu) / segments_u * 3.0, float(iv) / segments_v * 3.0)
			var uv10 := Vector2(float(iu + 1) / segments_u * 3.0, float(iv) / segments_v * 3.0)
			var uv01 := Vector2(float(iu) / segments_u * 3.0, float(iv + 1) / segments_v * 3.0)
			var uv11 := Vector2(float(iu + 1) / segments_u * 3.0, float(iv + 1) / segments_v * 3.0)
			if is_outer:
				st.set_color(c00); st.set_uv(uv00); st.add_vertex(p00)
				st.set_color(c01); st.set_uv(uv01); st.add_vertex(p01)
				st.set_color(c10); st.set_uv(uv10); st.add_vertex(p10)
				st.set_color(c10); st.set_uv(uv10); st.add_vertex(p10)
				st.set_color(c01); st.set_uv(uv01); st.add_vertex(p01)
				st.set_color(c11); st.set_uv(uv11); st.add_vertex(p11)
			else:
				st.set_color(c00); st.set_uv(uv00); st.add_vertex(p00)
				st.set_color(c10); st.set_uv(uv10); st.add_vertex(p10)
				st.set_color(c01); st.set_uv(uv01); st.add_vertex(p01)
				st.set_color(c10); st.set_uv(uv10); st.add_vertex(p10)
				st.set_color(c11); st.set_uv(uv11); st.add_vertex(p11)
				st.set_color(c01); st.set_uv(uv01); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()

func _generate_entrance_lip() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iu in range(segments_u):
		var u0: float = float(iu) / float(segments_u)
		var u1: float = float(iu + 1) / float(segments_u)
		var i0 := _arch_point(u0, 1.0, false)
		var i1 := _arch_point(u1, 1.0, false)
		var o0 := _arch_point(u0, 1.0, true)
		var o1 := _arch_point(u1, 1.0, true)
		var ci0 := _inner_color(i0, 1.0)
		var ci1 := _inner_color(i1, 1.0)
		var co0 := _outer_color(o0, u0, 1.0)
		var co1 := _outer_color(o1, u1, 1.0)
		st.set_color(ci0); st.set_uv(Vector2(u0 * 2.0, 0.0)); st.add_vertex(i0)
		st.set_color(co0); st.set_uv(Vector2(u0 * 2.0, 1.0)); st.add_vertex(o0)
		st.set_color(ci1); st.set_uv(Vector2(u1 * 2.0, 0.0)); st.add_vertex(i1)
		st.set_color(ci1); st.set_uv(Vector2(u1 * 2.0, 0.0)); st.add_vertex(i1)
		st.set_color(co0); st.set_uv(Vector2(u0 * 2.0, 1.0)); st.add_vertex(o0)
		st.set_color(co1); st.set_uv(Vector2(u1 * 2.0, 1.0)); st.add_vertex(o1)
	st.generate_normals()
	return st.commit()

func _generate_floor() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx: int = 12
	var nz: int = 16
	var half_w: float = cave_width * 0.56
	var z_start: float = -cave_depth * 0.52
	var z_end: float = cave_depth * 0.56
	var warm_dirt := Color(0.41, 0.35, 0.27)
	var cool_slate := Color(0.20, 0.19, 0.18)
	var verts: Array = []
	var cols: Array = []
	for iz in range(nz + 1):
		var tz: float = float(iz) / float(nz)
		var pz: float = lerpf(z_start, z_end, tz)
		var vrow: Array[Vector3] = []
		var crow: Array[Color] = []
		for ix in range(nx + 1):
			var tx: float = float(ix) / float(nx)
			var px: float = lerpf(-half_w, half_w, tx)
			var bump: float = _macro_noise.get_noise_3d(px * 1.4, 0.0, pz * 1.4) * 0.08
			var pt := Vector3(px, bump, pz)
			vrow.append(pt)
			var edge_ao: float = absf(tx * 2.0 - 1.0)
			var c := cool_slate.lerp(warm_dirt, smoothstep(0.1, 0.98, tz))
			c = c.lerp(cool_slate * 0.72, edge_ao * 0.52)
			crow.append(c)
		verts.append(vrow)
		cols.append(crow)
	for iz in range(nz):
		for ix in range(nx):
			var p00: Vector3 = verts[iz][ix]
			var p10: Vector3 = verts[iz][ix + 1]
			var p01: Vector3 = verts[iz + 1][ix]
			var p11: Vector3 = verts[iz + 1][ix + 1]
			var c00: Color = cols[iz][ix]
			var c10: Color = cols[iz][ix + 1]
			var c01: Color = cols[iz + 1][ix]
			var c11: Color = cols[iz + 1][ix + 1]
			st.set_color(c00); st.set_uv(Vector2(float(ix) / nx * 3.0, float(iz) / nz * 3.0)); st.add_vertex(p00)
			st.set_color(c10); st.set_uv(Vector2(float(ix + 1) / nx * 3.0, float(iz) / nz * 3.0)); st.add_vertex(p10)
			st.set_color(c01); st.set_uv(Vector2(float(ix) / nx * 3.0, float(iz + 1) / nz * 3.0)); st.add_vertex(p01)
			st.set_color(c10); st.set_uv(Vector2(float(ix + 1) / nx * 3.0, float(iz) / nz * 3.0)); st.add_vertex(p10)
			st.set_color(c11); st.set_uv(Vector2(float(ix + 1) / nx * 3.0, float(iz + 1) / nz * 3.0)); st.add_vertex(p11)
			st.set_color(c01); st.set_uv(Vector2(float(ix) / nx * 3.0, float(iz + 1) / nz * 3.0)); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()
