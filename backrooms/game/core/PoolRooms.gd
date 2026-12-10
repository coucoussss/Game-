# PoolRooms.gd — constructeurs des 48 archetypes des Poolrooms (rapport Gemini n°2, familles 1 a 8).
# Chaque constructeur pose la geometrie, l'eau, la lumiere et le graphe interne d'une salle de 24 m.
# Travail en cours : le generateur (core/PoolGen.gd) n'est pas encore branche sur GrammarGen.
class_name BkrPoolRooms
extends RefCounted

static func build(_pg: BkrPoolGen, _c: BkrPoolGen.Cell) -> void:
	pass
