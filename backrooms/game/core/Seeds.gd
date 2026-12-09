# Seeds.gd — graines hierarchiques : univers -> niveau -> chunk -> usage.
# Garantit qu'un meme endroit donne toujours le meme resultat, sans rien stocker.
class_name Seeds
extends RefCounted

# melange deux entiers 64 bits (base splitmix64) — associatif en chaine
static func mix(a: int, b: int) -> int:
	var z: int = (a ^ (b + Rng.GOLDEN + (a << 6) + Rng.lsr(a, 2)))
	z = (z ^ Rng.lsr(z, 30)) * Rng.MIX1
	z = (z ^ Rng.lsr(z, 27)) * Rng.MIX2
	return z ^ Rng.lsr(z, 31)

# graine d'un niveau a partir de la graine d'univers et du numero de niveau (texte)
static func level_seed(universe_seed: int, level_id: String) -> int:
	var h: int = universe_seed
	for c in level_id.to_utf8_buffer():
		h = mix(h, c)
	return mix(h, 0x4C56454C)  # "LVEL"

# graine d'un chunk (x, y) dans un niveau
static func chunk_seed(level_seed_value: int, cx: int, cy: int) -> int:
	return mix(mix(level_seed_value, cx), cy * 0x100000001B3)

# graine derivee pour un usage nomme (ex: "walls", "lights", "entities")
static func sub_seed(base: int, tag: String) -> int:
	var h: int = base
	for c in tag.to_utf8_buffer():
		h = mix(h, c)
	return h

# cree un Rng pret a l'emploi pour un usage dans un chunk
static func chunk_rng(universe_seed: int, level_id: String, cx: int, cy: int, tag: String) -> Rng:
	var ls: int = level_seed(universe_seed, level_id)
	var cs: int = chunk_seed(ls, cx, cy)
	return Rng.new(sub_seed(cs, tag))
