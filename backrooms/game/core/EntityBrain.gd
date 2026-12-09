# EntityBrain.gd — comportement des entites observees. Quand personne ne regarde,
# une entite suit sa vie deterministe (Agents.state_at). Quand le joueur est la,
# elle PERCOIT, se SOUVIENT et AGIT : traque, fuite, investigation, errance.
# Logique pure et testable ; le rendu/animation appartient a Antigravity.
class_name EntityBrain
extends RefCounted

# fabrique un etat de comportement initial pour une entite
static func new_runtime(type: String, pos: Vector2) -> Dictionary:
	return {"type": type, "pos": pos, "state": "WANDER", "mem": pos, "seen_t": 0.0}

static func _speed(type: String, hunting: bool) -> float:
	match type:
		"stalker": return 4.2 if hunting else 1.8  # m/s
		"wanderer": return 3.4 if hunting else 1.3
		_: return 1.0  # drifter

# une image de comportement. amb = position "ambiante" (vie deterministe) ;
# ppos = position joueur ; can_see = l'entite voit-elle le joueur.
static func step(rt: Dictionary, amb: Vector2, ppos: Vector2, can_see: bool, dt: float) -> Dictionary:
	if can_see:
		rt["mem"] = ppos
		rt["seen_t"] = 2.0
	else:
		rt["seen_t"] = maxf(0.0, rt["seen_t"] - dt)

	var t: String = rt["type"]
	var pos: Vector2 = rt["pos"]
	var target := amb
	var hunting := false
	match t:
		"stalker":
			if can_see or rt["seen_t"] > 0.0:
				rt["state"] = "HUNT"; target = rt["mem"]; hunting = true
			else:
				rt["state"] = "WANDER"; target = amb
		"wanderer":
			if can_see:
				rt["state"] = "FLEE"
				target = pos + (pos - ppos).normalized() * 10.0
				hunting = true
			else:
				rt["state"] = "WANDER"; target = amb
		_:
			rt["state"] = "WANDER"; target = amb

	var step_len := _speed(t, hunting) * dt
	var to_target := target - pos
	if to_target.length() > step_len:
		pos += to_target.normalized() * step_len
	else:
		pos = target
	rt["pos"] = pos
	return rt

# distance de perception selon le danger du niveau
static func sight_range(danger: int) -> float:
	return 7.0 + danger * 4.5
