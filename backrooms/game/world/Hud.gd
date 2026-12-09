# Hud.gd — Interface en jeu ultra-epuree (cinema pur, zero boite envahissante) :
# - Reticule focal central de 2 px (s'illumine doucement devant une porte ou un objet)
# - Sous-titre contextuel discret en bas d'ecran ("E  —  Ouvrir", "E  —  Eau d'Amande")
# - Murmure d'archive temporaire lors d'une transition de niveau
# - Fiche de terrain M.E.G. consultable uniquement a la demande ([Tab])
# - Timbre camescope VHS 1996 authentique uniquement lorsque le mode VHS ([V]) est actif
extends Control

@onready var lbl: Label = $Panel/Label
var player: Node
var world: Node
var _prompt_lbl: Label
var _flash_lbl: Label
var _vhs_lbl: Label
var _codex_panel: Panel
var _codex_lbl: Label
var timecode_override: bool = false
var _ae_cur: float = 1.0
var _af_hunt: float = 0.0
var _prev_yaw: float = 0.0
var _prev_pitch: float = 0.0

func _ready() -> void:
	world = get_tree().current_scene
	if world == null or not world.has_node("Player"):
		world = owner   # scene instanciee hors current_scene (bancs d'essai, sous-viewport)
	player = world.get_node("Player")
	if has_node("Panel"):
		$Panel.visible = false
	_build_cinema_ui()

func _build_cinema_ui() -> void:
	# Sous-titre d'interaction minimaliste style cinema
	_prompt_lbl = Label.new()
	_prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_lbl.anchors_preset = Control.PRESET_CENTER_BOTTOM
	_prompt_lbl.anchor_left = 0.5; _prompt_lbl.anchor_right = 0.5
	_prompt_lbl.anchor_top = 0.86; _prompt_lbl.anchor_bottom = 0.86
	_prompt_lbl.offset_left = -280; _prompt_lbl.offset_right = 280
	var ps := LabelSettings.new()
	ps.font_size = 15
	ps.font_color = Color(0.96, 0.94, 0.88, 0.92)
	ps.shadow_color = Color(0, 0, 0, 0.82)
	ps.shadow_offset = Vector2(1, 1)
	_prompt_lbl.label_settings = ps
	add_child(_prompt_lbl)

	# Indication ephemere de niveau / evenement en bas a gauche (disparait completement apres 3s)
	_flash_lbl = Label.new()
	_flash_lbl.position = Vector2(42, 0)
	_flash_lbl.anchor_top = 0.91; _flash_lbl.anchor_bottom = 0.91
	_flash_lbl.offset_top = -16; _flash_lbl.offset_bottom = 24
	var fs := LabelSettings.new()
	fs.font_size = 14
	fs.font_color = Color(0.90, 0.87, 0.78, 0.88)
	fs.shadow_color = Color(0, 0, 0, 0.80)
	fs.shadow_offset = Vector2(1, 1)
	_flash_lbl.label_settings = fs
	add_child(_flash_lbl)

	# OSD Camcorder VHS 1996 (visible uniquement quand [V] est actif)
	_vhs_lbl = Label.new()
	_vhs_lbl.position = Vector2(44, 38)
	var vs := LabelSettings.new()
	vs.font_size = 19
	vs.font_color = Color(0.95, 0.95, 0.92, 0.86)
	vs.shadow_color = Color(0, 0, 0, 0.9)
	vs.shadow_offset = Vector2(2, 2)
	_vhs_lbl.label_settings = vs
	_vhs_lbl.visible = false
	add_child(_vhs_lbl)

	# Carnet de terrain ([Tab]) : etat physiologique + sorties du graphe Wiki
	_codex_panel = Panel.new()
	_codex_panel.position = Vector2(42, 42)
	_codex_panel.size = Vector2(540, 270)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.035, 0.86)
	sb.border_width_left = 2
	sb.border_color = Color(0.86, 0.79, 0.60, 0.55)
	sb.content_margin_left = 18; sb.content_margin_right = 18
	sb.content_margin_top = 14; sb.content_margin_bottom = 14
	_codex_panel.add_theme_stylebox_override("panel", sb)
	_codex_panel.visible = false
	add_child(_codex_panel)

	_codex_lbl = Label.new()
	_codex_lbl.position = Vector2(18, 14)
	_codex_lbl.size = Vector2(504, 242)
	_codex_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var cs := LabelSettings.new()
	cs.font_size = 13
	cs.font_color = Color(0.92, 0.90, 0.84, 0.96)
	_codex_lbl.label_settings = cs
	_codex_panel.add_child(_codex_lbl)

func _draw() -> void:
	if world == null or (world.main_menu != null and world.main_menu.is_open):
		return
	# Point focal minimaliste de 2 px au centre (s'eclaire devant un objet interactif)
	var c := size * 0.5
	var active: bool = str(world.nearest_prompt) != ""
	var alpha := 0.78 if active else 0.24
	var rad := 2.4 if active else 1.4
	draw_circle(c, rad, Color(0.96, 0.94, 0.88, alpha))

func _process(dt: float) -> void:
	if player == null or world == null or world.laws == null:
		return
	_step_camcorder_optics(dt)
	var menu_up: bool = world.main_menu != null and world.main_menu.is_open
	visible = not menu_up and not world.shot_mode
	if not visible:
		return

	queue_redraw()
	var pct := func(v): return str(int(round(v * 100)))
	var l: Laws = world.laws
	var vhs: bool = bool(world.vhs_mode) or timecode_override
	_vhs_lbl.visible = vhs

	if vhs:
		var blink := "● REC" if (Time.get_ticks_msec() / 600) % 2 == 0 else "  REC"
		var secs := int(player.minutes * 60.0)
		var hh := (secs / 3600) % 24
		var mm := (secs / 60) % 60
		var ss := secs % 60
		_vhs_lbl.text = "%s   SP   %02d:%02d:%02d\nDEC. 06 1996   %s" % [blink, hh, mm, ss, l.title.to_upper()]

	_prompt_lbl.text = str(world.nearest_prompt)
	if world.flash != "":
		var fade := clampf(float(world._flash_t) / 0.8, 0.0, 1.0)
		_flash_lbl.modulate.a = fade
		_flash_lbl.text = str(world.flash)
	else:
		_flash_lbl.text = ""

	_codex_panel.visible = bool(world.codex_open)
	if world.codex_open:
		var exits: Array = world.graph.exits_of(world.cur_level)
		var ex_list: Array = []
		for i in mini(8, exits.size()):
			ex_list.append("Level " + str(exits[i]["to"]))
		var ex_str := ", ".join(ex_list) if ex_list.size() > 0 else "Non documentées"
		var torch := "%s (%s%%)" % [("Allumée" if player.flashlight_on else "Éteinte"), pct.call(player.battery)]
		_codex_lbl.text = "%s   ·   Classe SD %d   ·   %.0f °C\n" % [l.title.to_upper(), l.sd, l.temperature] \
			+ "Lucidité %s%%   ·   Soif %s%%   ·   Eau d'Amande x%d [H]   ·   Torche : %s\n" % [
				pct.call(player.sanity), pct.call(player.thirst), int(player.almond_count), torch
			] \
			+ "Niveaux explorés : %d / %d\n\n" % [world.store.discovered.size(), world.graph.count()] \
			+ "%s\n\n" % l.lore \
			+ "Passages répertoriés : %s" % ex_str

# Simule l'iris d'auto-exposition lente (constante de temps ~1,2 s) et le pompage d'autofocus
# d'un vrai camescope CCD lorsqu'on leve les yeux vers les dalles fluo ou tourne brusquement.
func _step_camcorder_optics(dt: float) -> void:
	var pmat := world.get("_post_mat") as ShaderMaterial
	if pmat == null:
		return
	var cam_n := player.get_node_or_null("Camera3D") as Camera3D
	var pitch := cam_n.rotation.x if cam_n != null else 0.0
	var yaw: float = player.rotation.y

	# Vitesse angulaire du regard -> declenche un leger pompage d'autofocus (AF hunting)
	var ang_vel := (absf( wrapf(yaw - _prev_yaw, -PI, PI) ) + absf(pitch - _prev_pitch)) / maxf(dt, 0.001)
	_prev_yaw = yaw
	_prev_pitch = pitch
	var target_hunt := clampf((ang_vel - 1.6) * 0.35, 0.0, 1.0)
	_af_hunt = lerpf(_af_hunt, target_hunt, clampf(dt * (7.0 if target_hunt > _af_hunt else 2.2), 0.0, 1.0))

	# Iris lent : ferme legerement le diaphragme quand on regarde les neons au plafond,
	# ouvre le gain AGC dans les zones sombres / blackouts.
	var look_up := clampf(pitch / 0.65, -0.5, 1.0)
	var bo_dark := 0.28 if bool(world.get("_blackout_active")) or world.laws.light_level <= 0.05 else 0.0
	var torch_comp := -0.10 if bool(player.get("flashlight_on")) else 0.0
	var ae_target := clampf(1.0 - look_up * 0.17 + bo_dark + torch_comp, 0.74, 1.38)
	_ae_cur = lerpf(_ae_cur, ae_target, 1.0 - exp(-dt * 1.15))

	pmat.set_shader_parameter("auto_exposure", _ae_cur)
	pmat.set_shader_parameter("af_hunt", _af_hunt)
