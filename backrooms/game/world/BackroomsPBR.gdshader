shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// BackroomsPBR.gdshader — Haute performance (120+ FPS) + Zero repetition visible :
// Utilise 1 seul triplet de lectures textures (Albedo + Normal + ORM) combine a une
// distorsion de domaine organique, rotation/hash par dalle ou par lé, et patine monde
// multi-echelles parametree par l'ADN unique de chacun des 616 niveaux.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float normal_strength : hint_range(0.0, 2.5) = 1.2;
uniform float ao_affect : hint_range(0.0, 1.0) = 0.68;
uniform int tiling_mode = 0; // 0 = Organique (moquette/beton/roche), 1 = Dalles/Carreaux, 2 = Papier peint/Briques
uniform float level_seed = 0.0;
uniform float wear_amount : hint_range(0.0, 1.0) = 0.30;
uniform float wetness_boost : hint_range(0.0, 1.0) = 0.25;
uniform float ceiling_height : hint_range(2.0, 14.0) = 3.0;
uniform float is_wall : hint_range(0.0, 1.0) = 0.0;
uniform float tile_count = 6.0; // mode 3 : nombre de dalles physiques par texture
// mode 4 (Poolrooms, rapport regles 3, 4, 7, 12) : ligne d'eau du niveau et force des caustiques
uniform float water_line = -100.0;
uniform float caustic_amount : hint_range(0.0, 1.0) = 0.0;
uniform float rough_target = -1.0;

varying vec3 wpos;
varying vec3 wnorm;

vec2 hash22(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p + level_seed * 0.173) * 43758.5453);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21) + level_seed * 0.071);
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm2(vec2 p) {
	return vnoise(p) * 0.65 + vnoise(p * 2.37 + vec2(7.1, 3.3)) * 0.35;
}

// reseau de lignes fines et sinueuses (cretes de trois familles d'ondes deformees) : le Voronoi
// precedent eclairait le centre des cellules et dessinait des taches en peau de leopard (captures m11)
float caustics(vec2 p, float t) {
	p *= 1.6;
	t *= 0.4;
	vec2 w = p + 0.35 * vec2(sin(p.y * 2.1 + t), cos(p.x * 1.9 - t * 0.8));
	float f1 = sin(w.x * 3.1 + sin(w.y * 2.3 + t * 0.7) * 1.4);
	float f2 = sin(w.y * 2.9 + sin(w.x * 2.7 - t * 0.6) * 1.4);
	float f3 = sin((w.x + w.y) * 2.2 + sin((w.x - w.y) * 1.8 + t * 0.5) * 1.2);
	float l = pow(1.0 - abs(f1), 10.0) + pow(1.0 - abs(f2), 10.0) + pow(1.0 - abs(f3), 10.0);
	return clamp(l * 0.9, 0.0, 1.3);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 alb;
	vec3 nrm;
	vec3 orm;
	vec2 micro_tilt = vec2(0.0);

	if (tiling_mode == 0) {
		// Distorsion de domaine basse-frequence non-periodique : brise tout alignement de grille !
		vec2 warp = vec2(
			fbm2(UV * 0.29 + vec2(1.7, 9.2)),
			fbm2(UV * 0.31 + vec2(8.3, 2.8))
		) - 0.5;
		vec2 suv = UV + warp * 0.42;
		alb = texture(albedo_tex, suv).rgb;
		nrm = texture(normal_tex, suv).rgb;
		orm = texture(orm_tex, suv).rgb;
	} else if (tiling_mode == 1) {
		// Dalles plafond / Carrelage : chaque dalle individuelle est tournee et vieillie independamment
		vec2 cell_grid = UV * 4.0;
		vec2 tile_id = floor(cell_grid);
		vec2 tile_f = fract(cell_grid);
		vec2 th = hash22(tile_id);
		int rot_q = int(floor(th.x * 4.0)) % 4;
		vec2 rf = tile_f - 0.5;
		if (rot_q == 1) rf = vec2(-rf.y, rf.x);
		else if (rot_q == 2) rf = -rf;
		else if (rot_q == 3) rf = vec2(rf.y, -rf.x);
		vec2 tuv = (floor(mod(tile_id + floor(th * 4.0), 4.0)) + (rf + 0.5)) * 0.25;

		alb = texture(albedo_tex, tuv).rgb;
		nrm = texture(normal_tex, tuv).rgb;
		orm = texture(orm_tex, tuv).rgb;

		alb *= 0.94 + th.y * 0.11;
		micro_tilt = (th - 0.5) * 0.05;

		float leak_h = hash21(tile_id + vec2(91.2, 14.8));
		if (leak_h > 0.955) {
			float warp_l = (fbm2(tile_f * 6.5 + tile_id) - 0.5) * 0.14;
			float d_c = length(tile_f - (0.32 + th * 0.36)) + warp_l;
			float rad_l = 0.22 + th.x * 0.12;
			float rim = exp(-pow((d_c - rad_l) / 0.032, 2.0)) * 0.52 + smoothstep(rad_l + 0.02, rad_l - 0.12, d_c) * 0.20;
			alb = mix(alb, alb * vec3(0.56, 0.46, 0.29), clamp(rim * (0.35 + wear_amount * 1.4), 0.0, 0.52));
		}
	} else if (tiling_mode == 3) {
		// Photoscan reel deja carrele (dalles de plafond 61 cm, carrelage, briques) : UV droits,
		// rail T-bar aluminium 24 mm en relief 3D + joint creux + variation individuelle par dalle !
		alb = texture(albedo_tex, UV).rgb;
		nrm = texture(normal_tex, UV).rgb;
		orm = texture(orm_tex, UV).rgb;
		vec2 tid = floor(UV * tile_count);
		vec2 tf = fract(UV * tile_count);
		vec2 th = hash22(tid);

		// Dalles de remplacement plus recentes (~6%) ou vieillies/jaunies (~8%)
		float tile_tone = 0.94 + th.y * 0.09;
		if (th.x > 0.942) tile_tone = 1.07;
		else if (th.x < 0.075) tile_tone = 0.89;
		alb *= tile_tone;

		if (hash21(tid + vec2(91.2, 14.8)) > 0.962) {
			float warp_r = (fbm2(tf * 7.2 + tid) - 0.5) * 0.15 + (vnoise(tf * 15.0 + tid * 2.1) - 0.5) * 0.05;
			float d_c = length(tf - (0.30 + th * 0.40)) + warp_r;
			float rad_r = 0.20 + th.x * 0.14;
			// Une seule bordure organique de tanin brun + coeur légèrement jauni (zero anneaux concentriques en cible !)
			float rim_r = exp(-pow((d_c - rad_r) / 0.034, 2.0)) * 0.56 + smoothstep(rad_r + 0.02, rad_r - 0.14, d_c) * 0.22;
			alb = mix(alb, alb * vec3(0.58, 0.47, 0.29), clamp(rim_r * (0.35 + wear_amount * 1.35), 0.0, 0.50));
		}
		// Dalle de faux plafond : ossature porteuse T-bar 24 mm laquee blanc-alu + gorge d'ombre 3D !
		if (wnorm.y < -0.5 && tile_count >= 5.5 && tile_count <= 6.5) {
			float dx = min(tf.x, 1.0 - tf.x);
			float dy = min(tf.y, 1.0 - tf.y);
			float bd = min(dx, dy);
			// Rail aluminium laque central (demi-largeur 1.6% de 61 cm ≈ 10 mm -> rail total 20-24 mm)
			float tbar_face = 1.0 - smoothstep(0.013, 0.017, bd);
			// Gorge d'ombre profonde ou la dalle minerale repose sur l'aile du T-bar
			float reveal_gap = exp(-pow((bd - 0.020) / 0.0055, 2.0));
			alb = mix(alb, vec3(0.84, 0.84, 0.81), tbar_face * 0.82);
			alb *= (1.0 - reveal_gap * 0.46);
			orm.r = mix(orm.r * (1.0 - reveal_gap * 0.62), 0.95, tbar_face);
			orm.g = mix(orm.g, 0.34, tbar_face);
			orm.b = mix(orm.b, 0.26, tbar_face);
			// Normale biseautee sur la levre de chaque dalle acoustique
			float sgn_x = tf.x < 0.5 ? -1.0 : 1.0;
			float sgn_y = tf.y < 0.5 ? -1.0 : 1.0;
			if (dx < dy) micro_tilt.x += sgn_x * reveal_gap * 0.42;
			else micro_tilt.y += sgn_y * reveal_gap * 0.42;
		}
		// Dalle legerement affaissee / mal posee dans son cadre
		micro_tilt += (th - 0.5) * (th.x < 0.08 ? 0.085 : 0.042);
	} else if (tiling_mode == 4) {
		// Carrelage de piscine clinique (Poolrooms) : UV monde droits, aucune tache ni grime,
		// micro-variation de ton (+-2 %) et de normale (+-0,8 deg) par carreau
		alb = texture(albedo_tex, UV).rgb;
		nrm = texture(normal_tex, UV).rgb;
		orm = texture(orm_tex, UV).rgb;
		vec2 tid4 = floor(UV * tile_count);
		vec2 th4 = hash22(tid4);
		alb *= 0.98 + th4.y * 0.04;
		micro_tilt = (th4 - 0.5) * 0.028;
	} else {
		// Papier peint (les physiques de 53 cm quand tile_count = 3.0) / Briques :
		// decalage vertical, teinte de bain, ondulation placoplatre et decollement au joint !
		float strips = max(1.0, tile_count);
		float strip_id = floor(UV.x * strips);
		vec2 sh = hash22(vec2(strip_id, 3.0));
		float v_shift = floor(sh.x * 12.0) / 12.0 + (sh.y - 0.5) * 0.0035;
		vec2 wuv = vec2(UV.x, UV.y + v_shift);
		alb = texture(albedo_tex, wuv).rgb;
		nrm = texture(normal_tex, wuv).rgb;
		orm = texture(orm_tex, wuv).rgb;

		alb *= 0.955 + sh.y * 0.08;
		float seam_x = fract(UV.x * strips);
		float seam_d = min(seam_x, 1.0 - seam_x);
		float peel_mask = smoothstep(0.52, 0.82, vnoise(vec2(strip_id * 3.7, wpos.y * 1.65)));
		float seam_line = exp(-seam_d * seam_d * 3000.0) * (0.17 + peel_mask * 0.50 * wear_amount);
		alb *= (1.0 - seam_line);
		float side_sgn = seam_x < 0.5 ? 1.0 : -1.0;
		micro_tilt.x += side_sgn * exp(-seam_d * seam_d * 850.0) * (0.09 + peel_mask * wear_amount * 0.42);
		// Legere ondulation physique des plaques de platre (gypsum studs tous les 1,22 m)
		micro_tilt.x += sin((wpos.x + wpos.z) * 5.15) * 0.016;
		orm.g = clamp(orm.g + seam_line * 0.25, 0.05, 1.0);
	}

	alb *= tint_color.rgb;

	// Variation macro monde non-periodique (echelles 4 m, 13 m, 37 m) -> AUCUNE repetition !
	vec2 wp = is_wall > 0.5 ? vec2(wpos.x * 0.89 + wpos.z * 0.94, wpos.y * 1.2) : wpos.xz;
	float m_broad = vnoise(wp * 0.08 + vec2(level_seed * 0.11, 2.3));
	float grime = fbm2(wp * 0.24 + vec2(level_seed * 0.31, 4.7));
	float blotch = smoothstep(0.62, 0.88, vnoise(wp * 0.75 + vec2(13.4, level_seed * 0.19)));
	if (tiling_mode != 4) {
		alb *= (0.90 + m_broad * 0.20) * (1.0 + (grime - 0.5) * (0.16 + wear_amount * 0.26) - blotch * wear_amount * 0.24);
	}

	float rough = orm.g;
	float metal = orm.b;
	float ao = orm.r;

	float pile_flatten = 0.0;
	float ceil_bounce = 0.0;
	float carpet_sheen = 0.0;
	float caust_e = 0.0;
	if (tiling_mode == 4) {
		// bandeau mouille : de la ligne d'eau a +0,25 m, carreaux brillants (R = 0,06) ;
		// sous l'eau, rugosite immergee 0,10-0,18
		// rapport 2 (3.1) : ceramique vitrifiee R 0,08-0,18, joints epoxy/ciment mats R 0,75-0,90 ;
		// les joints sont reperes dans la carte de rugosite d'origine (valeurs hautes)
		float joint = smoothstep(0.35, 0.6, orm.g);
		if (rough_target >= 0.0) rough = clamp(rough_target + (vnoise(UV * tile_count * 0.5) - 0.5) * 0.04, 0.04, 1.0);
		rough = mix(rough, 0.82, joint);
		ao = mix(ao, ao * 0.82, joint);
		float wet_band = 1.0 - smoothstep(water_line, water_line + 0.25, wpos.y);
		rough = mix(rough, 0.06, wet_band);
		alb *= 1.0 - wet_band * 0.04;
		// caustiques : refractees sous l'eau (+25-40 %), reflechies au-dessus (+10-20 %,
		// attenuees exponentiellement avec la hauteur)
		if (caustic_amount > 0.0) {
			// projection selon l'orientation : plan xz pour sols et fonds, (axe du mur, y) pour les parois
			// (l'ancienne projection xz etirait le motif en stries obliques sur les murs)
			float vert = 1.0 - smoothstep(0.35, 0.75, abs(wnorm.y));
			vec2 wall_uv = vec2(dot(wpos.xz, vec2(-wnorm.z, wnorm.x)), wpos.y * 1.3);
			vec2 cp = mix(wpos.xz, wall_uv, vert);
			float c = caustics(cp, TIME);
			float under = step(wpos.y, water_line);
			// au-dessus de l'eau : seulement le reflet sur les parois, sur 1 a 2 m (jamais sur un sol sec)
			float above = exp(-max(wpos.y - water_line, 0.0) * 1.4) * (1.0 - under) * vert;
			// sous une lame d'eau de quelques centimetres, la toile reste faible ; elle se dessine
			// franchement a partir de 50-80 cm (fond de bassin)
			float kd = mix(0.35, 2.3, smoothstep(0.1, 1.2, water_line - wpos.y));
			caust_e = c * caustic_amount * (under * 0.34 * kd + above * 0.05);
			// la lumiere des caustiques est de la lumiere recue concentree, pas une source : elle
			// module l'albedo (eclairee par les lampes) au lieu d'emettre ; une salle sombre garde
			// des caustiques sombres (la toile brillait dans le noir de R39, capture m19)
			alb *= 1.0 + caust_e * 1.7;
			// fond de grand bain (au-dela de ~50 cm) : surtout eclaire par l'ambiance, la modulation
			// seule y effacait la toile (R36, capture m24) ; on lui rend une part d'emission
			caust_e = c * caustic_amount * under * 0.34 * 0.6 * smoothstep(0.4, 1.4, water_line - wpos.y);
		}
	} else if (is_wall > 0.5) {
		// Remontee capillaire & trace de colle/serpilliere au ras des plinthes (sans bande sombre a mi-hauteur des grands halls !)
		float damp_h = (0.17 + wear_amount * 0.38) * (0.45 + grime * 1.05);
		float floor_damp = (1.0 - smoothstep(0.01, max(0.06, damp_h), wpos.y)) * (0.19 + wetness_boost * 0.30);
		// Legere trace de frottement humain a hauteur d'epaule/main (0.85 - 1.35 m) dans les couloirs
		float scuff_band = exp(-pow((wpos.y - 1.08) / 0.26, 2.0)) * blotch * wear_amount * 0.14;
		// Assombrissement atmospherique naturel des tres grandes hauteurs (halls de 9 a 14 m)
		float high_hall_shade = smoothstep(4.4, 11.8, wpos.y) * 0.34;
		alb *= (1.0 - floor_damp - scuff_band) * (1.0 - high_hall_shade);
		rough = mix(rough, 0.28, floor_damp * 1.05);
		rough = clamp(rough - scuff_band * 0.35, 0.12, 1.0);
	} else if (wnorm.y < -0.5) {
		float high_ceil_shade = smoothstep(4.5, 12.0, wpos.y) * 0.40;
		alb *= (1.0 - high_ceil_shade);
		ceil_bounce = (1.0 - smoothstep(3.2, 7.5, wpos.y)) * 0.048;
	} else if (wnorm.y > 0.5) {
		// Moquette commerciale : poils ecrases aux passages + joint de rouleau de 3,66 m (12 ft) + retro-diffusion nylon rasante !
		float lane_noise = fbm2(wpos.xz * 0.19 + vec2(3.1, 7.4));
		float path_wear = smoothstep(0.44, 0.74, lane_noise * 0.65 + m_broad * 0.35) * (0.35 + wear_amount * 0.65);
		pile_flatten = clamp(path_wear * 0.52, 0.0, 0.55);

		if (tiling_mode == 0) {
			// Joint subtil de pose de lé de moquette commerciale tous les 3,66 m (12 pieds)
			float roll_f = fract(wpos.x / 3.66);
			float roll_d = min(roll_f, 1.0 - roll_f);
			float roll_seam = exp(-roll_d * roll_d * 9500.0);
			alb *= (1.0 - roll_seam * 0.055);
			micro_tilt.x += (roll_f < 0.5 ? 1.0 : -1.0) * roll_seam * 0.14;
			// Lustre micro-fibres bouclées à angle rasant (effet velours/nylon commercial)
			float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
			carpet_sheen = pow(1.0 - ndotv, 3.8) * (0.085 + pile_flatten * 0.055);
		}

		// Aureoles d'humidite tres organiques/amiboides (jamais de cercle geometrique !)
		vec2 aur_cell = floor(wpos.xz * 0.11);
		vec2 aur_f = fract(wpos.xz * 0.11);
		vec2 aur_h = hash22(aur_cell + vec2(17.3, 41.9));
		float aur_ring = 0.0;
		float aur_core = 0.0;
		if (aur_h.x > 0.76) {
			vec2 center = vec2(0.30, 0.30) + aur_h * 0.40;
			float warp_a = (fbm2(wpos.xz * 1.15) - 0.5) * 0.22 + (vnoise(wpos.xz * 2.9) - 0.5) * 0.09;
			vec2 aniso = (aur_f - center) * vec2(1.0 + (aur_h.y - 0.5) * 0.5, 1.0 - (aur_h.y - 0.5) * 0.4);
			float d_a = length(aniso) + warp_a;
			float rad = 0.14 + aur_h.y * 0.12;
			aur_ring = exp(-pow((d_a - rad) / 0.032, 2.0)) * (0.14 + wetness_boost * 0.22);
			aur_core = smoothstep(rad + 0.03, rad - 0.09, d_a) * (0.08 + wetness_boost * 0.14);
		}

		float wet = smoothstep(0.68 - wetness_boost * 0.16, 0.88, fbm2(wpos.xz * 0.23 + vec2(5.2, 8.9))) * wetness_boost;
		alb *= (1.0 - path_wear * 0.14 - wet * 0.24 - aur_core * 0.14) + carpet_sheen;
		alb = mix(alb, alb * vec3(0.62, 0.53, 0.34), clamp(aur_ring, 0.0, 0.35));
		rough = clamp(rough - pile_flatten * 0.18, 0.18, 1.0);
		rough = mix(rough, 0.34, clamp(wet + aur_core * 0.5, 0.0, 0.85));
	}

	vec3 n_unpacked = nrm * 2.0 - 1.0;
	n_unpacked.xy *= (1.0 - pile_flatten);
	vec3 tn_final = normalize(n_unpacked + vec3(micro_tilt, 0.0));
	ALBEDO = alb;
	NORMAL_MAP = tn_final * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	METALLIC = clamp(metal, 0.0, 1.0);
	AO = ao;
	AO_LIGHT_AFFECT = ao_affect;
	EMISSION = alb * ceil_bounce + vec3(0.92, 0.98, 1.0) * caust_e;
}
