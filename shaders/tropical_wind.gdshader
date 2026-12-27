shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform float wind_strength : hint_range(0.0, 2.0) = 0.35;
uniform vec2 wind_direction = vec2(0.8, 0.6);
uniform float wind_speed : hint_range(0.1, 4.0) = 1.2;
uniform float sway_height_start : hint_range(0.0, 5.0) = 0.15;
uniform float sway_amplitude : hint_range(0.0, 1.0) = 0.18;
uniform int wind_quality : hint_range(0, 2) = 1; // 0=LOW, 1=MED, 2=HIGH

uniform vec4 albedo_color : source_color = vec4(0.18, 0.42, 0.16, 1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_texture = false;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.35;

void vertex() {
	float height_weight = clamp((VERTEX.y - sway_height_start) * 0.6, 0.0, 1.0);
	float phase = TIME * wind_speed + MODEL_MATRIX[3].x * 0.13 + MODEL_MATRIX[3].z * 0.17;
	vec2 dir = normalize(wind_direction + vec2(0.0001));
	float wave = sin(phase);
	if (wind_quality >= 1) {
		wave += 0.35 * sin(phase * 2.13 + VERTEX.x * 1.4 + VERTEX.z * 1.1);
	}
	if (wind_quality >= 2) {
		wave += 0.18 * cos(phase * 3.7 + VERTEX.y * 2.3);
	}
	float disp = wave * sway_amplitude * wind_strength * height_weight * height_weight;
	VERTEX.x += dir.x * disp;
	VERTEX.z += dir.y * disp;
}

void fragment() {
	vec4 col = albedo_color;
	if (use_texture) {
		vec4 t = texture(albedo_tex, UV);
		col *= t;
		if (col.a < alpha_scissor_threshold) {
			discard;
		}
	}
	ALBEDO = col.rgb;
	ROUGHNESS = 0.78;
}
