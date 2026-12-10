# BuildPlayerBody.gd — fabrique assets/models/player/player_body.glb a partir de deux packs CC0
# de Quaternius : le corps « Universal Base Characters » (Superhero_Male_FullBody) et les animations
# « Universal Animation Library » (meme squelette de 65 os, memes noms). Outil de developpement :
#   godot --headless --path game --script core/BuildPlayerBody.gd -- --body=<gltf> --anims=<glb>
extends SceneTree

const KEEP := ["Idle_Loop", "Walk_Loop", "Jog_Fwd_Loop", "Sprint_Loop", "Crouch_Idle_Loop",
	"Crouch_Fwd_Loop", "Swim_Idle_Loop", "Swim_Fwd_Loop", "Jump_Start", "Jump_Loop", "Jump_Land"]

func _init() -> void:
	var body_p := ""
	var anim_p := ""
	var out_p := "res://assets/models/player/player_body.glb"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--body="): body_p = a.substr(7)
		elif a.begins_with("--anims="): anim_p = a.substr(8)
		elif a.begins_with("--out="): out_p = a.substr(6)
	var body := _load(body_p)
	var anims := _load(anim_p)
	if body == null or anims == null:
		push_error("BuildPlayerBody : fichiers introuvables")
		quit(1)
		return
	var src := anims.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var ap := body.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap == null:
		ap = AnimationPlayer.new()
		ap.name = "AnimationPlayer"
		body.add_child(ap)
		ap.owner = body
	var lib := AnimationLibrary.new()
	for n in KEEP:
		if src.has_animation(n):
			lib.add_animation(n, src.get_animation(n).duplicate(true))
	ap.add_animation_library("", lib)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_p.get_base_dir()))
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_scene(body, st)
	if err == OK:
		err = doc.write_to_filesystem(st, ProjectSettings.globalize_path(out_p))
	print("player_body : ", "OK " + out_p if err == OK else "erreur %d" % err, " (", lib.get_animation_list().size(), " animations)")
	quit(0 if err == OK else 1)

func _load(p: String) -> Node:
	var d := GLTFDocument.new()
	var s := GLTFState.new()
	if p == "" or d.append_from_file(p, s) != OK:
		return null
	var r := d.generate_scene(s)
	_own(r, r)
	return r

func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		_own(c, root)
