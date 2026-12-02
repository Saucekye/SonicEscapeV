extends Node
# Proximity voice chat for online games

const RATE := 8000               # samples per second sent
const PACKET := 800              # samples per packet
const MIC_BUS := "VoiceIn"

var _mic: AudioStreamPlayer
var _capture: AudioEffectCapture
var _step := 1.0                 # mix-rate samples per sent sample
var _acc := 0.0
var _sum := 0.0
var _n := 0
var _out := PackedFloat32Array()
var _hold := 0.0                 # open mic keeps sending a moment after you stop talking
var _speakers := {}              # peer id -> {"player"
var talking := false             # sending right now
var _fed := false                # tests feed samples in place of the mic
var _metering := false           # the Mic & Speakers screen is open
var _level := 0.0                # how loud the mic is right now
var _heard := {}                 # peer id -> when their voice last came in

const SPEAKING_FOR := 350        # msec a mic stays up after their last bit of voice

# What everyone's said lately, a few lines each, for the Mimic to say back
var clips := {}                  # peer id -> Array of PackedFloat32Array
var _taking := {}                # peer id -> [PackedFloat32Array so far, msec of the last bit]
const CLIP_GAP := 500            # msec of quiet ends a line
const CLIP_MIN := 0.6            # seconds: shorter than this isn't worth saying back
const CLIP_MAX := 4.0            # seconds: longer lines are cut to this
const CLIPS_EACH := 8            # lines kept per person
const MIC_ART := [
	"..###..",
	".#####.",
	".#####.",
	".#####.",
	".#####.",
	"#.###.#",
	"#.....#",
	".#...#.",
	"..###..",
	"...#...",
	".#####.",
]
static var _mic_texture: Texture2D


func _ready() -> void:
	if not InputMap.has_action("voice_talk"):
		InputMap.add_action("voice_talk")
		var key := InputEventKey.new()
		key.physical_keycode = KEY_V
		InputMap.action_add_event("voice_talk", key)
	_step = AudioServer.get_mix_rate() / float(RATE)


func _active() -> bool:
	return (Net.online or Net.room_code != "") and Test.voice_mode != 0   # in the game, or together in a room in the lobby


# The mic only runs while voice chat is on and we're in an online game
func _start_mic() -> void:
	if _mic:
		return
	if OS.get_name() == "Android":
		OS.request_permission("android.permission.RECORD_AUDIO")   # phones ask before the mic can be used
	var bus := AudioServer.get_bus_index(MIC_BUS)
	if bus == -1:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, MIC_BUS)
		AudioServer.set_bus_mute(bus, true)   # don't hear yourself
		AudioServer.add_bus_effect(bus, AudioEffectCapture.new())
	_capture = AudioServer.get_bus_effect(bus, 0)
	_mic = AudioStreamPlayer.new()
	_mic.stream = AudioStreamMicrophone.new()
	_mic.bus = MIC_BUS
	add_child(_mic)
	_mic.play()


func _stop_mic() -> void:
	if _mic:
		_mic.queue_free()
		_mic = null
	_out.clear()
	talking = false


# Is this player talking right now?
func is_speaking(id: int) -> bool:
	if id == Net.my_id:
		return talking and _active()
	return _heard.has(id) and Time.get_ticks_msec() - int(_heard[id]) < SPEAKING_FOR


# The little mic shown over a talking player's head
static func mic_texture() -> Texture2D:
	if _mic_texture == null:
		var img := Image.create(MIC_ART[0].length() + 2, MIC_ART.size() + 2, false, Image.FORMAT_RGBA8)
		for y in MIC_ART.size():
			for x in MIC_ART[y].length():
				if MIC_ART[y][x] == "#":

					for dy in range(-1, 2):
						for dx in range(-1, 2):
							if img.get_pixel(x + 1 + dx, y + 1 + dy).a == 0.0:
								img.set_pixel(x + 1 + dx, y + 1 + dy, Color.BLACK)
		for y in MIC_ART.size():
			for x in MIC_ART[y].length():
				if MIC_ART[y][x] == "#":
					img.set_pixel(x + 1, y + 1, Color.WHITE)
		_mic_texture = ImageTexture.create_from_image(img)
	return _mic_texture


# The Mic & Speakers screen's meter
func start_meter() -> void:
	_metering = true
	_start_mic()


func stop_meter() -> void:
	_metering = false


func mic_level() -> float:
	return _level


func _process(delta: float) -> void:
	if _metering and not _active():
		_start_mic()
		if _capture:
			var got := _capture.get_frames_available()
			if got > 0:
				_measure(_capture.get_buffer(got))
		return
	if not _active():
		if _mic:
			_stop_mic()
		if not _speakers.is_empty() and not Net.online and Net.room_code == "":
			for id in _speakers.keys():
				_speakers[id].player.queue_free()
			_speakers.clear()
		_update_volumes()
		return
	if not _fed:
		_start_mic()
		if _capture:
			var frames := _capture.get_frames_available()
			if frames > 0:
				_take(_capture.get_buffer(frames))
	_update_volumes()


# How loud this bit of mic sound is, for the meter
func _measure(buf: PackedVector2Array) -> void:
	var loud := 0.0
	for f in buf:
		loud += f.x * f.x
	_level = lerpf(_level, sqrt(loud / maxf(buf.size(), 1.0)), 0.5)


# Mix-rate stereo in, 8 kHz mono out, a packet at a time
func _take(buf: PackedVector2Array) -> void:
	_measure(buf)
	for f in buf:
		_sum += (f.x + f.y) * 0.5 * Test.mic_volume
		_n += 1
		_acc += 1.0
		if _acc >= _step:
			_acc -= _step
			_out.append(_sum / _n)
			_sum = 0.0
			_n = 0
			if _out.size() >= PACKET:
				_packet(_out)
				_out = PackedFloat32Array()


# Tests: feed mono samples already at 8 kHz
func feed(samples: PackedFloat32Array) -> void:
	_fed = true
	for s in samples:
		_out.append(s)
		if _out.size() >= PACKET:
			_packet(_out)
			_out = PackedFloat32Array()


func _packet(samples: PackedFloat32Array) -> void:
	var loud := 0.0
	for s in samples:
		loud += s * s
	loud = sqrt(loud / samples.size())
	var send := false
	if Test.voice_mode == 2:
		send = Input.is_action_pressed("voice_talk")
	elif Test.voice_mode == 1:
		if loud > 0.012:
			_hold = 0.6
		send = _hold > 0.0
		_hold -= float(samples.size()) / RATE
	talking = send
	if not send:
		return
	_keep(Net.my_id, samples)   # yours too: a Mimic copying you says your lines
	var bytes := PackedByteArray()
	bytes.resize(samples.size())
	for i in samples.size():
		bytes[i] = _mulaw(samples[i])
	Net.send({"t": "vc", "d": Marshalls.raw_to_base64(bytes)})


func receive(m: Dictionary) -> void:
	if not _active():
		return
	var id := int(m.get("from", 0))
	if id == 0 or id == Net.my_id:
		return
	if not _speakers.has(id):
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = RATE
		gen.buffer_length = 0.6
		var pl := AudioStreamPlayer.new()
		pl.stream = gen
		add_child(pl)
		pl.play()
		_speakers[id] = {"player": pl, "playback": pl.get_stream_playback()}
	_heard[id] = Time.get_ticks_msec()
	var sp: Dictionary = _speakers[id]
	var bytes := Marshalls.base64_to_raw(str(m.get("d", "")))
	var pb: AudioStreamGeneratorPlayback = sp.playback
	if pb.get_frames_available() < bytes.size():
		return
	var got := PackedFloat32Array()
	got.resize(bytes.size())
	for i in bytes.size():
		var s := _unmulaw(bytes[i])
		got[i] = s
		pb.push_frame(Vector2(s, s))
	_keep(id, got)


# Keep someone's voice, a line at a time
func _keep(id: int, samples: PackedFloat32Array) -> void:
	var now := Time.get_ticks_msec()
	var t: Array = _taking.get(id, [PackedFloat32Array(), 0])
	if now - int(t[1]) > CLIP_GAP:
		_close_line(id, t[0])
		t[0] = PackedFloat32Array()
	if t[0].size() < int(CLIP_MAX * RATE):
		t[0].append_array(samples)
	t[1] = now
	_taking[id] = t


func _close_line(id: int, line: PackedFloat32Array) -> void:
	if line.size() < int(CLIP_MIN * RATE):
		return
	if not clips.has(id):
		clips[id] = []
	clips[id].append(line.slice(0, int(CLIP_MAX * RATE)))
	if clips[id].size() > CLIPS_EACH:
		clips[id].pop_front()


# A line someone said lately
func line_from(id: int) -> PackedFloat32Array:
	for who in _taking.keys():
		if Time.get_ticks_msec() - int(_taking[who][1]) > CLIP_GAP:
			_close_line(who, _taking[who][0])
			_taking.erase(who)
	var pool: Array = clips.get(id, [])
	if pool.is_empty():
		for who in clips:
			pool += clips[who]
	if pool.is_empty():
		return PackedFloat32Array()
	return pool[randi() % pool.size()]


# How loud each player is
func _update_volumes() -> void:
	var scene := get_tree().current_scene
	for id in _speakers:
		var v := 1.0
		if scene and scene.has_method("voice_volume"):
			v = scene.voice_volume(id)
		elif Net.has_method("voice_volume"):
			v = Net.voice_volume(id)
		var pl: AudioStreamPlayer = _speakers[id].player
		pl.volume_db = linear_to_db(maxf(v * Test.voices_volume, 0.0001)) + 6.0


static func _mulaw(x: float) -> int:
	x = clampf(x, -1.0, 1.0)
	var y := signf(x) * log(1.0 + 255.0 * absf(x)) / log(256.0)
	return clampi(int(round((y + 1.0) * 127.5)), 0, 255)


static func _unmulaw(b: int) -> float:
	var y := b / 127.5 - 1.0
	return signf(y) * (pow(256.0, absf(y)) - 1.0) / 255.0
