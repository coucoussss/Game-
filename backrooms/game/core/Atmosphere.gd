# Atmosphere.gd — l'AMBIANCE d'un niveau (brouillard, lumiere ambiante, fond)
# derivee de son type (palette) ET de ses lois issues du wiki (densite de
# brouillard, niveau de lumiere). Chaque famille de niveau respire differemment :
# un parking froid n'a pas l'air d'une etendue inondee. Le rendu AAA final reste
# le domaine d'Antigravity ; ceci donne deja a chaque realite son atmosphere.
class_name Atmosphere
extends RefCounted

# [fog_rgb, ambient_rgb, bg_rgb, fog_mult, ambient_energy]
const ATMO := {
	"yellow":   [Color(0.85, 0.78, 0.50), Color(0.22, 0.20, 0.14), Color(0.02, 0.02, 0.025), 1.0, 0.35],
	"concrete": [Color(0.50, 0.52, 0.56), Color(0.14, 0.15, 0.17), Color(0.03, 0.03, 0.035), 1.1, 0.28],
	"water":    [Color(0.30, 0.52, 0.56), Color(0.12, 0.18, 0.20), Color(0.02, 0.04, 0.05),  1.6, 0.30],
	"outdoor":  [Color(0.62, 0.64, 0.62), Color(0.26, 0.26, 0.24), Color(0.04, 0.05, 0.06),  0.6, 0.55],
	"dark":     [Color(0.05, 0.05, 0.07), Color(0.04, 0.04, 0.05), Color(0.005, 0.005, 0.01), 1.4, 0.10],
}

static func tint_for(palette: String) -> Array:
	return ATMO.get(palette, ATMO["yellow"])

# applique l'ambiance a une copie de l'environnement de base (non destructif).
# fog_density et light_level viennent des lois du niveau (donnees du wiki).
static func for_palette(base: Environment, palette: String, fog_density: float, light_level: float) -> Environment:
	var env: Environment = base.duplicate(true) if base != null else Environment.new()
	var a := tint_for(palette)
	env.fog_enabled = true
	env.fog_light_color = a[0]
	env.fog_density = maxf(0.0005, fog_density * float(a[3]))
	env.ambient_light_color = a[1]
	env.ambient_light_energy = float(a[4]) * clampf(0.4 + light_level, 0.4, 1.6)
	env.background_mode = Environment.BG_COLOR
	env.background_color = a[2]
	return env
