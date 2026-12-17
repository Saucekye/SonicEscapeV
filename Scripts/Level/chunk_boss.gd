extends Node2D

@export_group("Intro Cutscene")
@export var intro_cutscene: bool = false
@export var intro_dialogue: DialogueResource      # the .dialogue file
@export var intro_dialogue_title: String = "start"
# Key: the character's name as written in the file ("Flowery"), or name_expression ("Flowery_blush")
# Value: the sprite.
@export var portraits: Dictionary = {}
@export var portrait_height: float = 320.0
@export var idle_tint: Color = Color(0.45, 0.45, 0.45)   # whoever isn't speaking
@export var box_height: float = 220.0
@export var text_size: int = 32
@export var text_font: Font
@export var intro_music: AudioStream                       # background music slot (set Loop on the stream itself)
@export var music_volume_db: float = 0.0
@export var black_background: bool = true
@export var typewriter: bool = true                        # letters appear one by one
@export var chars_per_second: float = 40.0
# Characters listed here speak on the RIGHT. Everyone else speaks on the LEFT.
@export var boss_names: PackedStringArray = ["Flowery"]
@export var hide_inactive_portrait: bool = false           # false: the last speaker on the other side stays dimmed

@export_group("Dark Room Intro")
## Starts as a dark room with the boss hidden. When a player gets to the middle the intro cutscene
## (if any) plays, then the boss comes in with its intro and the dark fades away
@export var dark_room_intro: bool = false
## Where the middle is, between the Start (0) and End (1) markers
@export_range(0.0, 1.0) var dark_trigger_at: float = 0.5
@export var dark_fade_time: float = 1.5
@export var dark_z_index: int = -3   # above the background art, under the floor and everyone

var levelover = false

var _bosses: Array = []

var _cutscene_playing := false
var _frozen := {}          # player -> [was physics processing, was taking input]
var _paused_bosses := {}   # boss -> its process mode
var _held_fights: Array = []   # bosses that would have started by themselves
var _dark: ColorRect
var _dark_waiting := false
var _dark_x := 0.0
var _keep_held := false        # the dark room lets the bosses go, not the cutscene

func _ready() -> void:
	# DIsable ability to change music
	GlobalSignals.disable_music_player.emit(true)
	Test.music_locked = true   # also hides the pause menu's Song row and Teto
	add_to_group("boss_arena")   # Miku and the OCs only blink in here
	# Speedrun timer
	if Test.level % 20 != 0:
		for n in find_children("*", "", true, false):
			if "health" in n and "max_health" in n:
				_bosses.append(n)
	if dark_room_intro:
		_start_dark_room()
	elif intro_cutscene and intro_dialogue:
		_play_intro_cutscene()


func _exit_tree() -> void:
	Test.music_locked = false


func _process(_delta: float) -> void:
	if _dark_waiting and _someone_past(_dark_x):
		_dark_waiting = false
		_dark_go()
	if _cutscene_playing:
		_freeze_players()   # every frame: players can appear after this chunk does
	if _bosses.is_empty() or Test.floor_done:
		return
	for b in _bosses:
		if is_instance_valid(b) and float(b.health) > 0.0:
			return
	Test.floor_done = true


# ---------------- INTRO CUTSCENE ----------------
func _play_intro_cutscene() -> void:
	_cutscene_playing = true
	_hold_bosses()

	# Pause the level music while the cutscene has its own
	if intro_music and "stream_paused" in MusicManager:
		MusicManager.stream_paused = true

	var box := CutsceneBox.new()
	box.chunk = self
	add_child(box)
	await box.finished

	# So the press that closed the dialogue doesn't also make you jump
	await get_tree().create_timer(0.15).timeout
	_end_intro_cutscene()


func _freeze_players() -> void:
	for p in get_tree().get_nodes_in_group("all_characters"):
		if not _frozen.has(p):
			_frozen[p] = [p.is_physics_processing(), p.is_processing_input()]
		p.set_physics_process(false)
		p.set_process_input(false)


func _end_intro_cutscene() -> void:
	if intro_music and "stream_paused" in MusicManager:
		MusicManager.stream_paused = false
	_cutscene_playing = false
	for p in _frozen:
		if is_instance_valid(p):
			p.set_physics_process(_frozen[p][0])
			p.set_process_input(_frozen[p][1])
	_frozen.clear()
	if not _keep_held:
		_release_bosses()


func _hold_bosses() -> void:
	for n in find_children("*", "", true, false):
		if not ("health" in n and "max_health" in n) or _paused_bosses.has(n):
			continue
		_paused_bosses[n] = n.process_mode
		n.process_mode = Node.PROCESS_MODE_DISABLED
		# A boss that starts on its own is told it already has, and started for real afterwards
		if n.has_method("begin_fight") and n.get("auto_start") == true:
			n.set("_fight_requested", true)
			_held_fights.append(n)


func _release_bosses() -> void:
	for b in _paused_bosses:
		if is_instance_valid(b):
			b.process_mode = _paused_bosses[b]
	_paused_bosses.clear()
	for b in _held_fights:
		if is_instance_valid(b):
			b.set("_fight_requested", false)
			b.begin_fight()
	_held_fights.clear()


# ---------------- DARK ROOM INTRO ----------------
func _start_dark_room() -> void:
	_hold_bosses()
	for b in _paused_bosses:
		if b is CanvasItem:
			b.visible = false
	var a: Node2D = get_node_or_null("Start")
	var b2: Node2D = get_node_or_null("End")
	_dark_x = lerpf(a.global_position.x, b2.global_position.x, dark_trigger_at) if a and b2 else global_position.x
	_dark = ColorRect.new()
	_dark.color = Color.BLACK
	_dark.z_index = dark_z_index
	_dark.z_as_relative = false
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark.position = Vector2(-20000, -20000)
	_dark.size = Vector2(40000, 40000)
	add_child(_dark)
	_dark_waiting = true


func _someone_past(x: float) -> bool:
	for p in get_tree().get_nodes_in_group("all_characters"):
		if p is Node2D and p.is_inside_tree() and p.global_position.x >= x:
			return true
	if Net.online:   # online: whoever gets there first starts it for everyone they can see
		for p in get_tree().current_scene.find_children("OnlinePlayer*", "", true, false):
			if p is Node2D and p.visible and p.global_position.x >= x:
				return true
	return false


func _dark_go() -> void:
	if intro_cutscene and intro_dialogue:
		_keep_held = true
		await _play_intro_cutscene()
		_keep_held = false
		if not is_inside_tree():
			return
	# The boss comes in with its intro while the room lights up
	for b in _paused_bosses:
		if b is CanvasItem and is_instance_valid(b):
			b.visible = true
			b.modulate.a = 0.0
			b.create_tween().tween_property(b, "modulate:a", 1.0, minf(dark_fade_time, 0.6))
	_release_bosses()
	if _dark:
		var tw := _dark.create_tween()
		tw.tween_property(_dark, "color:a", 0.0, dark_fade_time)
		tw.tween_callback(_dark.queue_free)


var _perk_given := false

func _on_node_2d_end() -> void:
	# Beat it: a random perk (once, and not for the last boss, the run's over)
	if not _perk_given and Test.level != 20:
		_perk_given = true
		preload("res://Scripts/Level/boss_perk.gd").give(get_tree())
	Test.floor_done = true   # stops the boss timer
	if Net.online and not Net.is_host:
		Net.show_waiting()   # online: the host's fight decides when the floor ends
		return
	if Test.level != 20: 
		if Test.level != 16:
			Test.end = true
			# Reenable ability to choose music
			GlobalSignals.disable_music_player.emit(false)
			Test.music_locked = false
			GlobalSignals.disable_boss_ui.emit(true)
			if levelover == false:
				Test.level += 1
				levelover = true
				if Test.level % 4 == 0:
					var tween = create_tween()
					# Fade out the screen
					# FIXED: Check if AudioStreamPlayer2D exists before trying to fade it
					tween.parallel().tween_property(MusicManager, "volume_db", -80.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
					await tween.finished
					MusicManager.stop()
					Test.musicplaying = false
		else:
			Test.end = true
			# Reenable ability to choose music
			GlobalSignals.disable_music_player.emit(true)
			GlobalSignals.disable_boss_ui.emit(true)
			if levelover == false:
				Test.level += 4
				Test.final = true
				await get_tree().create_timer(1).timeout
				Net.host_goes_to("res://FinalCutscene/vision.tscn")   # online: everyone watches it
				get_tree().change_scene_to_file("res://FinalCutscene/vision.tscn")
				levelover = true
				
				if Test.level % 4 == 0:
					var tween = create_tween()
					# Fade out the screen
					# FIXED: Check if AudioStreamPlayer2D exists before trying to fade it
					tween.parallel().tween_property(MusicManager, "volume_db", -80.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
					await tween.finished
					MusicManager.stop()
					Test.musicplaying = false
					

			else:
				if Test.musicplaying == false:
					Test.musicplaying = false
					MusicManager.play()
	else:
		if levelover == false:
			Test.level += 1
			levelover = true
			if Test.musicplaying == false:
				Test.musicplaying = false
				MusicManager.play()


# ---------------- THE DIALOGUE BOX ----------------
class CutsceneBox extends CanvasLayer:
	signal finished

	var chunk: Node
	var _index := -1
	var _wait := 0.0
	var _line: DialogueLine
	var _busy := false      # waiting for Dialogue Manager
	var _label: RichTextLabel
	var _name_label: Label
	var _slots := {}        # "left" / "right" -> TextureRect (one visible character per side)
	var _music: AudioStreamPlayer
	var _typing := false
	var _shown := 0.0       # characters revealed so far (fractional)

	func _ready() -> void:
		layer = 100
		add_to_group("cutscene_balloon")   # online: advancing and skipping are shared
		var screen := get_viewport().get_visible_rect().size
		var box_top: float = screen.y - chunk.box_height - 20.0

		# Black background (added first so everything else draws on top)
		if chunk.black_background:
			var bg := ColorRect.new()
			bg.color = Color.BLACK
			bg.size = screen
			bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(bg)

		# Music
		if chunk.intro_music:
			_music = AudioStreamPlayer.new()
			_music.stream = chunk.intro_music
			_music.volume_db = chunk.music_volume_db
			_music.bus = &"Music"   # follows the Music slider
			add_child(_music)
			_music.finished.connect(_music.play)   # loops whatever the stream type is
			_music.play()

		# Two portrait slots: left = player characters, right = bosses
		for side in ["left", "right"]:
			var rect := TextureRect.new()
			rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var x := 0.22 if side == "left" else 0.78
			rect.size = Vector2(minf(screen.x * 0.4, chunk.portrait_height), chunk.portrait_height)
			rect.position = Vector2(screen.x * x - rect.size.x * 0.5, box_top - rect.size.y)
			rect.modulate = chunk.idle_tint
			rect.visible = false   # nobody has spoken yet
			add_child(rect)
			_slots[side] = rect

		var panel := Panel.new()
		panel.position = Vector2(40.0, box_top)
		panel.size = Vector2(screen.x - 80.0, chunk.box_height)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0, 0, 0, 0.85)
		style.border_color = Color.WHITE
		style.set_border_width_all(4)
		panel.add_theme_stylebox_override("panel", style)
		add_child(panel)

		# Speaker name (top of the box, left- or right-aligned depending on the side)
		_name_label = Label.new()
		_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_name_label.position = Vector2(28.0, 10.0)
		_name_label.size = Vector2(panel.size.x - 56.0, 44.0)
		_name_label.add_theme_font_size_override("font_size", chunk.text_size)
		if chunk.text_font:
			_name_label.add_theme_font_override("font", chunk.text_font)
		panel.add_child(_name_label)

		_label = RichTextLabel.new()
		_label.bbcode_enabled = true
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.position = Vector2(28.0, 60.0)
		_label.size = panel.size - Vector2(56.0, 80.0)
		_label.add_theme_font_size_override("normal_font_size", chunk.text_size)
		if chunk.text_font:
			_label.add_theme_font_override("normal_font", chunk.text_font)
		panel.add_child(_label)

		var skip := Button.new()
		skip.name = "Button"   # the online skip looks for this name
		skip.text = "SKIP"
		skip.focus_mode = Control.FOCUS_NONE
		skip.size = Vector2(130.0, 56.0)
		skip.position = Vector2(screen.x - 170.0, 130.0)
		skip.pressed.connect(_skip)
		add_child(skip)

		_load_line(chunk.intro_dialogue_title)

	func _side_for(who: String) -> String:
		return "right" if chunk.boss_names.has(who) else "left"

	# The sprite for a character, with an expression if there's one for it
	func _texture_for(who: String, expression: String) -> Texture2D:
		if expression != "" and chunk.portraits.has(who + "_" + expression):
			return chunk.portraits[who + "_" + expression]
		if chunk.portraits.has(who):
			return chunk.portraits[who]
		for key in chunk.portraits:   # only expressions listed: use the first
			if String(key).get_slice("_", 0) == who:
				return chunk.portraits[key]
		return null

	func _key() -> String:
		return "%s:%s:%d" % [chunk.scene_file_path, chunk.intro_dialogue.resource_path, _index]

	# Ask Dialogue Manager for a line (a title, or the previous line's next_id)
	func _load_line(id: String) -> void:
		_busy = true
		var line: DialogueLine = await DialogueManager.get_next_dialogue_line(chunk.intro_dialogue, id)
		if not is_inside_tree() or is_queued_for_deletion():
			return
		if line == null:
			_close()
			return
		_line = line
		_index += 1
		_wait = 0.2
		_busy = false
		_label.text = line.text
		if chunk.typewriter:
			_label.visible_characters = 0
			_shown = 0.0
			_typing = true
		else:
			_label.visible_characters = -1
			_typing = false

		# Dim (or hide) everyone, then light up the speaker on their side
		for s in _slots:
			_slots[s].modulate = chunk.idle_tint
			if chunk.hide_inactive_portrait:
				_slots[s].visible = false

		if line.character == "":
			_name_label.text = ""   # narration: no name, no highlighted portrait
			return

		var side := _side_for(line.character)
		var rect: TextureRect = _slots[side]
		var tex := _texture_for(line.character, line.get_tag_value("sprite"))
		if tex == null:
			push_warning("Cutscene: no portrait listed for '%s'" % line.character)
		rect.texture = tex
		rect.visible = tex != null
		rect.modulate = Color.WHITE

		_name_label.text = line.character
		_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if side == "right" else HORIZONTAL_ALIGNMENT_LEFT

	func _next() -> void:
		if not _busy and _line:
			_load_line(_line.next_id)

	func _finish_typing() -> void:
		_typing = false
		_label.visible_characters = -1

	func _process(delta: float) -> void:
		_wait -= delta
		if _typing:
			_shown += delta * chunk.chars_per_second
			_label.visible_characters = int(_shown)
			if _label.visible_characters >= _label.get_total_character_count():
				_finish_typing()
		# Someone else already moved past this line
		if _wait <= 0.0 and not _busy and Net.online and Net.dialogue_heard(_key()) != null:
			_next()

	func _unhandled_input(event: InputEvent) -> void:
		# Esc / Start skips the whole thing, like the SKIP button (and not the pause menu)
		if event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START):
			get_viewport().set_input_as_handled()
			_skip()
			return
		var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
		if _busy or _wait > 0.0 or not (click or event.is_action_pressed("ui_accept")):
			return
		get_viewport().set_input_as_handled()
		if _typing:
			_finish_typing()   # first press: show the whole line
			return
		Net.dialogue_advanced(_key())
		_next()

	# (Online) another player pressed on
	func net_advance(key: String, _to: String) -> void:
		if key == _key():
			_next()

	func _skip() -> void:
		Net.cutscene_skipped()
		_close()

	func _close() -> void:
		if is_queued_for_deletion():
			return
		remove_from_group("cutscene_balloon")
		finished.emit.call_deferred()
		queue_free.call_deferred()
