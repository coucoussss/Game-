shader_type canvas_item;

// PostFX.gdshader — Pipeline optique Found-Footage / Camescope CCD (style Kane Pixels / Hi8 / MiniDV) :
// 1. Distorsion d'objectif grand-angle compensee (zero etirement de pixels sur les bords !)
// 2. Auto-exposition lente (iris + gain AGC qui monte le bruit capteur dans les ombres)
// 3. Respiration & micro-pompage d'autofocus + coma optique en peripherie de lentille
// 4. Traitement signal YCbCr : contour d'accentuation analogique (aperture ringing) sur Y +
//    sous-echantillonnage horizontal de la chrominance Cb/Cr + leger bruit de compression video
// 5. Mode bande VHS 1996 optionnel (jitter de ligne + commutation de tete rotative)

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float camcorder_amount : hint_range(0.0, 1.5) = 0.78; // 0 = desactive, ~0.78 = found-footage naturel
uniform float auto_exp_enabled : hint_range(0.0, 1.0) = 1.0;
uniform float auto_exposure : hint_range(0.5, 2.0) = 1.0;     // pilote lentement par Hud.gd en jeu
uniform float af_hunt : hint_range(0.0, 1.5) = 0.0;           // pic de recherche AF lors de mouvements brusques
uniform float grain_strength : hint_range(0.0, 0.15) = 0.020;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.30;
uniform float aberration : hint_range(0.0, 0.01) = 0.0011;
uniform float reality_warp : hint_range(0.0, 1.0) = 0.0;
uniform float sanity_level : hint_range(0.0, 1.0) = 1.0;
uniform float vhs_mode : hint_range(0.0, 1.0) = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 rgb_to_ycbcr(vec3 c) {
	float y  = dot(c, vec3(0.299, 0.587, 0.114));
	float cb = (c.b - y) * 0.564;
	float cr = (c.r - y) * 0.713;
	return vec3(y, cb, cr);
}

vec3 ycbcr_to_rgb(vec3 ycc) {
	return vec3(
		ycc.x + 1.403 * ycc.z,
		ycc.x - 0.344 * ycc.y - 0.714 * ycc.z,
		ycc.x + 1.773 * ycc.y
	);
}

void fragment() {
	float ff = clamp(camcorder_amount, 0.0, 1.5);
	vec2 px = SCREEN_PIXEL_SIZE;
	vec2 uv = SCREEN_UV;
	vec2 centered = uv - 0.5;
	float r2 = dot(centered, centered);

	// 1. Distorsion en barillet d'objectif zoom camescope (zoom-compensee : aucun pixel etire aux bords !)
	float k_barrel = 0.044 * ff + 0.018 * vhs_mode;
	float zoom_comp = 1.0 - k_barrel * 0.54;
	uv = 0.5 + centered * (zoom_comp + k_barrel * r2);

	// Distorsion non-euclidienne quand la realite s'amincit ou la sanite chute
	float warp_amp = reality_warp * 0.0045 + (1.0 - sanity_level) * 0.0028;
	if (warp_amp > 0.0001) {
		uv.x += sin(uv.y * 28.0 + TIME * 4.5) * warp_amp;
		uv.y += cos(uv.x * 22.0 + TIME * 3.8) * warp_amp * 0.6;
	}

	// Jitter horizontal de bande magnetique & head-switching en bas d'image (mode VHS 1996)
	if (vhs_mode > 0.5) {
		float line_j = (hash12(vec2(floor(uv.y * 270.0), floor(TIME * 29.97))) - 0.5) * 0.0009;
		if (uv.y > 0.972) {
			line_j += sin(TIME * 45.0 + uv.y * 110.0) * 0.0055;
		}
		uv.x += line_j;
	}

	// 2. Plan focal grand-angle ultra-net au centre (LOD 0.0 = 100% du micro-grain 4K preserve !),
	//    avec coma optique uniquement dans les coins extremes (r2 > 0.24) et brefs pompages AF en mouvement !
	float af_spike = pow(max(0.0, sin(TIME * 0.37) * sin(TIME * 1.13)), 16.0) * 0.42;
	float corner_coma = max(0.0, r2 - 0.22) * 1.15;
	float focus_lod = ff * (af_spike + af_hunt * 0.65 + corner_coma) + vhs_mode * 0.28;

	// 3. Aberration chromatique optique laterale (radiale uniquement, nulle au centre optique !)
	float ab = (aberration * (0.45 + ff * 0.60)) * (r2 * 4.8 + reality_warp * 2.0);
	vec2 dir = normalize(centered + vec2(0.0001));
	float col_r = textureLod(screen_tex, clamp(uv + dir * ab, 0.002, 0.998), focus_lod).r;
	float col_g = textureLod(screen_tex, clamp(uv, 0.002, 0.998), focus_lod).g;
	float col_b = textureLod(screen_tex, clamp(uv - dir * ab, 0.002, 0.998), focus_lod).b;
	vec3 col = vec3(col_r, col_g, col_b);

	// 4. Traitement signal Camescope 3CCD YCbCr : micro-acutance horizontale DSP + sous-echantillonnage chroma doux
	if (ff > 0.02 || vhs_mode > 0.05) {
		vec3 ycc = rgb_to_ycbcr(col);
		// Circuit d'accentuation d'ouverture horizontal fin (1.15 px -> fait ressortir les pores 4K et fibres !)
		float y_l = dot(textureLod(screen_tex, clamp(uv - vec2(px.x * 1.15, 0.0), 0.002, 0.998), focus_lod).rgb, vec3(0.299, 0.587, 0.114));
		float y_r = dot(textureLod(screen_tex, clamp(uv + vec2(px.x * 1.15, 0.0), 0.002, 0.998), focus_lod).rgb, vec3(0.299, 0.587, 0.114));
		float ringing = (ycc.x - 0.5 * (y_l + y_r)) * (0.34 * ff);
		ycc.x = clamp(ycc.x + ringing, 0.0, 1.5);

		// Bande passante chrominance reduite (bavure couleur horizontale subtile en mode camescope, marquee en VHS)
		float chroma_span = px.x * (1.35 * ff + 5.2 * vhs_mode);
		float chroma_lod = focus_lod + 0.35 * ff + 1.35 * vhs_mode;
		vec3 c_left  = rgb_to_ycbcr(textureLod(screen_tex, clamp(uv - vec2(chroma_span, 0.0), 0.002, 0.998), chroma_lod).rgb);
		vec3 c_right = rgb_to_ycbcr(textureLod(screen_tex, clamp(uv + vec2(chroma_span, 0.0), 0.002, 0.998), chroma_lod).rgb);
		ycc.yz = mix(ycc.yz, (ycc.yz + c_left.yz + c_right.yz) / 3.0, clamp(ff * 0.48 + vhs_mode * 0.42, 0.0, 1.0));

		// Micro-bruit de quantification macrobloc 8x8 tres discret sur Cb/Cr
		vec2 blk = floor(FRAGCOORD.xy / 8.0);
		float blk_n = (hash12(blk + floor(TIME * 24.0) * 19.7) - 0.5) * 0.0075 * ff;
		ycc.yz += vec2(blk_n, -blk_n * 0.8);
		col = max(vec3(0.0), ycbcr_to_rgb(ycc));
	}

	// 5. Auto-exposition lente (iris pondere au centre + gain capteur AGC)
	float ae_gain = 1.0;
	if (auto_exp_enabled > 0.5 && ff > 0.02) {
		vec3 m_c = textureLod(screen_tex, vec2(0.5, 0.46), 7.0).rgb;
		vec3 m_u = textureLod(screen_tex, vec2(0.5, 0.25), 7.0).rgb;
		vec3 m_d = textureLod(screen_tex, vec2(0.5, 0.72), 7.0).rgb;
		float scene_luma = clamp(dot(m_c * 0.5 + m_u * 0.25 + m_d * 0.25, vec3(0.299, 0.587, 0.114)), 0.08, 0.95);
		float instant_ae = clamp(0.45 / pow(scene_luma, 0.40), 0.82, 1.32);
		ae_gain = mix(1.0, instant_ae * auto_exposure, clamp(ff, 0.0, 1.0));
		col *= ae_gain;
	}

	// 6. Epaule filmique / capteur CCD dans les hautes lumieres + halation chaude tres localisee
	vec3 blur_hi = textureLod(screen_tex, clamp(uv, 0.002, 0.998), 2.8).rgb;
	float hi_mask = max(0.0, max(blur_hi.r, max(blur_hi.g, blur_hi.b)) - 0.84);
	col += vec3(0.96, 0.90, 0.68) * hi_mask * (0.055 + 0.055 * ff);
	float hi_luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(hi_luma), smoothstep(0.82, 1.04, hi_luma) * 0.48);

	// Scanlines entrelacees tres fines uniquement en mode bande VHS
	if (vhs_mode > 0.5) {
		col *= 0.965 + 0.035 * sin(FRAGCOORD.y * 3.14159);
	}

	// 7. Bruit capteur CCD / grain video (le gain AGC amplifie le bruit dans les zones sombres !)
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	float t_quant = floor(TIME * 29.97);
	float n_luma = hash12(FRAGCOORD.xy + fract(t_quant * 0.173) * 317.0) - 0.5;
	float n_chr  = hash12(floor(FRAGCOORD.xy * 0.5) + fract(t_quant * 0.291) * 513.0) - 0.5;
	float agc_boost = clamp(ae_gain - 0.85, 0.15, 0.75);
	float shadow_w = (1.22 - clamp(luma, 0.0, 1.0) * 0.72) * (0.75 + agc_boost * 0.9);
	float g_amp = grain_strength * (0.25 + ff * 0.95) + vhs_mode * 0.014;
	col += vec3(n_luma) * g_amp * shadow_w;
	col.rb += vec2(n_chr, -n_chr) * (g_amp * 0.65 * ff * shadow_w);

	// 8. Vignette optique naturelle d'objectif zoom + perte de sanite
	float vig = 1.0 - r2 * (vignette_strength * (0.4 + 0.7 * ff) + (1.0 - sanity_level) * 0.35 + reality_warp * 0.25);
	col *= clamp(vig, 0.15, 1.0);

	float desat = (1.0 - sanity_level) * 0.48;
	col = mix(col, vec3(luma), desat);

	COLOR = vec4(col, 1.0);
}
