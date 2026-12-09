shader_type canvas_item;

// TransitionFX.gdshader — Transition analogique CRT / decrassage de tete VHS + ecran noir
// lors d'un changement de niveau, d'une mort ou de l'entree dans l'univers :
// decrochage synchro horizontale, eclatement RVB cathodique, barres de neige magnetique,
// ecrasement vertical du tube cathodique vers une ligne blanche puis noir absolu.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float progress : hint_range(0.0, 1.0) = 0.0; // 0 = inactif, 0.5 = noir total, 1.0 = fin
uniform float intensity : hint_range(0.0, 1.0) = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	if (intensity <= 0.001) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		vec2 uv = SCREEN_UV;
		float t = TIME * 38.0;

		// Phase 0..0.5 : fermeture/decrassage -> noir ; 0.5..1.0 : rallumage tube cathodique
		float blackout = 1.0 - abs(progress * 2.0 - 1.0); // culmine a 1.0 quand progress = 0.5
		float crt_collapse = smoothstep(0.52, 0.90, blackout);

		// Ecrasement vertical d'un vieux televiseur cathodique qui s'eteint / se rallume
		float v_scale = mix(1.0, 30.0, crt_collapse);
		vec2 cuv = vec2(uv.x, (uv.y - 0.5) * v_scale + 0.5);

		// Dechirure horizontale de bande magnetique (head-cleaning tracking tear)
		float band = floor(cuv.y * 42.0 + t * 0.8);
		float tear = (hash12(vec2(band, floor(t))) - 0.5) * 0.18 * intensity;
		if (fract(cuv.y * 3.0 + TIME * 4.2) < 0.16 * intensity) {
			tear += (hash12(vec2(cuv.y * 200.0, t)) - 0.5) * 0.35 * intensity;
		}
		cuv.x += tear;

		// Separation violente des canons d'electrons Rouge / Vert / Bleu
		float split = (0.008 + 0.045 * intensity * blackout);
		float r = texture(screen_tex, clamp(cuv + vec2(split, 0.0), 0.002, 0.998)).r;
		float g = texture(screen_tex, clamp(cuv, 0.002, 0.998)).g;
		float b = texture(screen_tex, clamp(cuv - vec2(split, 0.0), 0.002, 0.998)).b;
		vec3 col = vec3(r, g, b);

		// Neige cathodique haute frequence + barres de decrassage blanches
		float snow = hash12(FRAGCOORD.xy + vec2(t * 17.3, t * 9.1));
		float tracking_bar = smoothstep(0.75, 0.98, sin(uv.y * 18.0 - TIME * 22.0));
		col = mix(col, vec3(snow), clamp(intensity * (0.35 + tracking_bar * 0.55), 0.0, 0.95));

		// Hors de la bande horizontale du tube ecrase = noir cathodique pur !
		float inside_raster = step(0.0, cuv.y) * step(cuv.y, 1.0);
		// Flash de la ligne de phosphore centrale juste avant le noir total
		float scan_flash = exp(-abs(uv.y - 0.5) * 140.0) * smoothstep(0.68, 0.93, blackout) * (1.0 - smoothstep(0.93, 0.99, blackout)) * 2.4;
		col = col * inside_raster * (1.0 - smoothstep(0.76, 0.94, blackout)) + vec3(0.92, 0.96, 1.0) * scan_flash;

		// Scanlines TV marquees pendant la transition
		col *= 0.85 + 0.15 * sin(FRAGCOORD.y * 3.14159);

		COLOR = vec4(col, clamp(max(intensity * 1.5, smoothstep(0.55, 0.85, blackout)), 0.0, 1.0));
	}
}
