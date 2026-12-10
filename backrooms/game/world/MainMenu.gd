# MainMenu.gd — Interface d'accueil et de pause cinematographique (direction artistique film / A24).
# Arriere-plan 3D temps reel + constellation procedurale animee des 616 niveaux du graphe Wiki,
# navigateur interactif des 616 niveaux et calibration Audio 360° / Optique / Controles.
class_name BkrMainMenu
extends CanvasLayer

var world: Node
var is_open: bool = true
var has_started_once: bool = false

var _root: Control
var _constellation: Control
var _play_btn: Button
var _sub_archive: PanelContainer
var _sub_settings: PanelContainer
var _search_edit: LineEdit
var _level_list: ItemList
var _filtered_ids: Array = []
var _selected_level: String = "0"
var _dossier_title: Label
var _dossier_meta: Label
var _dossier_body: Label
var _ui_sfx: AudioStreamPlayer
# Musique du menu (choisie par Leo) : boucle, fondu entrant a l'ouverture, sortant au depart
const MENU_MUSIC_PATH := "res://assets/audio/menu_music.mp3"
const MENU_MUSIC_DB := -11.0
var _music: AudioStreamPlayer
var _music_target_db: float = -80.0

# Donnees pre-calculees pour l'animation du graphe des 616 niveaux
var _nodes_vis: Array = []   # Array de {id:String, title:String, pos:Vector2, r:float, arch:String}
var _edges_vis: Array = []   # Array de Vector2i(idx_a, idx_b)
var _focus_idx: int = 0
var _focus_timer: float = 0.0
var _anim_t: float = 0.0

func setup(w: Node, start_open: bool = true) -> void:
	world = w
	layer = 5
	_ui_sfx = AudioStreamPlayer.new()
	_ui_sfx.volume_db = -9.0
	add_child(_ui_sfx)
	_music = AudioStreamPlayer.new()
	_music.volume_db = -80.0
	var ms := _load_menu_music()
	if ms != null:
		_music.stream = ms
	add_child(_music)

	_prepare_graph_constellation()
	_build_ui()
	set_menu_open(start_open, false)

# Lecture brute des octets MP3 : fonctionne avec ou sans fichiers .import (build portable)
func _load_menu_music() -> AudioStream:
	var bytes := FileAccess.get_file_as_bytes(MENU_MUSIC_PATH)
	if bytes.is_empty():
		return null
	var s := AudioStreamMP3.new()
	s.data = bytes
	s.loop = true
	return s

func _step_music(dt: float) -> void:
	if _music == null or _music.stream == null:
		return
	var want: float = _music_target_db
	if world != null and world.shot_mode:
		want = -80.0
	if want > -79.0 and not _music.playing:
		_music.play()
	# fondu : ~1,5 s a l'entree, ~1 s a la sortie
	var rate := 40.0 if want > _music.volume_db else 60.0
	_music.volume_db = move_toward(_music.volume_db, want, rate * dt)
	if want <= -79.0 and _music.volume_db <= -79.0 and _music.playing:
		_music.stop()

func _play_ui_sound(fname: String, db: float = -10.0, pitch: float = 1.0) -> void:
	if _ui_sfx == null or (world != null and world.shot_mode):
		return
	var st := BkrAudioSynth.load_wav(fname, false)
	if st != null:
		_ui_sfx.stream = st
		_ui_sfx.volume_db = db
		_ui_sfx.pitch_scale = pitch
		_ui_sfx.play()

func _prepare_graph_constellation() -> void:
	_nodes_vis.clear()
	_edges_vis.clear()
	if world == null or world.graph == null:
		return
	var keys: Array = world.graph.levels.keys()
	keys.sort_custom(func(a, b): return int(str(a)) < int(str(b)))
	var id_to_idx := {}
	var n_total := maxi(1, keys.size())
	# Spirale de Phyllotaxis (nombre d'or) : repartit harmonieusement les 616 niveaux !
	var golden := 2.39996323
	for i in keys.size():
		var lid := str(keys[i])
		var ldict: Dictionary = world.graph.level(lid)
		var rad := sqrt(float(i + 1) / float(n_total))
		var ang := float(i) * golden
		var p := Vector2(cos(ang) * rad, sin(ang) * rad * 0.78)
		id_to_idx[lid] = i
		_nodes_vis.append({
			"id": lid,
			"title": str(ldict.get("title", "Level " + lid)),
			"pos": p,
			"r": 2.6 if i < 12 else 1.5,
		})
	# Echantillonne jusqu'a 420 connexions reelles du graphe Wiki pour les impulsions lumineuses
	var step := maxi(1, world.graph.edges.size() / 420)
	for e_i in range(0, world.graph.edges.size(), step):
		var e: Dictionary = world.graph.edges[e_i]
		var ia: int = id_to_idx.get(str(e.get("from", "")), -1)
		var ib: int = id_to_idx.get(str(e.get("to", "")), -1)
		if ia >= 0 and ib >= 0 and ia != ib:
			_edges_vis.append(Vector2i(ia, ib))

func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	# Couche de dessin vectoriel temps reel (degrade cinema + constellation des 616 niveaux + oscilloscope)
	_constellation = _ConstellationLayer.new()
	_constellation.menu = self
	_constellation.set_anchors_preset(Control.PRESET_FULL_RECT)
	_constellation.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_constellation)

	# Colonne editoriale gauche (typographie pure, sans cadre artificiel)
	var left_col := VBoxContainer.new()
	left_col.position = Vector2(84, 108)
	left_col.size = Vector2(470, 820)
	left_col.add_theme_constant_override("separation", 10)
	_root.add_child(left_col)

	var overline := Label.new()
	overline.text = "ARCHIVES TOPOLOGIQUES   ·   616 NIVEAUX RÉPERTORIÉS"
	overline.label_settings = _make_ls(11, Color(0.72, 0.68, 0.58, 0.78))
	left_col.add_child(overline)

	var title := Label.new()
	title.text = "LES BACKROOMS"
	title.label_settings = _make_ls(40, Color(0.96, 0.94, 0.89, 0.98))
	left_col.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Simulation liminale intégrale  —  Acoustique 360° & Géométrie non-euclidienne"
	subtitle.label_settings = _make_ls(13, Color(0.76, 0.73, 0.66, 0.82))
	left_col.add_child(subtitle)

	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(360, 1)
	rule.color = Color(0.86, 0.80, 0.65, 0.26)
	left_col.add_child(rule)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(10, 44)
	left_col.add_child(spacer)

	_play_btn = _make_nav_button("ENTRER DANS LA RÉALITÉ", func():
		_play_ui_sound("ui_select.wav", -7.0, 1.0)
		set_menu_open(false, true)
	)
	left_col.add_child(_play_btn)

	var btn_arch := _make_nav_button("INDEX DES 616 NIVEAUX", func():
		_play_ui_sound("ui_select.wav", -8.0, 1.04)
		_sub_settings.visible = false
		_sub_archive.visible = not _sub_archive.visible
		if _sub_archive.visible:
			_populate_level_list(_search_edit.text)
	)
	left_col.add_child(btn_arch)

	var btn_set := _make_nav_button("PARAMÈTRES AUDIO & OPTIQUE", func():
		_play_ui_sound("ui_select.wav", -8.0, 0.98)
		_sub_archive.visible = false
		_sub_settings.visible = not _sub_settings.visible
	)
	left_col.add_child(btn_set)

	var spacer2 := Control.new()
	spacer2.custom_minimum_size = Vector2(10, 18)
	left_col.add_child(spacer2)

	var btn_quit := _make_nav_button("QUITTER L'EXPÉRIENCE", func():
		get_tree().quit()
	)
	left_col.add_child(btn_quit)

	var spacer_foot := Control.new()
	spacer_foot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_child(spacer_foot)

	var footer := Label.new()
	footer.text = "ZQSD / Flèches : Se déplacer   ·   E : Ouvrir / Saisir   ·   Clic Droit / L : Lampe torche\nTab : Fiche de terrain   ·   V : Pellicule 35mm / VHS 1996   ·   Échap : Menu"
	footer.label_settings = _make_ls(12, Color(0.62, 0.60, 0.55, 0.72))
	left_col.add_child(footer)

	_build_archive_drawer()
	_build_settings_drawer()

func _make_ls(sz: int, col: Color) -> LabelSettings:
	var ls := LabelSettings.new()
	ls.font_size = sz
	ls.font_color = col
	ls.shadow_color = Color(0, 0, 0, 0.65)
	ls.shadow_offset = Vector2(1, 1)
	return ls

func _make_nav_button(label_txt: String, on_click: Callable) -> Button:
	var b := Button.new()
	b.text = label_txt
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(390, 46)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var sb_norm := StyleBoxFlat.new()
	sb_norm.bg_color = Color(0.08, 0.08, 0.09, 0.0)
	sb_norm.border_width_left = 2
	sb_norm.border_color = Color(0.85, 0.78, 0.58, 0.18)
	sb_norm.content_margin_left = 18

	var sb_hov := StyleBoxFlat.new()
	sb_hov.bg_color = Color(0.92, 0.86, 0.70, 0.08)
	sb_hov.border_width_left = 3
	sb_hov.border_color = Color(0.96, 0.90, 0.72, 0.95)
	sb_hov.content_margin_left = 26

	b.add_theme_stylebox_override("normal", sb_norm)
	b.add_theme_stylebox_override("hover", sb_hov)
	b.add_theme_stylebox_override("pressed", sb_hov)
	b.add_theme_stylebox_override("focus", sb_hov)
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", Color(0.88, 0.86, 0.80, 0.88))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.92, 1.0))
	b.mouse_entered.connect(func(): _play_ui_sound("ui_hover.wav", -15.0, randf_range(0.96, 1.05)))
	b.pressed.connect(on_click)
	return b

func _make_drawer_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.035, 0.04, 0.90)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.86, 0.80, 0.64, 0.22)
	sb.content_margin_left = 28; sb.content_margin_right = 28
	sb.content_margin_top = 24; sb.content_margin_bottom = 24
	return sb

func _build_archive_drawer() -> void:
	_sub_archive = PanelContainer.new()
	_sub_archive.position = Vector2(560, 108)
	_sub_archive.size = Vector2(820, 660)
	_sub_archive.add_theme_stylebox_override("panel", _make_drawer_style())
	_sub_archive.visible = false
	_root.add_child(_sub_archive)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 24)
	_sub_archive.add_child(hbox)

	# Colonne liste + recherche
	var col_l := VBoxContainer.new()
	col_l.custom_minimum_size = Vector2(310, 0)
	col_l.add_theme_constant_override("separation", 10)
	hbox.add_child(col_l)

	var hdr := Label.new()
	hdr.text = "CATALOGUE DES NIVEAUX (616)"
	hdr.label_settings = _make_ls(12, Color(0.78, 0.73, 0.60, 0.90))
	col_l.add_child(hdr)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Filtrer (ex: 0, 37, Pool, Hotel, Pipe...)"
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(_populate_level_list)
	col_l.add_child(_search_edit)

	_level_list = ItemList.new()
	_level_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_level_list.item_selected.connect(_on_level_selected)
	col_l.add_child(_level_list)

	# Colonne fiche descriptive + transfert direct
	var col_r := VBoxContainer.new()
	col_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_r.add_theme_constant_override("separation", 12)
	hbox.add_child(col_r)

	_dossier_title = Label.new()
	_dossier_title.text = "Level 0"
	_dossier_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dossier_title.label_settings = _make_ls(24, Color(0.96, 0.94, 0.88, 1.0))
	col_r.add_child(_dossier_title)

	_dossier_meta = Label.new()
	_dossier_meta.label_settings = _make_ls(13, Color(0.80, 0.73, 0.55, 0.92))
	col_r.add_child(_dossier_meta)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color(0.85, 0.78, 0.62, 0.22)
	col_r.add_child(sep)

	_dossier_body = Label.new()
	_dossier_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dossier_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dossier_body.label_settings = _make_ls(14, Color(0.84, 0.82, 0.77, 0.92))
	col_r.add_child(_dossier_body)

	var launch_btn := _make_nav_button("TRANSFÉRER VERS CE NIVEAU", func():
		_play_ui_sound("ui_select.wav", -6.0, 0.95)
		set_menu_open(false, false)
		if world != null:
			world.transition_to_level(_selected_level)
	)
	col_r.add_child(launch_btn)

func _populate_level_list(filter_txt: String) -> void:
	if _level_list == null or world == null or world.graph == null:
		return
	_level_list.clear()
	_filtered_ids.clear()
	var q := filter_txt.strip_edges().to_lower()
	var keys: Array = world.graph.levels.keys()
	keys.sort_custom(func(a, b): return int(str(a)) < int(str(b)))
	for k in keys:
		var lid := str(k)
		var ldict: Dictionary = world.graph.level(lid)
		var t := str(ldict.get("title", "Level " + lid))
		if q == "" or lid.to_lower().contains(q) or t.to_lower().contains(q):
			_filtered_ids.append(lid)
			_level_list.add_item(t)
	if _filtered_ids.size() > 0:
		var idx := _filtered_ids.find(world.cur_level)
		if idx < 0: idx = 0
		_level_list.select(idx)
		_on_level_selected(idx)

func _on_level_selected(idx: int) -> void:
	if idx < 0 or idx >= _filtered_ids.size():
		return
	_selected_level = str(_filtered_ids[idx])
	var l := Laws.for_level(_selected_level)
	_dossier_title.text = l.title
	_dossier_meta.text = "Difficulté de survie : Classe %d   ·   %.0f °C   ·   Archétype : %s" % [l.sd, l.temperature, l.archetype]
	var exits: Array = world.graph.exits_of(_selected_level)
	var ex_names: Array = []
	for i in mini(6, exits.size()):
		ex_names.append("Level " + str(exits[i]["to"]))
	var ex_txt := ", ".join(ex_names) if ex_names.size() > 0 else "Non cartographiées"
	_dossier_body.text = "%s\n\nConnexions connues dans le graphe :\n%s" % [l.lore, ex_txt]

func _build_settings_drawer() -> void:
	_sub_settings = PanelContainer.new()
	_sub_settings.position = Vector2(560, 84)
	_sub_settings.size = Vector2(660, 720)
	_sub_settings.add_theme_stylebox_override("panel", _make_drawer_style())
	_sub_settings.visible = false
	_root.add_child(_sub_settings)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 13)
	_sub_settings.add_child(vbox)

	var hdr := Label.new()
	hdr.text = "CALIBRATION AUDIO 360° & RENDU OPTIQUE"
	hdr.label_settings = _make_ls(13, Color(0.82, 0.76, 0.60, 0.95))
	vbox.add_child(hdr)

	_add_slider_row(vbox, "Volume Général (Master)", -30.0, 6.0, 0.0, func(v: float):
		AudioServer.set_bus_volume_db(0, v)
		AudioServer.set_bus_mute(0, v <= -29.5)
	)
	_add_slider_row(vbox, "Réverbération & Acoustique Spatiale 360°", -24.0, 6.0, 0.0, func(v: float):
		var bi := AudioServer.get_bus_index(BkrAudioEngine.BUS_NAME)
		if bi >= 0:
			AudioServer.set_bus_volume_db(bi, v)
	)
	_add_slider_row(vbox, "Sensibilité du Regard (Souris)", 0.4, 2.4, 1.0, func(v: float):
		if world != null and world.player != null:
			world.player.mouse_sens = 0.0021 * v
	)
	_add_slider_row(vbox, "Focale Caméra (Champ de vision °)", 62.0, 96.0, 72.0, func(v: float):
		if world != null and world.player != null and world.player.cam != null:
			world.player.cam.fov = v
	)
	_add_slider_row(vbox, "Optique Caméra Found-Footage (0 = Désactivé)", 0.0, 1.2, 0.78, func(v: float):
		if world != null and world._post_mat != null:
			world._post_mat.set_shader_parameter("camcorder_amount", v)
	)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color(0.85, 0.78, 0.62, 0.20)
	vbox.add_child(sep)

	_add_toggle_row(vbox, "Auto-Exposition Lente & Respiration Autofocus", true, func(on: bool):
		if world != null and world._post_mat != null:
			world._post_mat.set_shader_parameter("auto_exp_enabled", 1.0 if on else 0.0)
	)
	_add_toggle_row(vbox, "Bande Magnétique VHS 1996 (Jitter & Chroma)", false, func(on: bool):
		if world != null:
			world.set_vhs_mode(on)
	)
	_add_toggle_row(vbox, "Timecode Caméscope OSD (REC 1996)", false, func(on: bool):
		if world != null:
			var hud_n := world.get_node_or_null("CanvasLayer/Hud")
			if hud_n != null:
				hud_n.set("timecode_override", on)
	)
	_add_toggle_row(vbox, "Reflets Temps Réel sur Sols Humides (SSR)", true, func(on: bool):
		if world != null and world.world_env != null and world.world_env.environment != null:
			world.world_env.environment.ssr_enabled = on
	)
	_add_toggle_row(vbox, "Brouillard Volumétrique Physique", true, func(on: bool):
		if world != null and world.world_env != null and world.world_env.environment != null:
			world.world_env.environment.volumetric_fog_enabled = on
	)
	# Poolrooms (rapport Gemini 2) : profil de generation et mode acoustique, sauvegardes a part
	_add_toggle_row(vbox, "Poolrooms : profil Étendu (sinon Puriste, salles canon seules)", BkrPoolGen.profile == "etendu", func(on: bool):
		BkrPoolGen.profile = "etendu" if on else "puriste"
		BkrPoolGen.save_settings()
	)
	_add_toggle_row(vbox, "Poolrooms : acoustique Anomalie Sublimity (sinon Réalisme)", BkrPoolGen.acoustic_mode == "sublimity", func(on: bool):
		BkrPoolGen.acoustic_mode = "sublimity" if on else "realisme"
		BkrPoolGen.save_settings()
		if world != null and world.audio_eng != null:
			world.audio_eng.apply_acoustic_mode()
	)
	_add_toggle_row(vbox, "Poolrooms : GI des grands halls (VoxelGI, calcul à l'entrée)", true, func(on: bool):
		if world != null:
			world.hall_gi_enabled = on
	)
	_add_toggle_row(vbox, "Synchronisation Verticale (VSync)", true, func(on: bool):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if on else DisplayServer.VSYNC_DISABLED)
	)

func _add_slider_row(parent: VBoxContainer, label_txt: String, min_v: float, max_v: float, init_v: float, cb: Callable) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var hb := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.label_settings = _make_ls(14, Color(0.90, 0.88, 0.83, 0.94))
	var val_lbl := Label.new()
	val_lbl.text = "%.1f" % init_v
	val_lbl.label_settings = _make_ls(13, Color(0.76, 0.72, 0.60, 0.88))
	hb.add_child(lbl)
	hb.add_child(val_lbl)
	vb.add_child(hb)

	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = 0.1
	sl.value = init_v
	sl.value_changed.connect(func(v: float):
		val_lbl.text = "%.1f" % v
		cb.call(v)
	)
	vb.add_child(sl)
	parent.add_child(vb)

func _add_toggle_row(parent: VBoxContainer, label_txt: String, init_on: bool, cb: Callable) -> void:
	var cb_btn := CheckButton.new()
	cb_btn.text = label_txt
	cb_btn.button_pressed = init_on
	cb_btn.add_theme_font_size_override("font_size", 14)
	cb_btn.add_theme_color_override("font_color", Color(0.90, 0.88, 0.83, 0.94))
	cb_btn.toggled.connect(func(on: bool):
		_play_ui_sound("ui_hover.wav", -12.0, 1.05 if on else 0.92)
		cb.call(on)
	)
	parent.add_child(cb_btn)

func set_menu_open(open: bool, with_crt_burst: bool = false) -> void:
	is_open = open
	visible = open
	_music_target_db = MENU_MUSIC_DB if open else -80.0
	if not open:
		_sub_archive.visible = false
		_sub_settings.visible = false
		var first_entry := not has_started_once
		has_started_once = true
		if _play_btn != null:
			_play_btn.text = "REPRENDRE L'EXPLORATION"
		if world != null and world.player != null:
			world.player.menu_locked = false
			if not world.shot_mode:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if with_crt_burst and first_entry and world != null:
			world.play_crt_wake_pulse()
	else:
		if world != null and world.player != null:
			world.player.menu_locked = true
			if not world.shot_mode:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _process(dt: float) -> void:
	_step_music(dt)
	if not is_open:
		return
	_anim_t += dt
	_focus_timer += dt
	if _focus_timer >= 2.8 and _nodes_vis.size() > 0:
		_focus_timer = 0.0
		# Balaye les niveaux iconiques et l'ensemble des 616 niveaux sur la carte temps reel
		var iconic := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 37, 69, 94, 188, 399, 500]
		_focus_idx = iconic[int(_anim_t / 2.8) % iconic.size()] % _nodes_vis.size()
	if _constellation != null:
		_constellation.queue_redraw()


class _ConstellationLayer extends Control:
	var menu: BkrMainMenu

	func _draw() -> void:
		if menu == null:
			return
		var sz := size
		var t := menu._anim_t

		# Voile asymetrique cinema : sombre et profond a gauche pour la lisibilite, ouvert sur la 3D vivante a droite !
		var bands := 28
		for b in bands:
			var u0 := float(b) / float(bands)
			var w := sz.x / float(bands) + 1.0
			var alpha := lerpf(0.90, 0.28, smoothstep(0.0, 0.72, u0))
			draw_rect(Rect2(u0 * sz.x, 0.0, w, sz.y), Color(0.025, 0.024, 0.028, alpha))

		# Centre de la constellation des 616 niveaux sur la moitie droite de l'ecran
		var center := Vector2(sz.x * 0.69, sz.y * 0.49)
		var radius := minf(sz.x, sz.y) * 0.39
		var rot := t * 0.038
		var ca := cos(rot); var sa := sin(rot)

		# Cercles topographiques ultra-fins (1 px)
		for ring_r in [0.32, 0.64, 0.96]:
			draw_arc(center, radius * ring_r, 0.0, TAU, 96, Color(0.86, 0.80, 0.64, 0.055), 1.0, true)

		# Connexions du graphe inter-niveaux + impulsions de transit en temps reel
		var nodes := menu._nodes_vis
		var edges := menu._edges_vis
		for e_i in edges.size():
			var ev: Vector2i = edges[e_i]
			var pa_raw: Vector2 = nodes[ev.x]["pos"]
			var pb_raw: Vector2 = nodes[ev.y]["pos"]
			var pa := center + Vector2(pa_raw.x * ca - pa_raw.y * sa, pa_raw.x * sa + pa_raw.y * ca) * radius
			var pb := center + Vector2(pb_raw.x * ca - pb_raw.y * sa, pb_raw.x * sa + pb_raw.y * ca) * radius
			draw_line(pa, pb, Color(0.85, 0.78, 0.60, 0.065), 1.0, true)
			# Impulsion voyageant le long de certaines aretes du graphe
			if (e_i % 9) == 0:
				var u := fmod(t * 0.35 + float(e_i) * 0.17, 1.0)
				var pp := pa.lerp(pb, u)
				draw_circle(pp, 1.8, Color(0.98, 0.92, 0.72, 0.42 * sin(u * PI)))

		# Les 616 nœuds de niveaux Backrooms
		for i in nodes.size():
			var pr: Vector2 = nodes[i]["pos"]
			var p := center + Vector2(pr.x * ca - pr.y * sa, pr.x * sa + pr.y * ca) * radius
			var is_focus := (i == menu._focus_idx)
			var col := Color(0.98, 0.93, 0.76, 0.92) if is_focus else Color(0.86, 0.82, 0.70, 0.34)
			draw_circle(p, float(nodes[i]["r"]) * (1.8 if is_focus else 1.0), col)
			if is_focus and not menu._sub_archive.visible and not menu._sub_settings.visible:
				var pulse_r := 9.0 + 5.0 * sin(t * 3.2)
				draw_arc(p, pulse_r, 0.0, TAU, 32, Color(0.98, 0.92, 0.74, 0.55), 1.0, true)
				var callout := p + Vector2(18.0, -14.0)
				draw_line(p + Vector2(6.0, -6.0), callout, Color(0.95, 0.88, 0.68, 0.55), 1.0, true)
				var fnt := ThemeDB.fallback_font
				if fnt != null:
					draw_string(fnt, callout + Vector2(6.0, 4.0), str(nodes[i]["title"]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.96, 0.93, 0.84, 0.88))

		# Ligne d'oscilloscope analogique 60 Hz discrete en bas a droite
		var ox0 := sz.x * 0.56
		var ox1 := sz.x - 72.0
		var oy := sz.y - 54.0
		var prev := Vector2(ox0, oy)
		for s in range(1, 90):
			var u := float(s) / 89.0
			var x := lerpf(ox0, ox1, u)
			var env := sin(u * PI)
			var wave := sin(u * 42.0 - t * 9.0) * 4.5 + sin(u * 113.0 + t * 21.0) * 1.6
			var cur := Vector2(x, oy + wave * env)
			draw_line(prev, cur, Color(0.86, 0.80, 0.64, 0.28), 1.0, true)
			prev = cur
