class_name FloweryLyrics
extends Node2D

# Works with AudioStreamPlayer or AudioStreamPlayer2D
@export var music: Node
@export var music_bus: StringName = &"Music"
@export var label: RichTextLabel
@export var guide: ColorRect # optional editor-only guide, hidden when the game runs
@export var sung_color: Color = Color.YELLOW
@export var highlight_syllables: bool = true
@export var font_size: int = 28
@export var lyric_offset: float = 0.0 # seconds; raise if text feels late, lower if early

@export_group("Looping")
@export var loop_when_finished: bool = true # the song restarts if it reaches its end while the fight is still going (e.g. the player paused and waited)
@export var loop_start: float = 0.0 # seconds into the song where it restarts

@export_group("Auto timing")
# Only used when _note_time_a is empty: each line's syllables are spread evenly from its start time.
@export var auto_fill_fraction: float = 0.85 # how much of the time until the next line the syllables fill
@export var auto_max_line_time: float = 6.0 # a line never counts as longer than this

@export_group("Chorus ghost pulse")
@export var ghost_alpha: float = 0.45          # starting opacity of each ghost
@export var ghost_duration: float = 0.6        # seconds for a ghost to grow and fade out
@export var ghost_grow_x: float = 0.25         # extra horizontal scale at the end (0.25 = 125%)
@export var ghost_grow_y: float = 0.0          # extra vertical scale (0 = ghosts stay exactly on the lyric line)
@export var pulse_interval: float = 0.3        # seconds between ghosts
@export var pulse_on_syllable: bool = true     # also spawn a ghost whenever a new syllable is sung
@export var max_ghosts: int = 12

@export_group("Lyric glow")
@export var glow_color: Color = Color(1.0, 0.95, 0.6)  # halo color behind the lyrics
@export var glow_size: int = 14                        # halo thickness in px
@export var glow_alpha: float = 0.6                    # halo opacity
@export var glow_pulse_speed: float = 6.0              # how fast the halo breathes (0 = steady)
@export var glow_in_chorus_only: bool = true           # false = glow on every lyric line

# Chorus time ranges: first "Flower Man, Flower Man" up to "Flowers", in both halves
var CHORUS_RANGES := [[47.25, 72.0], [167.25, 192.0]]

# [start_time, text]. "-" splits syllables. Times are the GML values (the -0.02 is applied in _process).
var LINES := [
	[0.0, ""],
	[24.0, "Ten feet twen-ty the Flow-er Man"],
	[27.38, "Is wai-ting for the touch of his hand"],
	[30.75, "Straight-en-ing pe-tals out with-out a plan"],
	[33.75, "Like the eve-ry dai-ly"],
	[36.0, "Wish that both-ers the Flow-er Man"],
	[39.38, "Could I do some-thing to make him laugh"],
	[42.75, "In-side my lit-tle cham-ber made of glass"],
	[45.75, "So he lived the"],
	[47.25, "Flow-er Man, Flow-er Man"],
	[50.25, "With his heart in the sand"],
	[53.06, "So he stands"],
	[55.12, "To watch the whole wide world"],
	[57.94, "From a can"],
	[59.25, "Way up high in the sky"],
	[62.25, "With the sun in his eyes"],
	[65.06, "Ain't it nice"],
	[67.12, "The life for-ev-er for"],
	[70.5, "Flow-ers"],
	[72.0, ""],
	[144.0, "Ten feet twen-ty the Flow-er Man"],
	[147.38, "Is wait-ing for the touch of his hand"],
	[150.75, "Fall-en to pie-ces still with-out a plan"],
	[153.75, "Yet the eve-ry dai-ly"],
	[156.0, "Hope that pow-ered the Flow-er Man"],
	[159.38, "Would nev-er cow-er off of its path"],
	[162.75, "Even if bro-ken I am more than glass"],
	[165.75, "So he lived the"],
	[167.25, "Flow-er Man, Flow-er Man"],
	[170.25, "With his heart in the sand"],
	[173.06, "So he stands"],
	[175.12, "To watch the whole wide world"],
	[177.94, "From a can"],
	[179.25, "Way up high in the sky"],
	[182.25, "With the sun in your eyes"],
	[185.06, "Ain't it nice"],
	[187.12, "The life for-ev-er for"],
	[190.5, "Flow-ers"],
	[192.0, ""],
]

# One entry per syllable for the first half of the song.
# The second half is the same pattern shifted by +120 s (built in _ready).
var _note_time_a: Array = [24, 24.38, 24.75, 25.03, 25.31, 25.5, 25.88, 26.25, 27.38, 27.75, 28.12, 28.5, 28.78, 29.06, 29.44, 29.62, 30, 30.75, 31.03, 31.31, 31.5, 31.78, 32.06, 32.44, 32.62, 32.81, 33, 33.75, 34.12, 34.5, 34.88, 35.25, 35.62, 36, 36.38, 36.75, 37.03, 37.31, 37.5, 37.88, 38.25, 39.38, 39.75, 40.12, 40.5, 40.78, 41.06, 41.44, 41.62, 42, 42.75, 43.03, 43.31, 43.5, 43.78, 44.06, 44.44, 44.62, 44.81, 45, 45.75, 46.12, 46.5, 46.88, 47.25, 47.62, 48, 48.75, 49.12, 49.5, 50.25, 50.53, 50.81, 51.75, 52.03, 52.31, 53.06, 53.62, 54, 55.12, 55.5, 55.88, 56.25, 56.62, 56.91, 57.94, 58.12, 58.31, 59.25, 59.62, 60, 60.75, 61.12, 61.5, 62.25, 62.53, 62.81, 63.75, 64.03, 64.31, 65.06, 65.62, 66, 67.12, 67.5, 67.88, 68.25, 68.62, 69, 70.5, 71.25]

var _note_time: Array = []

# The second half of the song repeats the note pattern this many seconds later (0 = no repeat)
var second_half_offset := 120.0

var _plain: Array[String] = []         # each line without hyphens
var _syl_ends: Array = []              # per line: char index where each syllable ends
var _line_first_note: Array[int] = []  # index in _note_time of each line's first syllable

var _line := -1
var _running := false # between start() and stop()
var _music_base_db := 0.0 # the music player's own Volume Db (from the Inspector), restored every time the song starts

# Glow layer (drawn behind the main label)
var _glow: RichTextLabel

# Ghost pulse state
var _ghost_pool: Array[RichTextLabel] = []   # free ghosts
var _ghosts: Array = []                      # active: {node: RichTextLabel, age: float}
var _pulse_timer := 0.0
var _last_sung := 0
var _last_sung_line := -1


func _ready() -> void:
	if music:
		music.set("bus", music_bus) # works with AudioStreamPlayer and AudioStreamPlayer2D
		if music is AudioStreamPlayer2D:
			# The song's for everyone, wherever the camera is: no fading with distance or panning
			music.attenuation = 0.0
			music.max_distance = 100000.0
			music.panning_strength = 0.0
		_music_base_db = float(music.get("volume_db")) # keep whatever volume is set on the player

	if music and music.has_signal("finished") and not music.is_connected("finished", _on_music_finished):
		music.connect("finished", _on_music_finished)

	if _note_time_a.is_empty():
		_note_time_a = _auto_note_times()

	# Build the full note list
	for t in _note_time_a:
		_note_time.append(float(t))
	if second_half_offset > 0.0:
		for t in _note_time_a:
			_note_time.append(float(t) + second_half_offset)

	_parse()

	if guide:
		guide.visible = false

	if label:
		# Make sure nothing inherited from the editor is rotating/squeezing it
		label.rotation = 0.0
		label.scale = Vector2.ONE
		label.set_anchors_preset(Control.PRESET_TOP_LEFT) # anchors back to 0,0 so only position/size matter

		label.bbcode_enabled = true
		label.scroll_active = false
		label.fit_content = true
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("normal_font_size", font_size)
		label.add_theme_constant_override("outline_size", 6)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.text = ""

		# Explicit full-width strip near the bottom of the screen
		var vp := get_viewport().get_visible_rect().size
		label.position = Vector2(0.0, vp.y - 120.0)
		label.size = Vector2(vp.x, 90.0)

		_make_glow()

	set_process(false)


# One time per syllable, spread evenly across each line (used when no note times are given)
func _auto_note_times() -> Array:
	var out: Array = []
	for i in LINES.size():
		var text: String = LINES[i][1]
		var n := 0
		for w in text.split(" ", false):
			n += w.split("-").size()
		if n == 0:
			continue
		var start: float = LINES[i][0]
		var next_start: float = LINES[i + 1][0] if i + 1 < LINES.size() else start + auto_max_line_time
		var span := minf(next_start - start, auto_max_line_time) * auto_fill_fraction
		for k in n:
			out.append(start + span * float(k) / float(n))
	return out


func _parse() -> void:
	var note_counter := 0
	for entry in LINES:
		var text: String = entry[1]
		var plain := ""
		var ends: Array[int] = []
		var words := text.split(" ", false)
		for w in words.size():
			if w > 0:
				plain += " "
			for syl in words[w].split("-"):
				plain += syl
				ends.append(plain.length())
		_plain.append(plain)
		_syl_ends.append(ends)
		_line_first_note.append(note_counter)
		note_counter += ends.size()

	if note_counter != _note_time.size():
		push_warning("FloweryLyrics: %d syllables but %d notes" % [note_counter, _note_time.size()])


func start(from_time: float = 0.0) -> void:
	_running = true
	_reset_display()
	music.volume_db = _music_base_db
	_apply_stream_loop()
	music.play(from_time)
	set_process(true)


func _reset_display() -> void:
	_line = -1
	_pulse_timer = 0.0
	_last_sung = 0
	_last_sung_line = -1
	_clear_ghosts()
	if _glow:
		_glow.visible = false
	if label:
		label.text = ""


# Lets the audio engine loop the song itself. That keeps working while the game is paused or the lyrics
# node isn't running; _on_music_finished below is only the fallback for streams that can't loop.
func _apply_stream_loop() -> void:
	if not loop_when_finished or music == null:
		return
	var st = music.get("stream")
	if st != null and "loop" in st:
		st.loop = true
		if "loop_offset" in st:
			st.loop_offset = loop_start


# The song reached its end while it should still be playing: start it over
func _on_music_finished() -> void:
	if not loop_when_finished or not _running:
		return
	_reset_display()
	music.volume_db = _music_base_db
	music.play(loop_start)
	set_process(true)


func stop(fade_time: float = 0.0) -> void:
	_running = false
	set_process(false)
	_clear_ghosts()
	if _glow:
		_glow.visible = false
	if label:
		label.text = ""
	if fade_time > 0.0:
		var tw := create_tween()
		tw.tween_property(music, "volume_db", -60.0, fade_time)
		tw.tween_callback(music.stop)
	else:
		music.stop()


# Song time, compensated for audio latency so the text matches what you hear.
func song_time() -> float:
	return music.get_playback_position() \
		+ AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency() \
		+ lyric_offset


func _is_chorus_line(line: int) -> bool:
	var s: float = LINES[line][0]
	for r in CHORUS_RANGES:
		if s >= r[0] - 0.01 and s < r[1]:
			return true
	return false


func _markup(plain: String, cut: int) -> String:
	return "[center][color=#%s]%s[/color]%s[/center]" % [
		sung_color.to_html(false), plain.substr(0, cut), plain.substr(cut)]


func _process(delta: float) -> void:
	_update_ghosts(delta)

	if not music.playing or label == null:
		return
	var t := song_time()

	# The song jumped back (it looped): step back to the right line
	while _line >= 0 and t < LINES[_line][0] - 0.02:
		_line -= 1
		_last_sung_line = -1

	# Advance the line
	while _line + 1 < LINES.size() and t >= LINES[_line + 1][0] - 0.02:
		_line += 1

	if _line < 0:
		return

	var plain: String = _plain[_line]
	var in_chorus := plain != "" and _is_chorus_line(_line)
	var glow_active := plain != "" and (in_chorus or not glow_in_chorus_only)

	if not highlight_syllables:
		var flat := "[center]%s[/center]" % plain
		label.text = flat
		_set_glow(flat, glow_active, t)
		_chorus_pulse(delta, flat, in_chorus, false)
		return

	# Advance the syllable highlight inside the current line
	var ends: Array = _syl_ends[_line]
	var first: int = _line_first_note[_line]
	var sung := 0
	while sung < ends.size() and first + sung < _note_time.size() and t >= _note_time[first + sung]:
		sung += 1

	var cut: int = ends[sung - 1] if sung > 0 else 0
	var text := _markup(plain, cut)
	label.text = text
	_set_glow(text, glow_active, t)

	# Detect a freshly sung syllable (only counts within the same line)
	var new_syllable := false
	if _last_sung_line == _line:
		new_syllable = sung > _last_sung
	_last_sung = sung
	_last_sung_line = _line

	_chorus_pulse(delta, text, in_chorus, new_syllable)


# ------------------------------------------------------------------ lyric glow

func _make_glow() -> void:
	_glow = label.duplicate() as RichTextLabel
	_glow.name = "LyricGlow"
	_glow.visible = false
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Additive blending so the halo brightens what's behind it
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = mat
	# Thick, soft-colored outline = the halo
	_glow.add_theme_color_override("font_outline_color", glow_color)
	_glow.add_theme_constant_override("outline_size", glow_size)
	var parent := label.get_parent()
	parent.add_child(_glow)
	parent.move_child(_glow, label.get_index())  # behind the main label


func _set_glow(text: String, active: bool, t: float) -> void:
	if _glow == null:
		return
	_glow.visible = active
	if not active:
		return
	_glow.text = text
	_glow.position = label.position
	_glow.modulate.a = glow_alpha * (0.75 + 0.25 * sin(t * glow_pulse_speed))


# ----------------------------------------------------------------- ghost pulse

func _chorus_pulse(delta: float, text: String, in_chorus: bool, new_syllable: bool) -> void:
	if not in_chorus:
		_pulse_timer = 0.0
		return

	_pulse_timer -= delta
	if _pulse_timer <= 0.0:
		_pulse_timer = pulse_interval
		_spawn_ghost(text)
	elif pulse_on_syllable and new_syllable:
		_spawn_ghost(text)


func _spawn_ghost(text: String) -> void:
	if _ghosts.size() >= max_ghosts:
		return

	var g: RichTextLabel
	if _ghost_pool.size() > 0:
		g = _ghost_pool.pop_back()
	else:
		g = label.duplicate() as RichTextLabel
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.get_parent().add_child(g)

	# Always draw on top of the main label
	var p := label.get_parent()
	p.move_child(g, p.get_child_count() - 1)

	g.text = text
	g.position = label.position
	g.size = label.size
	g.scale = Vector2.ONE
	_set_ghost_pivot(g)
	g.modulate = Color(1, 1, 1, ghost_alpha)
	g.visible = true
	_ghosts.append({"node": g, "age": 0.0})


# Pivot at the middle of the actual text line (not the middle of the label box),
# so scaling never moves the ghost up or down relative to the real lyrics.
func _set_ghost_pivot(g: RichTextLabel) -> void:
	g.pivot_offset = Vector2(label.size.x * 0.5, label.get_content_height() * 0.5)


func _update_ghosts(delta: float) -> void:
	var i := _ghosts.size() - 1
	while i >= 0:
		var gh: Dictionary = _ghosts[i]
		gh["age"] += delta
		var k: float = clampf(gh["age"] / maxf(ghost_duration, 0.001), 0.0, 1.0)
		var g: RichTextLabel = gh["node"]

		if k >= 1.0:
			g.visible = false
			_ghost_pool.append(g)
			_ghosts.remove_at(i)
		else:
			var e := 1.0 - pow(1.0 - k, 2.0)  # ease-out: fast at first, then settles
			# Keep locked to the main label's position (same y level) every frame
			g.position = label.position
			_set_ghost_pivot(g)
			g.scale = Vector2(1.0 + ghost_grow_x * e, 1.0 + ghost_grow_y * e)
			g.modulate.a = ghost_alpha * (1.0 - k)
		i -= 1


func _clear_ghosts() -> void:
	for gh in _ghosts:
		var g: RichTextLabel = gh["node"]
		g.visible = false
		_ghost_pool.append(g)
	_ghosts.clear()
