# Rng.gd — PRNG deterministe (splitmix64), independant du moteur.
# Meme graine => meme suite, sur toute plateforme. Portable en C++ plus tard.
class_name Rng
extends RefCounted

# constantes splitmix64 (ecrites en decimal signe : Godot refuse les hex > 2^63)
const GOLDEN: int = -7046029254386353131  # 0x9E3779B97F4A7C15
const MIX1: int = -4658895280553007687    # 0xBF58476D1CE4E5B9
const MIX2: int = -7723592293110705685    # 0x94D049BB133111EB

var state: int = 0

func _init(seed_value: int = 0) -> void:
	state = seed_value

# decalage logique a droite sur 64 bits (GDScript >> est arithmetique)
static func lsr(v: int, n: int) -> int:
	if n <= 0: return v
	if n >= 64: return 0
	return (v >> n) & ((1 << (64 - n)) - 1)

# prochain entier 64 bits (bits bruts ; peut etre negatif)
func next_u64() -> int:
	state = state + GOLDEN  # wraparound 64 bits
	var z: int = state
	z = (z ^ lsr(z, 30)) * MIX1
	z = (z ^ lsr(z, 27)) * MIX2
	z = z ^ lsr(z, 31)
	return z

# entier positif sur 63 bits
func next_pos() -> int:
	return lsr(next_u64(), 1)

# flottant dans [0, 1)
func next_float() -> float:
	return float(lsr(next_u64(), 11)) * (1.0 / 9007199254740992.0)

# entier dans [a, b] inclus
func range_i(a: int, b: int) -> int:
	if b <= a: return a
	return a + (next_pos() % (b - a + 1))

# flottant dans [a, b)
func range_f(a: float, b: float) -> float:
	return a + next_float() * (b - a)

# vrai avec probabilite p
func chance(p: float) -> bool:
	return next_float() < p

# choisit un element d'un tableau
func pick(arr: Array):
	return arr[range_i(0, arr.size() - 1)]
