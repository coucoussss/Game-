shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// EntityDistortion.gdshader — Skinning anatomique GPU continu sans couture (COLOR_0)
// + Textures biologiques PBR 1K au demi-millimetre (ventouses, veines, lesions, fibres)
// + Diffusion sous-cutanee (Subsurface Rim) & micro-saccades spatio-temporelles.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float use_textures : hint_range(0.0, 1.0) = 1.0;

uniform vec4 base_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 sss_color : source_color = vec4(0.55, 0.18, 0.12, 1.0);
uniform float rough_override : hint_range(0.0, 1.0) = 0.0;
uniform float normal_depth : hint_range(0.0, 3.0) = 1.45;

// Parametres biomecaniques mis a jour chaque frame par EntityVisuals.gd
uniform float anim_phase = 0.0;
uniform float stride_amp : hint_range(0.0, 1.0) = 0.25;
uniform float alert_level : hint_range(0.0, 1.0) = 0.0;
uniform float head_yaw : hint_range(-1.2, 1.2) = 0.0;
uniform float is_quadruped : hint_range(0.0, 1.0) = 0.0;
uniform float writhe_amp : hint_range(0.0, 0.06) = 0.006;
uniform float glitch_amp : hint_range(0.0, 0.20) = 0.015;

vec2 rot2(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(v.x * c - v.y * s, v.x * s + v.y * c);
}

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	return fract(p * (p + p));
}

void vertex() {
	// COLOR : R = cote G/D (0..1), G = poids jambe/patte, B = poids bras, A = poids tete/cou
	float side_sign = (COLOR.r - 0.5) * 2.0; // -1 gauche, +1 droite
	float leg_w = COLOR.g;
	float arm_w = COLOR.b;
	float head_w = COLOR.a;

	float cyc = sin(anim_phase);
	float cyc_c = cos(anim_phase);

	if (is_quadruped > 0.5) {
		// Galop / trot organique quadrupede (Hound / Clump)
		float swing = cyc * side_sign * stride_amp * 0.36 * leg_w;
		float lift = max(0.0, cyc_c * side_sign) * stride_amp * 0.14 * leg_w;
		VERTEX.z += swing;
		VERTEX.y += lift + sin(anim_phase * 2.0) * 0.025 * (1.0 - leg_w);
		VERTEX.x += sin(anim_phase + VERTEX.z * 3.0) * 0.02 * (1.0 - leg_w);
	} else {
		// Marche / course bipede continue sans aucune coupure de maillage !
		float leg_swing = cyc * side_sign * stride_amp * 0.42 * leg_w;
		float knee_lift = max(0.0, cyc_c * side_sign) * stride_amp * 0.16 * (leg_w * leg_w);
		VERTEX.z += leg_swing;
		VERTEX.y += knee_lift;

		// Balancement oppose des bras et griffes
		float arm_swing = -cyc * side_sign * stride_amp * 0.38 * arm_w;
		VERTEX.z += arm_swing - alert_level * 0.14 * arm_w;
		VERTEX.y += alert_level * 0.08 * arm_w;

		// Respiration thoracique + inclinaison de predateur
		float rib_zone = clamp(1.0 - leg_w - head_w, 0.0, 1.0);
		float breath = sin(TIME * (2.2 + alert_level * 3.5)) * 0.012 * rib_zone;
		VERTEX += NORMAL * breath;
		VERTEX.x += cyc_c * 0.028 * stride_amp * (1.0 - leg_w * 0.8);
	}

	// Rotation organique de la tete vers le joueur + tics nerveux
	if (head_w > 0.01) {
		float twitch = sin(TIME * 19.0) * 0.08 * alert_level * step(0.82, sin(TIME * 3.7));
		VERTEX.xz = rot2(VERTEX.xz, (head_yaw + twitch) * head_w);
	}

	// Micro-fibrillation musculaire / distorsion d'entite
	if (writhe_amp > 0.0005) {
		float w = sin(VERTEX.y * 18.0 + TIME * 4.2) * cos(VERTEX.x * 15.0 - TIME * 3.1);
		VERTEX += NORMAL * (w * writhe_amp * (1.0 + alert_level));
	}
	if (glitch_amp > 0.001) {
		float sl = floor(TIME * 12.0);
		float tr = step(0.88 - alert_level * 0.18, hash11(sl + floor(VERTEX.y * 6.0)));
		VERTEX.x += (hash11(sl * 2.9 + VERTEX.y) - 0.5) * glitch_amp * tr;
	}
}

void fragment() {
	vec3 alb = base_tint.rgb;
	float rough = 0.65;
	float metal = 0.04;
	float ao = 1.0;

	if (use_textures > 0.5) {
		alb = texture(albedo_tex, UV).rgb * base_tint.rgb;
		vec3 orm = texture(orm_tex, UV).rgb;
		ao = orm.r;
		rough = orm.g;
		metal = orm.b;
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	if (rough_override > 0.01) {
		rough = rough_override;
	}

	// Diffusion sous-cutanee organique (peau translucide / contours charnels)
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.2);
	ALBEDO = mix(alb, sss_color.rgb, fres * 0.28);
	ROUGHNESS = clamp(rough, 0.08, 0.98);
	METALLIC = metal;
	AO = ao;
	AO_LIGHT_AFFECT = 0.72;
}
