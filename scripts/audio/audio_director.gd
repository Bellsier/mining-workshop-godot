extends Node
## Sound for the whole game: three buses under Master (Music, Ambient, Sfx) with their own volume, music and
## ambience that follow the region the player is in (crossfading on a change), and short effects.
##
## Every sound here is synthesized by this script at run time (simple tones and filtered noise). No recorded
## or third-party audio is used, so there is nothing whose rights are unknown. These are placeholders: the
## final music and ambience are to be made separately and can replace a theme by putting a file at
## res://audio/music/<theme>.ogg or res://audio/ambient/<kind>.ogg (checked first; none exist yet).
##
## Volumes are a player setting, kept in user://audio_settings.cfg, not in the game save.

const BUSES := ["Music", "Ambient", "Sfx"]
const DEFAULT_VOLUME := {"Music": 0.6, "Ambient": 0.5, "Sfx": 0.7}
const SETTINGS_PATH := "user://audio_settings.cfg"
const RATE := 16000
const FADE := 1.5

## Region key -> [music theme, ambient kind]. Keys come from region_for().
const REGIONS := {
	"village": ["meadow", "birds"],
	"tunnel": ["tunnel", "drip"],
	"house": ["home", "fire"],
	"moss": ["moss", "leaves"],
	"mist": ["mist", "water"],
	"frost": ["frost", "wind"],
	"volcano": ["volcano", "rumble"],
	"canyon": ["canyon", "wind"],
	"starlight": ["starlight", "chime"],
	"meadow": ["meadow", "birds"],
	"underground": ["underground", "drip"],
	"temple": ["temple", "hum"],
}

## Music themes: root frequency, scale steps (semitones), beats per minute, notes of the pattern
## (scale indexes, -1 = rest), and the timbre (sine, soft square, bell).
const THEMES := {
	"meadow": [262.0, [0, 2, 4, 7, 9], 84, [0, 2, 4, 2, 3, 2, 1, -1], "sine"],
	"home": [220.0, [0, 2, 4, 7, 9], 66, [0, 1, 2, -1, 2, 1, 0, -1], "sine"],
	"tunnel": [147.0, [0, 3, 5, 7, 10], 60, [0, -1, 2, -1, 1, -1, 0, -1], "square"],
	"moss": [196.0, [0, 2, 3, 7, 9], 72, [0, 2, 1, 3, 2, 1, 0, -1], "sine"],
	"mist": [175.0, [0, 2, 3, 5, 7], 64, [2, 1, 0, -1, 1, 2, 3, -1], "sine"],
	"frost": [294.0, [0, 2, 4, 7, 11], 58, [4, 3, 2, -1, 1, 2, 0, -1], "bell"],
	"volcano": [131.0, [0, 1, 4, 5, 7], 76, [0, 0, 2, -1, 0, 3, 1, -1], "square"],
	"canyon": [165.0, [0, 3, 5, 7, 10], 80, [0, 2, 3, 2, 4, 3, 1, -1], "square"],
	"starlight": [349.0, [0, 2, 4, 7, 9], 62, [4, -1, 3, -1, 2, 1, 2, -1], "bell"],
	"underground": [156.0, [0, 2, 3, 7, 8], 60, [0, -1, 1, 2, -1, 1, 0, -1], "sine"],
	"temple": [117.0, [0, 1, 5, 6, 10], 48, [0, -1, -1, 1, -1, -1, 3, -1], "bell"],
}

var _volume := DEFAULT_VOLUME.duplicate()
## Where volumes are kept; "" keeps them in memory only (tests).
var settings_path := SETTINGS_PATH
var _music: Array[AudioStreamPlayer] = []
var _ambient: Array[AudioStreamPlayer] = []
var _sfx: AudioStreamPlayer
var _cache := {}
var _region := ""
var _tweens: Array = []
## Region changes seen (for tests): each entry [region, theme, ambient].
var history: Array = []

func _ready() -> void:
	ensure_buses()
	_load_settings()
	for i in 2:
		_music.append(_player("Music"))
		_ambient.append(_player("Ambient"))
	_sfx = _player("Sfx")

func _player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	p.volume_db = -80.0
	add_child(p)
	return p

## Adds the three buses (sending to Master) once.
static func ensure_buses() -> void:
	for name: String in BUSES:
		if AudioServer.get_bus_index(name) == -1:
			AudioServer.add_bus()
			var index := AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, name)
			AudioServer.set_bus_send(index, "Master")

# --- settings -------------------------------------------------------------------------------------------

func volume(bus: String) -> float:
	return float(_volume.get(bus, 0.0))

## Sets a bus volume (0..1, steps of 0.1) and keeps it in the settings file.
func set_volume(bus: String, value: float) -> void:
	if not _volume.has(bus):
		return
	_volume[bus] = clampf(snappedf(value, 0.1), 0.0, 1.0)
	_apply(bus)
	var cfg := ConfigFile.new()
	for b: String in _volume:
		cfg.set_value("volume", b, _volume[b])
	if not settings_path.is_empty():
		cfg.save(settings_path)

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if not settings_path.is_empty() and cfg.load(settings_path) == OK:
		for b: String in _volume:
			var v: Variant = cfg.get_value("volume", b, _volume[b])
			if (v is float or v is int) and is_finite(float(v)):
				_volume[b] = clampf(float(v), 0.0, 1.0)
	for b: String in _volume:
		_apply(b)

func _apply(bus: String) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index == -1:
		return
	var v := volume(bus)
	AudioServer.set_bus_mute(index, v <= 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(v, 0.0001)))

# --- regions --------------------------------------------------------------------------------------------

## The region key for a reported scene. place: the world's place_at() for the map; at: the position in world
## units (beyond the range, north is the moss forest and south the mist marsh, as the map's place line says).
static func region_for(scene_name: String, place: Dictionary, at := Vector2.ZERO) -> String:
	if scene_name.begins_with("Expedition/"):
		return {"forest": "moss", "swamp": "mist", "crystal": "starlight", "village": "underground", "temple": "temple"}.get(scene_name.trim_prefix("Expedition/"), "underground")
	if scene_name.to_lower().contains("house"):
		return "house"
	match str(place.get("region", "")):
		"frontier":
			var zone := str(place.get("zone", ""))
			return zone if REGIONS.has(zone) else "meadow"
		"tunnel":
			return "tunnel"
		"beyond":
			if at.y < 0.0:
				return "moss"
			if at.y > 2.0:
				return "mist"
			return "canyon"
	return "village"

## Called with every position report; changes music and ambience only when the region changes.
func enter(region: String) -> void:
	if region == _region or not REGIONS.has(region):
		return
	_region = region
	var pair: Array = REGIONS[region]
	if preload("res://scripts/lab/gfx_lab.gd").astra():
		var variants := {"canyon": "rail", "underground": "cistern", "village": "yard"}
		pair = [pair[0], variants.get(region, pair[1])]
	history.append([region, pair[0], pair[1]])
	_crossfade(_music, _stream("music", str(pair[0])))
	_crossfade(_ambient, _stream("ambient", str(pair[1])))

func region() -> String:
	return _region

func _crossfade(pair: Array[AudioStreamPlayer], stream: AudioStream) -> void:
	var old := pair[0]
	var fresh := pair[1]
	pair.reverse()
	fresh.stream = stream
	fresh.volume_db = -40.0
	if is_inside_tree() and stream != null:
		fresh.play()
	var t := create_tween().set_parallel(true)
	t.tween_property(fresh, "volume_db", 0.0, FADE)
	t.tween_property(old, "volume_db", -60.0, FADE)
	t.chain().tween_callback(old.stop)

# --- effects --------------------------------------------------------------------------------------------

## Short effects: click, mine, craft, coin, learn, talk.
func play_sfx(kind: String) -> void:
	var stream := _stream("sfx", kind)
	if stream == null or _sfx == null:
		return
	_sfx.stream = stream
	_sfx.volume_db = 0.0
	_sfx.play()

# --- synthesis ------------------------------------------------------------------------------------------

func _stream(group: String, name: String) -> AudioStream:
	var key := group + ":" + name
	if _cache.has(key):
		return _cache[key]
	var file := "res://audio/%s/%s.ogg" % [group, name]
	var stream: AudioStream = load(file) if ResourceLoader.exists(file) else null
	if stream == null:
		match group:
			"music": stream = music_wave(name)
			"ambient": stream = ambient_wave(name)
			"sfx": stream = sfx_wave(name)
	_cache[key] = stream
	return stream

static func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 26000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = samples.size()
	return w

static func _tone(kind: String, phase: float) -> float:
	match kind:
		"square": return 0.55 * signf(sin(phase)) * 0.5 + 0.5 * sin(phase)
		"bell": return sin(phase) + 0.35 * sin(phase * 2.76)
	return sin(phase) + 0.2 * sin(phase * 2.0)

## One loop of the theme's pattern (two bars): a melody over a soft drone of the root.
static func music_wave(theme: String) -> AudioStreamWAV:
	var t: Array = THEMES.get(theme, THEMES.meadow)
	var root: float = t[0]
	var steps: Array = t[1]
	var beat := 60.0 / float(t[2])
	var pattern: Array = t[3]
	var count := int(beat * pattern.size() * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	var note_len := int(beat * RATE)
	for i in count:
		var time := float(i) / RATE
		var n := mini(i / note_len, pattern.size() - 1)
		var within := float(i % note_len) / note_len
		var v := 0.12 * sin(TAU * root * 0.5 * time)
		var step := int(pattern[n])
		if step >= 0:
			var freq := root * pow(2.0, float(steps[step % steps.size()]) / 12.0)
			var env := minf(1.0, within * 20.0) * exp(-3.0 * within)
			v += 0.22 * env * _tone(str(t[4]), TAU * freq * time)
		out[i] = v
	return _wav(out, true)

## Four seconds of ambience made from filtered noise and a few tones.
static func ambient_wave(kind: String) -> AudioStreamWAV:
	var count := 4 * RATE
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	var low := 0.0
	var smooth: float = {"wind": 0.01, "water": 0.06, "drip": 0.02, "rumble": 0.004, "fire": 0.2, "leaves": 0.12, "hum": 0.002, "chime": 0.01, "birds": 0.03}.get(kind, 0.02)
	for i in count:
		var time := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		low += (noise - low) * smooth
		var v := 0.0
		match kind:
			"rail":
				var hit := fmod(time, 2.0)
				v = low * 0.8 + 0.11 * exp(-5.0 * hit) * (sin(TAU * 423.0 * hit) + 0.4 * sin(TAU * 854.0 * hit))
			"cistern":
				var drop := fmod(time, 2.0)
				v = low * 0.35 + 0.09 * exp(-2.8 * drop) * (sin(TAU * 311.0 * drop) + sin(TAU * 465.0 * drop))
			"yard":
				v = low * 0.32
				for strike in [0.4, 0.78, 2.6]:
					var age := time - float(strike)
					if age >= 0.0:
						v += 0.105 * sin(TAU * 593.0 * age) * exp(-13.0 * age)
			"wind": v = low * (0.5 + 0.5 * sin(TAU * 0.25 * time)) * 1.6
			"water": v = low * 0.9
			"drip": v = low * 0.3 + (0.3 * sin(TAU * 1200.0 * time) * exp(-40.0 * fmod(time, 1.3)) if fmod(time, 1.3) < 0.15 else 0.0)
			"rumble": v = low * 3.0
			"fire": v = low * 0.25 * (1.0 if rng.randf() > 0.002 else 4.0)
			"leaves": v = low * 0.35 * (0.6 + 0.4 * sin(TAU * 0.5 * time))
			"hum": v = 0.12 * sin(TAU * 55.0 * time) + low * 2.0
			"chime": v = low * 0.4 + 0.12 * sin(TAU * 1568.0 * time) * exp(-3.0 * fmod(time, 2.0))
			_: v = low * 0.3 + (0.1 * sin(TAU * (2400.0 + 300.0 * sin(TAU * 9.0 * time)) * time) if fmod(time, 2.0) < 0.25 else 0.0)
		out[i] = v * 0.5
	return _wav(out, true)

static func sfx_wave(kind: String) -> AudioStreamWAV:
	var spec: Array = {"click": [880.0, 0.05, 0.0], "mine": [180.0, 0.12, 1.0], "craft": [523.0, 0.25, 0.3],
		"coin": [1318.0, 0.18, 0.0], "learn": [659.0, 0.45, 0.0], "talk": [440.0, 0.08, 0.0]}.get(kind, [])
	if spec.is_empty():
		return null
	var count := int(float(spec[1]) * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	for i in count:
		var time := float(i) / RATE
		var env := exp(-6.0 * time / float(spec[1]))
		var freq: float = spec[0] * (1.5 if kind == "learn" and time > float(spec[1]) / 2.0 else 1.0)
		out[i] = env * (0.5 * sin(TAU * freq * time) + float(spec[2]) * 0.4 * rng.randf_range(-1.0, 1.0))
	return _wav(out, false)
