extends FloweryLyrics
# Phase 2 words and timings. All the display code (syllable highlight, chorus ghosts, glow, looping)
# comes from FloweryLyrics, the same as phase 1; only where the words come from is different:
# they are read from a text file, so nothing has to be typed into this script.
#
# 1. Save the lyrics as a text file in the project, e.g. res://phase2_lyrics.txt, one line per line shown.
#    You can paste them as they are: [Verse]/[Chorus] titles, links and the "You might also like" block are handled.
#    [Chorus] sections get the ghost pulse and glow. "Ba-ee-ya-ee" style hyphens are kept as the syllable splits.
# 2. Times: put [mm:ss.xx] at the start of each line, or run lyric_tap_timer.gd to tap them in and
#    write a timed copy of the file. Lines without a time follow each other every untimed_line_spacing seconds.
# No text on screen? Leave `label` empty (or lyrics_file empty): the node then only plays and loops the music.
# 3. Syllables are split automatically (a close guess). For exact control, add "-" inside a word in the file.

@export_group("Song")
@export var song: AudioStream # drop the song (the mp3) here: it is put into the music player at the start, so the scene this node comes from doesn't need duplicating. Empty = whatever the player already has
@export var song_volume_db: float = 0.0 # volume of the song (only used when "song" is set; 0 = as loud as the file, -6 is about half)

@export_group("Lyrics text")
@export_file("*.txt") var lyrics_file: String = "res://phase2_lyrics.txt"
@export var untimed_line_spacing: float = 3.0 # lines without a time follow the previous one by this much
@export var instrumental_clear_after: float = 4.0 # an [Instrumental ...] title clears the screen this long after the line before it
@export var end_clear_delay: float = 4.0 # the screen clears this long after the last line
@export var chorus_effects: bool = true # ghost pulse and glow on [Chorus] sections

# The text of each entry in LINES before syllables were split (lyric_tap_timer.gd and debugging use it)
var raw_lines: Array = []


func _init() -> void:
	second_half_offset = 0.0 # 0 = the note list is not repeated
	CHORUS_RANGES = []
	LINES = [[0.0, ""]]
	_note_time_a = [] # empty = each line's syllables are spread evenly across it


func _ready() -> void:
	_apply_song()
	_load_lyrics_file()
	super._ready()


# Puts "song" into the music player. The player can be a child of this node: it is found even if "Music" is empty.
func _apply_song() -> void:
	if music == null:
		var players := find_children("*", "AudioStreamPlayer", true, false)
		players.append_array(find_children("*", "AudioStreamPlayer2D", true, false))
		if not players.is_empty():
			music = players[0]
	if music == null or song == null:
		return
	music.set("stream", song)
	music.set("volume_db", song_volume_db)
	if music is AudioStreamPlayer2D:
		music.attenuation = 0.0   # same loudness wherever the camera is
		music.max_distance = 100000.0
		music.panning_strength = 0.0
	set("_music_base_db", song_volume_db) # the newer flowery_lyrics.gd keeps this volume every time the song starts or loops


# Same as the base, then makes sure the song's volume is the one set above (an older flowery_lyrics.gd resets it to 0)
func start(from_time: float = 0.0) -> void:
	super.start(from_time)
	if music and song:
		music.set("volume_db", song_volume_db)


func _load_lyrics_file() -> void:
	if label == null or lyrics_file.is_empty():
		return # no text display: this node only plays (and loops) the music
	if not FileAccess.file_exists(lyrics_file):
		push_warning("FloweryLyrics P2: lyrics file not found: %s" % lyrics_file)
		return
	var built := _lt_build(FileAccess.get_file_as_string(lyrics_file),
			untimed_line_spacing, instrumental_clear_after, end_clear_delay, chorus_effects)
	if built.lines.size() <= 1:
		push_warning("FloweryLyrics P2: no lyric lines in %s" % lyrics_file)
		return
	LINES = built.lines
	raw_lines = built.raw
	CHORUS_RANGES = built.chorus


# ------------------------------------------------------- reading the lyrics file
# (kept in this script so it needs no other file; lyrics_text.gd holds the same code for the editor tools)

const VOWELS := "aeiouyAEIOUY"

# Reads the text into a list of entries {type, text, t}
#   "lyric"  - a line to sing ("t" = its time if it starts with [mm:ss.xx], else -1)
#   "clear"  - a timestamp with no text: clears the screen at that time
#   "header" - a section title such as [Chorus]
#   "blank"  - an empty line
# Links like [text](url) are reduced to their text, and everything after a "You might also like"
# line is skipped until the next section title.
static func _lt_parse(text: String) -> Array:
	var link := RegEx.new()
	link.compile("\\[([^\\]]*)\\]\\([^)]*\\)")
	var stamp := RegEx.new()
	stamp.compile("^\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]\\s*(.*)$")

	var out: Array = []
	var skipping := false
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		var is_plain_header := line.begins_with("[") and line.ends_with("]") and not line.contains("](") and stamp.search(line) == null
		if skipping:
			if not is_plain_header:
				continue
			skipping = false
		if line.to_lower().begins_with("you might also like"):
			skipping = true
			continue

		line = link.sub(line, "$1", true).strip_edges()
		# Look-alike Cyrillic letters sometimes sneak in when copying text
		line = line.replace(char(0x0435), "e").replace(char(0x043E), "o").replace(char(0x0430), "a")

		if line.is_empty():
			out.append({"type": "blank", "text": "", "t": -1.0})
			continue
		var m := stamp.search(line)
		if m:
			var body := m.get_string(3).strip_edges()
			var t := float(m.get_string(1)) * 60.0 + float(m.get_string(2))
			out.append({"type": "lyric" if body != "" else "clear", "text": body, "t": t})
			continue
		if is_plain_header:
			out.append({"type": "header", "text": line, "t": -1.0})
			continue
		out.append({"type": "lyric", "text": line, "t": -1.0})
	return out


# Builds {lines, raw, chorus}: LINES as FloweryLyrics wants them (syllables split with "-"),
# the same lines without the splits, and the chorus time ranges.
static func _lt_build(text: String, untimed_spacing: float = 3.0, instrumental_clear_after: float = 4.0,
		end_clear_delay: float = 4.0, chorus_effects: bool = true) -> Dictionary:
	var entries: Array = []
	var in_chorus := false
	for item in _lt_parse(text):
		match item.type:
			"header":
				var h: String = String(item.text).to_lower()
				in_chorus = h.begins_with("[chorus")
				if h.contains("instrumental"):
					entries.append({"t": -1.0, "text": "", "chorus": false, "clear": true, "auto": true})
			"clear":
				entries.append({"t": item.t, "text": "", "chorus": false, "clear": true, "auto": false})
			"lyric":
				entries.append({"t": item.t, "text": item.text, "chorus": in_chorus, "clear": false, "auto": float(item.t) < 0.0})
	if entries.is_empty():
		return {"lines": [[0.0, ""]], "raw": [""], "chorus": []}

	# Untimed entries follow the one before them
	var last_t := 1.0 - untimed_spacing
	for e in entries:
		if float(e.t) < 0.0:
			e.t = last_t + (instrumental_clear_after if e.clear else untimed_spacing)
		last_t = float(e.t)
	# An automatic clear must come before the next timed line
	for i in entries.size():
		var e: Dictionary = entries[i]
		if not (e.clear and e.auto):
			continue
		for j in range(i + 1, entries.size()):
			if not entries[j].auto:
				e.t = minf(float(e.t), float(entries[j].t) - 0.2)
				break
	# Times must keep increasing
	for i in range(1, entries.size()):
		if float(entries[i].t) <= float(entries[i - 1].t):
			entries[i].t = float(entries[i - 1].t) + 0.05

	var lines: Array = [[0.0, ""]]
	var raw: Array = [""]
	var ranges: Array = []
	var chorus_start := -1.0
	for e in entries:
		lines.append([float(e.t), _hyphenate_line(String(e.text))])
		raw.append(String(e.text))
		if e.chorus and chorus_start < 0.0:
			chorus_start = float(e.t)
		elif not e.chorus and chorus_start >= 0.0:
			ranges.append([chorus_start, float(e.t)])
			chorus_start = -1.0
	var end_t := float(entries.back().t) + end_clear_delay
	lines.append([end_t, ""])
	raw.append("")
	if chorus_start >= 0.0:
		ranges.append([chorus_start, end_t])
	return {"lines": lines, "raw": raw, "chorus": ranges if chorus_effects else []}


# ---------------------------------------------------------------- syllables

static func _hyphenate_line(text: String) -> String:
	var out := PackedStringArray()
	for w in text.split(" ", false):
		out.append(_hyphenate(w))
	return " ".join(out)


static func _is_vowel(c: String) -> bool:
	return c != "" and VOWELS.contains(c)


# A close guess at where a word splits into syllables. Words that already contain "-" are left as they are.
static func _hyphenate(word: String) -> String:
	if word.contains("-") or word.length() < 4:
		return word

	var groups: Array = [] # runs of vowels: [first index, last index]
	var i := 0
	while i < word.length():
		if _is_vowel(word[i]):
			var j := i
			while j + 1 < word.length() and _is_vowel(word[j + 1]):
				j += 1
			groups.append([i, j])
			i = j + 1
		else:
			i += 1
	if groups.size() < 2:
		return word

	# Index of the last letter (the word may end in punctuation)
	var core_end := word.length() - 1
	while core_end > 0 and word[core_end].to_lower() == word[core_end].to_upper():
		core_end -= 1
	# A silent final "e" (make, arrive) is not its own syllable, but "-le" (little) is
	var lg: Array = groups[groups.size() - 1]
	if lg[0] == lg[1] and lg[1] == core_end and word[lg[0]].to_lower() == "e" and lg[0] > 0:
		var prev := word[lg[0] - 1].to_lower()
		if not _is_vowel(prev) and prev != "l":
			groups.pop_back()

	var breaks: Array[int] = []
	for g in groups.size() - 1:
		var a: int = groups[g][1]
		var b: int = groups[g + 1][0]
		var consonants := b - a - 1
		breaks.append(a + 1 if consonants <= 1 else a + 2)

	var result := ""
	var last := 0
	for pos in breaks:
		if pos > last and pos < word.length():
			result += word.substr(last, pos - last) + "-"
			last = pos
	return result + word.substr(last)
