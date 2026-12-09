# RealityField.gd — champ de "finesse de la realite". Le noclip du wiki n'est pas
# un bouton : c'est ce qui se passe quand la realite est mince a un endroit. Ce
# champ, deterministe, dit a quel point elle l'est en chaque point d'un niveau.
class_name RealityField
extends RefCounted

var _noise: FastNoiseLite

func _init(universe_seed: int, level_id: String) -> void:
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.012
	_noise.seed = int(Seeds.level_seed(universe_seed, level_id) & 0x7FFFFFFF)

# finesse en (x, z) monde : 0 = realite solide, 1 = quasi dechiree
func thinness(x: float, z: float) -> float:
	var n: float = _noise.get_noise_2d(x, z)  # [-1, 1]
	return clampf((n + 1.0) * 0.5, 0.0, 1.0)

# la realite cede-t-elle ici ? (seuil = fragilite de base du niveau via les lois)
func is_thin(x: float, z: float, base_thinness: float) -> bool:
	# plus base_thinness est grand, plus le seuil pour "mince" est bas
	return thinness(x, z) > (1.0 - clampf(base_thinness * 6.0, 0.05, 0.6))
