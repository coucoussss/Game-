shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.32, 0.82, 0.84);
uniform vec3 deep_color : source_color = vec3(0.05, 0.36, 0.44);
uniform float clarity : hint_range(0.1, 4.0) = 1.4;
uniform float wave_speed : hint_range(0.1, 3.0) = 0.75;
uniform float wave_scale : hint_range(0.2, 5.0) = 1.6;
uniform float refr_strength = 0.35;   // decalage de refraction (UV ecran par unite de normale)
uniform float refr_depth = 0.0;       // 1 : decalage proportionnel a l'epaisseur d'eau (Poolrooms)
uniform float caust_web = 0.0;        // 1 : caustiques en fin reseau de lignes (Poolrooms) au lieu du treillis de taches
uniform float emit_refr = 0.0;        // 1 : le fond refracte (deja eclaire) passe en emission, sans double eclairage
uniform float wave_amp = 0.008;   // demi-amplitude (m) ; Poolrooms : 3-12 mm crete-a-crete
// [WaterFX] (x, z, instant de naissance, amplitude) ; (x, z, rayon des jambes, intensite)
uniform vec4 fx_ripples[24];
uniform float fx_time = 0.0;
uniform vec4 fx_wader = vec4(0.0);
// bassin a vagues (rapport 2, R12) : rectangle monde (x0, z0, x1, z1) et amplitude propres au chunk
instance uniform vec4 wave_rect = vec4(0.0);
instance uniform float wave_rect_amp = 0.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(world_pos.x * 2.4 + TIME * wave_speed * 1.7) * cos(world_pos.z * 2.1 - TIME * wave_speed * 1.3);
	VERTEX.y += w * wave_amp;
	if (wave_rect_amp > 0.0 && world_pos.x > wave_rect.x && world_pos.x < wave_rect.z && world_pos.z > wave_rect.y && world_pos.z < wave_rect.w) {
		// houle qui court vers la plage, amortie sur les bords du bassin
		float edge = smoothstep(0.0, 2.0, min(min(world_pos.x - wave_rect.x, wave_rect.z - world_pos.x), min(world_pos.z - wave_rect.y, wave_rect.w - world_pos.z)));
		VERTEX.y += sin(world_pos.z * 1.1 + TIME * 1.4) * wave_rect_amp * edge;
	}
}

float caustic_pattern(vec2 p, float t) {
	vec2 a = p * 2.6 + vec2(sin(t * 0.7 + p.y * 1.8), cos(t * 0.6 + p.x * 1.6)) * 0.45;
	float v1 = abs(sin(a.x * 3.14159) + cos(a.y * 3.14159));
	vec2 b = p * 3.7 - vec2(cos(t * 0.85 - p.y * 1.4), sin(t * 0.75 + p.x * 1.9)) * 0.35;
	float v2 = abs(sin(b.x * 3.14159) + cos(b.y * 3.14159));
	return pow(clamp(1.0 - min(v1, v2) * 0.65, 0.0, 1.0), 4.0);
}

// reseau de caustiques : lignes lumineuses fines et sinueuses (trois familles d'ondes deformees,
// on garde leurs cretes) ; mailles de ~60 cm, sans treillis visible
float caustic_web(vec2 p, float t) {
	p *= 1.6;
	vec2 w = p + 0.35 * vec2(sin(p.y * 2.1 + t), cos(p.x * 1.9 - t * 0.8));
	float f1 = sin(w.x * 3.1 + sin(w.y * 2.3 + t * 0.7) * 1.4);
	float f2 = sin(w.y * 2.9 + sin(w.x * 2.7 - t * 0.6) * 1.4);
	float f3 = sin((w.x + w.y) * 2.2 + sin((w.x - w.y) * 1.8 + t * 0.5) * 1.2);
	float l = pow(1.0 - abs(f1), 10.0) + pow(1.0 - abs(f2), 10.0) + pow(1.0 - abs(f3), 10.0);
	return clamp(l, 0.0, 1.5);
}

void fragment() {
	vec2 p = world_pos.xz * wave_scale;
	float t = TIME * wave_speed;

	// Normales d'ondes croisees tres fines (eau calme de bassin / salle inondee)
	float nx = cos(p.x * 4.2 + t * 1.9) * 0.035 + cos((p.x + p.y) * 7.1 - t * 2.4) * 0.020;
	float nz = sin(p.y * 3.9 - t * 1.6) * 0.035 + sin((p.x - p.y) * 6.5 + t * 2.1) * 0.020;
	// [WaterFX] anneaux d'ondes du joueur (tampon circulaire, world/WaterFX.gd) + ecume aux jambes
	float foam = 0.0;
	for (int i = 0; i < 24; i++) {
		vec4 rp = fx_ripples[i];
		float age = fx_time - rp.z;
		if (rp.w <= 0.0 || age < 0.0 || age > 4.5) { continue; }
		vec2 dv = world_pos.xz - rp.xy;
		float dd = length(dv) + 0.0001;
		float xr = (dd - (0.05 + 0.32 * age)) / (0.05 + 0.09 * age);
		float env = exp(-xr * xr) * rp.w * exp(-age * 0.85) / (1.0 + dd * 1.6);
		float ph = xr * (0.05 + 0.09 * age) * 58.0;   // longueur d'onde ~ 11 cm
		float slope = env * sin(ph) * 0.5;
		nx += dv.x / dd * slope;
		nz += dv.y / dd * slope;
		foam += env * smoothstep(0.55, 1.0, cos(ph)) * (1.0 - smoothstep(0.0, 0.9, age));
	}
	float dw = length(world_pos.xz - fx_wader.xy);
	float brk = 0.5 + 0.5 * sin(dw * 38.0 - fx_time * 5.0 + sin(world_pos.x * 23.0 + world_pos.z * 17.0) * 2.5);
	foam += fx_wader.w * (1.0 - smoothstep(fx_wader.z, fx_wader.z + 0.18, dw)) * (0.45 + 0.55 * brk);
	foam = clamp(foam, 0.0, 0.9);
	NORMAL_MAP = normalize(vec3(nx, nz, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.85;

	// Refraction + absorption de Beer-Lambert
	float raw_d = texture(depth_tex, SCREEN_UV).r;
	vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
	float scene_z = -upos.z / max(upos.w, 0.0001);
	float surf_z = -VERTEX.z;
	float water_d = max(scene_z - surf_z, 0.0);
	// le decalage croit avec l'epaisseur d'eau traversee (rien au ras du bord, plein effet vers 1,5 m)
	vec2 refr_uv = clamp(SCREEN_UV + vec2(nx, nz) * refr_strength * mix(1.0, clamp(water_d / 1.5, 0.15, 1.0), refr_depth), 0.002, 0.998);
	vec3 bg = texture(screen_tex, refr_uv).rgb;

	// Beer-Lambert par canal (rapport Poolrooms, regle 5) : le rouge s'eteint vite, le vert-bleu
	// porte loin -> limpide sous 30 cm, turquoise vers 1-2 m, bleu-vert profond au-dela de 4 m.
	// 'clarity' (1,4 par defaut) module la turbidite propre a chaque niveau.
	vec3 sigma = vec3(0.45, 0.14, 0.10) * (clarity / 1.4);
	vec3 trans = exp(-water_d * sigma);
	float absorb = clamp(1.0 - (trans.r + trans.g + trans.b) / 3.0, 0.0, 1.0);
	vec3 water_tint = mix(shallow_color, deep_color, clamp(water_d * 0.25, 0.0, 1.0));
	float caust_raw = caust_web > 0.5 ? caustic_web(world_pos.xz, t) * 1.3 : caustic_pattern(world_pos.xz, t);
	// lame d'eau de quelques centimetres : la toile reste discrete (elle couvrait tous les sols inondes)
	// grand bain : la toile reste lisible a 2-4 m (attenuation douce), eclairee par les lampes
	float caust_kd = caust_web > 0.5 ? mix(0.35, 1.7, smoothstep(0.1, 1.2, water_d)) : 1.0;
	float caust = caust_raw * exp(-water_d * (caust_web > 0.5 ? 0.45 : 1.1)) * 0.28 * caust_kd;

	// Fresnel physique de l'eau (F0 = 0,02, Schlick exposant 5)
	float cosv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - cosv, 5.0);
	vec3 col = bg * trans + caust * trans + water_tint * (1.0 - trans) * 0.85;
	ALBEDO = mix(col, deep_color * 1.25, fresnel * 0.45);
	if (emit_refr > 0.0) {
		// l'image de fond est deja eclairee : la relire en albedo la ferait eclairer une seconde fois
		// (eau laiteuse sous les puits de jour). Le fond transmis passe en emission ; la teinte et
		// les caustiques, eux, restent eclaires par les lampes.
		vec3 lit_part = caust * trans + water_tint * (1.0 - trans) * 0.85;
		EMISSION = bg * trans * (1.0 - fresnel * 0.45) * (1.0 - foam) * emit_refr;
		ALBEDO = mix(ALBEDO, mix(lit_part, deep_color * 1.25, fresnel * 0.45), emit_refr);
	}
	ALBEDO = mix(ALBEDO, vec3(0.90, 0.96, 0.97), foam);   // [WaterFX]
	ROUGHNESS = mix(0.03, 0.45, foam);
	METALLIC = 0.02;
	SPECULAR = 0.65;
	ALPHA = 0.96;
	if (!FRONT_FACING) {
		// vue de dessous (plongee) : fenetre de Snell. L'air n'est visible que dans un cone de
		// 48,61 deg (arcsin(1/1,333)) ; au-dela, reflexion interne totale : la surface devient un
		// miroir sombre qui renvoie les parois immergees.
		float cv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float ang = acos(cv);
		float win = 1.0 - smoothstep(0.8484 - 0.035, 0.8484 + 0.02, ang);
		vec3 above = texture(screen_tex, refr_uv).rgb * 1.1;
		ALBEDO = mix(deep_color * 0.6 + caust * 0.2, above, win);
		ROUGHNESS = 0.05;
		ALPHA = mix(0.98, 0.88, win);
	}
}
