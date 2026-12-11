# AudioSynth.gd — charge et met en cache la banque audio physique 44.1 kHz
# (game/assets/audio/*.wav) pour spatialisation 3D 360° sans perte.
class_name BkrAudioSynth
extends RefCounted

static var _cache: Dictionary = {}

static func load_wav(file_name: String, looped: bool = false) -> AudioStreamWAV:
	var key := file_name + (":L" if looped else "")
	if _cache.has(key):
		return _cache[key]
	var abs_p := ("res://assets/audio/" + file_name)
	var f := FileAccess.open(abs_p, FileAccess.READ)
	if f == null:
		f = FileAccess.open("res://assets/audio/" + file_name, FileAccess.READ)
	if f == null:
		return null
	var bytes := f.get_buffer(f.get_length())
	f.close()
	var wav := _parse_pcm16_wav(bytes, looped)
	_cache[key] = wav
	return wav

static func _parse_pcm16_wav(bytes: PackedByteArray, looped: bool) -> AudioStreamWAV:
	# Parseur RIFF/WAVE rapide pour PCM 16-bit mono 44.1 kHz
	if bytes.size() < 44:
		return null
	var rate := bytes.decode_u32(24)
	var channels := bytes.decode_u16(22)
	var pos := 12
	var pcm := PackedByteArray()
	while pos + 8 <= bytes.size():
		var tag := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var sz := bytes.decode_u32(pos + 4)
		if tag == "data":
			pcm = bytes.slice(pos + 8, mini(pos + 8 + sz, bytes.size()))
			break
		pos += 8 + sz

	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate if rate > 0 else 44100
	w.stereo = (channels == 2)
	w.data = pcm
	if looped:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		# derniere image exclue : le mixeur interpole au-dela de loop_end et lisait hors du tampon,
		# d'ou un clic a chaque tour de boucle (nappe des Poolrooms : pic de -22 dBFS toutes les
		# 4,86 s, mesure par --write-movie)
		w.loop_end = maxi(pcm.size() / (4 if w.stereo else 2) - 1, 1)
	return w

# Bourdonnement fluorescent (regle 30) : synthese additive 60 Hz + harmoniques 120 / 180 / 240 Hz
# avec une legere derive de phase ; la boucle dure 2 s (120 periodes exactes, derive periodique)
# pour etre sans raccord. La modulation lente -6 / +12 dB est appliquee en jeu (CanonDirector).
const HUM_PARTIALS := [[60.0, 0.50, 0.00], [120.0, 0.30, 0.35], [180.0, 0.17, 0.70], [240.0, 0.10, 1.05]]
static func synth_hum() -> AudioStreamWAV:
	if _cache.has("synth_hum"):
		return _cache["synth_hum"]
	var rate := 44100
	var n := rate * 2
	# une image de garde (egale a la premiere, le signal est periodique) : le mixeur interpole
	# au-dela de loop_end et ne doit pas lire hors du tampon
	var pcm := PackedByteArray(); pcm.resize((n + 1) * 2)
	for i in n + 1:
		var t := float(i) / rate
		var s := 0.0
		for p in HUM_PARTIALS:
			var drift: float = float(p[2]) * sin(TAU * t / 2.0 + float(p[0]) * 0.01)
			s += float(p[1]) * sin(TAU * float(p[0]) * t + drift)
		pcm.encode_s16(i * 2, int(clampf(s * 0.62, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = pcm
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	_cache["synth_hum"] = w
	return w

static func get_hum() -> AudioStreamWAV:
	return synth_hum()

# Prise de son reelle CC0 (Antigravity) : couche de grain posee par-dessus la synthese
static func get_real_hum() -> AudioStreamWAV:
	return load_wav("real/neon_hum_0.wav", true)

static func get_buzz() -> AudioStreamWAV:
	var r := load_wav("real/neon_buzz_0.wav", true)
	return r if r != null else load_wav("neon_buzz_failing.wav", true)

static func get_steam() -> AudioStreamWAV:
	return load_wav("pipe_steam_loop.wav", true)

static func get_transformer() -> AudioStreamWAV:
	return load_wav("electrical_transformer.wav", true)

static func get_entity_loop() -> AudioStreamWAV:
	return load_wav("entity_stalk_loop.wav", true)

static func get_room_tone(reverb_kind: String = "carpet_rooms") -> AudioStreamWAV:
	if reverb_kind == "tile_hall":
		return load_wav("room_tone_pool.wav", true)
	if reverb_kind in ["urban_open", "dead_dark", "warehouse"]:
		return load_wav("room_tone_wind.wav", true)
	return load_wav("room_tone_0.wav", true)

# Vrais enregistrements CC0 (assets/audio/real, voir CREDITS.txt) ; repli sur la synthese
const REAL_COUNTS := {
	"step_carpet_dry": 8, "step_carpet_wet": 4, "step_concrete": 6,
	"step_water_ankle": 6, "step_water_knee": 6, "step_water_waist": 6,
	"door_wood_open": 8, "door_wood_close": 10, "door_metal_open": 3, "door_metal_close": 3,
	"door_metal_slam": 2, "door_locked_rattle": 3, "door_creak": 3, "door_creak_open": 1,
}
static var _last_pick: Dictionary = {}

# tirage sans repetition immediate dans une famille de vrais sons
static func real(family: String) -> AudioStreamWAV:
	var n: int = REAL_COUNTS.get(family, 0)
	if n <= 0:
		return null
	var i := randi() % n
	if n > 1 and i == int(_last_pick.get(family, -1)):
		i = (i + 1 + randi() % (n - 1)) % n
	_last_pick[family] = i
	return load_wav("real/%s_%d.wav" % [family, i], false)

static func get_footstep(surface: String, wet: bool, idx: int) -> AudioStreamWAV:
	var fam := ""
	match surface:
		"water_ankle", "water_tile": fam = "step_water_ankle"
		"water_knee": fam = "step_water_knee"
		"water_waist": fam = "step_water_waist"
		"concrete": fam = "step_carpet_wet" if wet else "step_concrete"
		"metal": fam = ""
		_: fam = "step_carpet_wet" if wet else "step_carpet_dry"
	if fam != "":
		var r := real(fam)
		if r != null:
			return r
	var v := posmod(idx, 4)
	if surface == "water_tile":
		return load_wav("step_water_tile_%d.wav" % v, false)
	if surface == "metal":
		return load_wav("step_metal_%d.wav" % v, false)
	if surface == "concrete":
		return load_wav(("step_carpet_wet_%d.wav" if wet else "step_concrete_%d.wav") % v, false)
	return load_wav(("step_carpet_wet_%d.wav" if wet else "step_carpet_dry_%d.wav") % v, false)
