shader_type spatial;
// reflets de l'eau qui ondulent au plafond au-dessus d'un bassin (Poolrooms) : lumiere ajoutee,
// meme reseau de lignes que les caustiques du fond, fondu vers les bords du bassin
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec2 ctr_off = vec2(0.0);   // centre de ce morceau - centre du bassin (m)
uniform vec2 half_size = vec2(2.0); // demi-taille du bassin, marge comprise (m)
uniform float strength = 0.06;
varying vec3 wp;

float web(vec2 p, float t) {
	p *= 1.1;
	vec2 w = p + 0.35 * vec2(sin(p.y * 2.1 + t), cos(p.x * 1.9 - t * 0.8));
	float f1 = sin(w.x * 3.1 + sin(w.y * 2.3 + t * 0.7) * 1.4);
	float f2 = sin(w.y * 2.9 + sin(w.x * 2.7 - t * 0.6) * 1.4);
	float f3 = sin((w.x + w.y) * 2.2 + sin((w.x - w.y) * 1.8 + t * 0.5) * 1.2);
	return pow(1.0 - abs(f1), 6.0) + pow(1.0 - abs(f2), 6.0) + pow(1.0 - abs(f3), 6.0);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// position dans le morceau (pas de rotation) + decalage du morceau = position dans le bassin
	vec2 q = abs(wp.xz - (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xz + ctr_off) / half_size;
	float edge = 1.0 - smoothstep(0.55, 1.0, max(q.x, q.y));
	float l = clamp(web(wp.xz, TIME * 0.35), 0.0, 1.6);
	ALBEDO = vec3(0.82, 0.96, 1.0) * l * strength * edge;
}
