shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

group_uniforms Textures;
// 타일 가능한 잔디 디테일 텍스처 (RGB에 결/패치 질감, 없으면 없어도 동작)
uniform sampler2D grass_detail_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_detail_tex = true;
// 선택: 노멀 맵 텍스처 (없으면 use_normal_tex = false)
uniform sampler2D grass_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_normal_tex = false;

group_uniforms Pitch_Base;
uniform vec3 grass_light : source_color = vec3(0.12, 0.30, 0.07);
uniform vec3 grass_dark  : source_color = vec3(0.06, 0.18, 0.04);
uniform vec3 worn_tint   : source_color = vec3(0.16, 0.13, 0.08);
uniform int stripe_mode : hint_range(0, 2) = 0; // 0: 가로, 1: 세로, 2: 체크
uniform float stripe_count = 22.0;
uniform float stripe_contrast : hint_range(0.0, 1.0) = 0.65;
uniform float stripe_softness : hint_range(0.001, 0.08) = 0.012;
uniform float field_width = 68.0;
uniform float field_length = 105.0;

group_uniforms Detail_And_Distance_Fade;
// 월드 1미터당 텍스처 반복 횟수 (예: 2.0이면 0.5m마다 1회 반복)
uniform float detail_tiling = 2.5;
uniform float detail_strength : hint_range(0.0, 1.0) = 0.45;
uniform float wear_amount : hint_range(0.0, 1.0) = 0.25;
// 카메라 거리 기준 근거리 디테일 유지 구간 ~ 원거리 페이드 완료 구간 (미터)
uniform float fade_start_dist = 10.0;
uniform float fade_end_dist = 35.0;
uniform float near_roughness : hint_range(0.3, 1.0) = 0.85;
uniform float far_roughness : hint_range(0.3, 1.0) = 0.92;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.56);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void fragment() {
	// 1. 경기장 기준 정규화 좌표 (줄무늬용)
	vec2 uv_field = vec2(
		clamp(world_pos.x / max(field_width, 0.001) + 0.5, 0.0, 1.0),
		clamp(world_pos.z / max(field_length, 0.001) + 0.5, 0.0, 1.0)
	);

	float sx = smoothstep(0.5 - stripe_softness, 0.5 + stripe_softness, fract(uv_field.x * stripe_count * 0.5));
	float sy = smoothstep(0.5 - stripe_softness, 0.5 + stripe_softness, fract(uv_field.y * stripe_count * 0.5));
	float stripe = (stripe_mode == 1) ? sx : ((stripe_mode == 2) ? abs(sx - sy) : sy);
	float stripe_mix = mix(0.5, stripe, stripe_contrast);

	// 2. 카메라 거리 기반 디테일 가중치 (1.0 = 근거리 풀 디테일, 0.0 = 원거리 단순화)
	float cam_dist = length(VERTEX);
	float detail_weight = 1.0 - smoothstep(fade_start_dist, fade_end_dist, cam_dist);

	// 3. 타일 텍스처 또는 경량 노이즈로 잔디 결 샘플링
	vec2 detail_uv = world_pos.xz * detail_tiling;
	float tex_lum = 0.5;
	if (use_detail_tex) {
		vec3 tex_col = texture(grass_detail_tex, detail_uv).rgb;
		tex_lum = dot(tex_col, vec3(0.299, 0.587, 0.114));
	} else {
		float n_coarse = noise2d(world_pos.xz * 1.6);
		float n_fine = noise2d(world_pos.xz * 9.0);
		tex_lum = n_coarse * 0.55 + n_fine * 0.45;
	}

	// 4. 넓은 구역 마모/얼룩 패치 (원거리에서도 자연스러운 변화 유지)
	float patch_n = noise2d(world_pos.xz * 0.12);
	float wear_mask = smoothstep(0.65, 0.88, patch_n) * wear_amount;

	// 5. 최종 컬러 합성 (거리에 따라 근거리 결 디테일 페이드)
	vec3 base_col = mix(grass_dark, grass_light, stripe_mix);
	base_col *= mix(0.88, 1.12, patch_n);

	float effective_detail = detail_strength * detail_weight;
	float grain_mod = mix(1.0 - effective_detail * 0.65, 1.0 + effective_detail * 0.65, tex_lum);
	vec3 final_col = mix(base_col * grain_mod, worn_tint, wear_mask);

	ALBEDO = clamp(final_col, vec3(0.0), vec3(1.0));

	// 6. 노멀 맵도 거리에 맞춰 페이드 (원거리 자글거림 방지)
	if (use_normal_tex && detail_weight > 0.01) {
		vec3 n_sample = texture(grass_normal_tex, detail_uv).xyz;
		NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), n_sample, detail_weight);
		NORMAL_MAP_DEPTH = 1.0;
	}

	// 7. 거칠기 및 스펙큘러
	float r_val = mix(far_roughness, near_roughness, detail_weight);
	ROUGHNESS = clamp(r_val + (0.5 - tex_lum) * 0.08 * detail_weight, 0.45, 0.98);
	METALLIC = 0.0;
	SPECULAR = 0.25;
}