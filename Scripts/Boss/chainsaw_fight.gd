extends Node2D
# CHAINSAW MAN: phase 2 of Fun Gang & Makima, played like an Undertale fight.
# Everyone votes FIGHT / ACT / ITEM / MERCY. On his turn the box opens and you dodge in it
# as your own character (normal controls, a hit drops rings).
# Online: the host decides (votes, damage, which attack and its seed), everyone plays it out.

signal update_health_bar(boss_health: int, boss_max_health: int)
signal end

@export var base_health := 60          ## before the usual more-players scaling
@export var music: AudioStream
@export var music_volume_db := -10.0   ## same as Fun Gang's, so the song carries on at the same volume
@export var vote_time := 15.0          ## seconds to vote when more than one person is voting
@export var spare_needed := 3          ## ACTs that calm him before MERCY works
@export var fight_damage := 14         ## a perfect FIGHT hit (one player)

const ART := "res://Sprites/Boss/Chainsaw Man/"
const BULLET := preload("res://Scripts/Boss/chainsaw_bullet.gd")
const SND_MOVE := preload("res://Scenes/Boss/flowery/snd_menumove.wav")
const SND_HIT := preload("res://Sounds/BossSFX/Fun Gang & Makima/snd_damage.wav")
const SND_SLASH := preload("res://Scenes/Boss/flowery/snd_scytheburst.wav")

const VIEW := Vector2(1920, 1080)                  # what the camera shows (pulled back: he's huge)
const ENEMY_AT := Vector2(0, -200)
const ENEMY_SCALE := 2.75              # towers over everything (his feet go behind the box)
const MENU_BOX := Rect2(-760, 100, 1520, 230)
const ATTACK_BOX := Rect2(-520, 0, 1040, 330)
const BUTTON_Y := 470.0
const BUTTON_SCALE := 2.4
const BUTTON_GAP := 400.0
const HUD_Y := 366.0
const SHOW_HUD := false               # the "SONIC  LV 7  RINGS 0" line under the box
const MARKS_Y := 402.0                 # where everyone's votes show, over the buttons
const BORDER := 7.0
const TEXT_SIZE := 48                  # Undertale's font is 32 tall; 1.5x here
const CHARS_PER_SEC := 40.0
const BAR_TIME := 1.5                  # the FIGHT cursor crossing the target
const ATTACK_TIME := 7.0
const FLASH_HOLD := 0.15               # going in: how long the white stays up
const FLASH_FADE := 0.5                #   ...and fades
const MUSIC_GAP := 0.5                 # after the flash starts, when the song picks back up
const ENCOUNTER_TIME := 0.9            # when the first line comes up
# Roaring Knight style: he floats, with a trail of echoes streaming off behind him
const FLOAT_HEIGHT := 16.0             # how far he bobs up and down
const FLOAT_SWAY := 8.0                # ...and side to side
const ECHO_EVERY := 0.1                # an afterimage left behind this often (s)
const ECHO_LIFE := 0.7                 # how long each one lasts as it drifts off
const ECHO_DRIFT := Vector2(150, -40)  # how far it drifts back over its life
const ECHO_ALPHA := 0.35               # how bright a fresh one is
const ECHOES := 8                      # most on screen at once (ECHO_LIFE / ECHO_EVERY + 1)

enum { FIGHT, ACT, ITEM, MERCY }
const BUTTONS := ["fight", "act", "item", "mercy"]

const ACTS := ["Check", "Offer bread", "Call Pochita", "Rev back"]
const ITEMS := [["Ring Box", 10, 2], ["Chili Dog", 25, 1], ["Jam Bread", 20, 1]]   # name, rings each, how many

enum S { OFF, INTRO, MENU, SUB, BAR, WAIT, ENEMY, OVER }

var max_health := 60
var health := 60
var state := S.OFF
var _started := false
var _fight_requested := false

var _sync: Node = null
var _step := 0                  # bumps on every event, for catching up online
var _last_event := {}
var _turn := 0
var _spare := 0                 # calming ACTs so far
var _harder := 0                # next attack: +1 harder (Rev back), -1 easier (Call Pochita)
var _power := 1.0               # next FIGHT's damage (Rev back makes it 1.5)
var _items := []                # how many of each item are left
var _sub_kind := ACT

# Votes: who -> choice (who = "<peer>:<local player>")
var _votes := {}
var _vote_end := 0.0
var _hits := {}                 # who -> how well they hit (0..1, -1 a miss)
var _hit_end := 0.0
var _cursor := {}               # our local players' place on the buttons: player -> index
var _subc := {}                 # ...and in an ACT / ITEM list (the buttons keep theirs)
var _locked := {}               # player -> voted
var _bars := {}                 # player -> {"x": 0..1, "done": bool}
var _bar_t := 0.0
var _token := 0                 # stops old timers doing anything

var _rng := RandomNumberGenerator.new()
var _cam: Camera2D
var _box := Rect2()
var _box_line: Array = []       # the four white sides
var _box_fill: ColorRect
var _walls: StaticBody2D
var _wall_shapes: Array = []
var _text: Label
var _typing := ""
var _typed := 0.0
var _enemy: AnimatedSprite2D
var _buttons: Array = []
var _vote_marks: Array = []     # a row of little icons over each button
var _hud: Label
var _timer_bar: ColorRect
var _hp_back: ColorRect
var _hp_front: ColorRect
var _target: Sprite2D
var _bar_nodes := {}            # player -> Sprite2D cursor
var _options: Array = []        # sub menu choices
var _option_labels: Array = []  # ...shown 2 by 2 in the box
var _sub_icons := {}            # player -> their icon next to the choice they're on
var _bullets: Node2D
var _clip: Control
var _music: AudioStreamPlayer
var _sfx: AudioStreamPlayer
var _finished := false
var _pinned: Array = []         # our players while they're out of the box
var _echo_root: Node2D
var _echoes: Array = []
var _fill: Sprite2D
var _fills: Array = []
var _echo_age: Array = []       # per afterimage: [age, where it was left]
var _echo_clock := 0.0
var _echo_next := 0
var _float_t := 0.0
var _shake := 0.0               # hit shake, on top of the float
var _cursor_icons := {}         # player -> their icon on the button they're on (Undertale's heart)


func _ready() -> void:
	max_health = Test.boss_health(base_health)
	health = max_health
	_rng.randomize()
	for it in ITEMS:
		_items.append(int(it[2]))
	var level := get_parent()
	if level and level.has_method("_on_node_2d_end"):
		end.connect(Callable(level, "_on_node_2d_end"))
	_build()
	visible = false


func _exit_tree() -> void:
	_release_players()


# Called by the level generator when phase 1 is over
func setup_from_phase1(_hp: int) -> void:
	pass


func begin_fight() -> void:
	if _fight_requested:
		return
	_fight_requested = true
	visible = true
	Engine.time_scale = 1.0   # Fun Gang's slow-mo death can be cut off by the swap
	_cam.make_current()
	_fit_camera()
	_stow_players()
	if music:
		if music is AudioStreamMP3:
			music.loop = true
		_music.stream = music
		# The same song as phase 1 carries straight on from where it was
		var from := 0.0
		var song = Test.get_meta("boss_song", null)
		if song is Array and str(song[0]) == music.resource_path:
			from = float(song[1])
		Test.remove_meta("boss_song")
		get_tree().create_timer(MUSIC_GAP, false).timeout.connect(func():
			if is_inside_tree() and not _finished:
				_music.play(from))
	_encounter()
	if _authority():
		get_tree().create_timer(ENCOUNTER_TIME, false).timeout.connect(func():
			if is_inside_tree() and state == S.OFF:
				_event({"k": "intro"}))


# Going in: the music stops, a white flash, then the fight (and the song picks back up)
func _encounter() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 96   # over the level generator's own white
	add_child(layer)
	var white := ColorRect.new()
	white.color = Color.WHITE
	layer.add_child(white)
	white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var tw := create_tween()
	tw.tween_interval(FLASH_HOLD)
	tw.tween_property(white, "modulate:a", 0.0, FLASH_FADE)
	tw.tween_callback(layer.queue_free)


# ---------------- BUILDING THE SCREEN ----------------
func _tex(file: String) -> Texture2D:
	return load(ART + file) as Texture2D


func _build() -> void:
	_cam = Camera2D.new()
	add_child(_cam)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = VIEW * 3.0
	black.position = -VIEW * 1.5
	black.z_index = -20
	add_child(black)

	# The echo trail, behind him: copies of his white lines, fading out.
	# A black cut-out of him sits on top so they only show around him, never over him.
	_echo_root = Node2D.new()
	add_child(_echo_root)
	var echo_mat := ShaderMaterial.new()
	var esh := Shader.new()
	esh.code = "shader_type canvas_item; void fragment(){ vec4 c = texture(TEXTURE, UV); float l = dot(c.rgb, vec3(0.333)); COLOR = vec4(vec3(1.0), c.a * step(0.5, l) * COLOR.a); }"
	echo_mat.shader = esh
	for i in ECHOES:
		var e := Sprite2D.new()
		e.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		e.scale = Vector2.ONE * ENEMY_SCALE
		e.material = echo_mat
		e.visible = false
		_echo_age.append([ECHO_LIFE, Vector2.ZERO])
		_echo_root.add_child(e)
		_echoes.append(e)
	_fill = Sprite2D.new()
	_fill.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_fill.scale = Vector2.ONE * ENEMY_SCALE
	_echo_root.add_child(_fill)
	for i in 11:
		_fills.append(_tex("csm_fill_%02d.png" % i))

	_enemy = AnimatedSprite2D.new()
	var frames := SpriteFrames.new()
	frames.set_animation_speed(&"default", 10.0)
	for i in 11:
		frames.add_frame(&"default", _tex("csm_%02d.png" % i))
	_enemy.sprite_frames = frames
	_enemy.position = ENEMY_AT
	_enemy.scale = Vector2.ONE * ENEMY_SCALE
	_enemy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_enemy.play()
	add_child(_enemy)

	_hp_back = ColorRect.new()
	_hp_back.color = Color(1, 0, 0)
	_hp_back.size = Vector2(420, 30)
	_hp_back.position = ENEMY_AT + Vector2(-210, 0)
	_hp_back.visible = false
	add_child(_hp_back)
	_hp_front = ColorRect.new()
	_hp_front.color = Color(0, 1, 0)
	_hp_front.size = _hp_back.size
	_hp_back.add_child(_hp_front)

	_box_fill = ColorRect.new()
	_box_fill.color = Color.BLACK
	add_child(_box_fill)
	for i in 4:
		var side := ColorRect.new()
		side.color = Color.WHITE
		add_child(side)
		_box_line.append(side)
	_walls = StaticBody2D.new()
	_walls.collision_layer = 65535
	_walls.collision_mask = 0
	for i in 4:
		var cs := CollisionShape2D.new()
		cs.shape = RectangleShape2D.new()
		_walls.add_child(cs)
		_wall_shapes.append(cs)
	add_child(_walls)

	_timer_bar = ColorRect.new()
	_timer_bar.color = Color(1, 1, 1, 0.8)
	_timer_bar.visible = false
	add_child(_timer_bar)

	_text = _label(TEXT_SIZE)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_text)

	_target = Sprite2D.new()
	_target.texture = _tex("target.png")
	_target.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_target.visible = false
	add_child(_target)

	_hud = _label(32)
	_hud.position = Vector2(MENU_BOX.position.x, HUD_Y - 22)
	_hud.size = Vector2(MENU_BOX.size.x, 40)
	add_child(_hud)
	_hud.visible = SHOW_HUD

	for i in 4:
		var b := Sprite2D.new()
		b.texture = _tex("btn_%s.png" % BUTTONS[i])
		b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		b.scale = Vector2.ONE * BUTTON_SCALE
		b.position = Vector2(-1.5 * BUTTON_GAP + BUTTON_GAP * i, BUTTON_Y)
		add_child(b)
		_buttons.append(b)
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.size = Vector2(260, 34)
		row.position = Vector2(b.position.x - 130, MARKS_Y - 17)
		add_child(row)
		_vote_marks.append(row)

	# Attacks only show inside the box
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clip)
	_bullets = Node2D.new()
	_clip.add_child(_bullets)

	_music = AudioStreamPlayer.new()
	_music.bus = &"Music"   # follows the Music slider, like Fun Gang's song before it
	_music.volume_db = music_volume_db
	add_child(_music)
	_sfx = AudioStreamPlayer.new()
	_sfx.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	add_child(_sfx)
	_set_box(MENU_BOX)


# Undertale's own font (its letters, 16 apart like the game)
static var _font: FontFile

static func _ut_font() -> FontFile:
	if _font:
		return _font
	var f := FontFile.new()
	var img := (load(ART + "font_main.png") as Texture2D).get_image()
	var size := Vector2i(32, 0)
	f.fixed_size = 32
	f.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_ENABLED
	f.set_texture_image(0, size, 0, img)
	f.set_cache_ascent(0, 32, 26.0)
	f.set_cache_descent(0, 32, 6.0)
	for code in range(32, 127):
		var i := code - 32
		f.set_glyph_advance(0, 32, code, Vector2(16, 0))
		f.set_glyph_offset(0, size, code, Vector2(0, -26))
		f.set_glyph_size(0, size, code, Vector2(16, 32))
		f.set_glyph_uv_rect(0, size, code, Rect2((i % 16) * 16, (i / 16) * 32, 16, 32))
		f.set_glyph_texture_idx(0, size, code, 0)
	_font = f
	return f


func _label(size: int) -> Label:
	var l := Label.new()
	l.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	l.add_theme_font_override("font", _ut_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color.WHITE)
	return l


func _fit_camera() -> void:
	var view := get_viewport().get_visible_rect().size
	var z := minf(view.x / VIEW.x, view.y / VIEW.y)
	_cam.zoom = Vector2(z, z)
	_cam.set_meta("touch_fitted", true)


func _set_box(r: Rect2) -> void:
	_box = r
	_box_fill.position = r.position
	_box_fill.size = r.size
	var b := BORDER
	var sides := [Rect2(r.position.x - b, r.position.y - b, r.size.x + 2 * b, b), Rect2(r.position.x - b, r.end.y, r.size.x + 2 * b, b),
			Rect2(r.position.x - b, r.position.y, b, r.size.y), Rect2(r.end.x, r.position.y, b, r.size.y)]
	for i in 4:
		_box_line[i].position = sides[i].position
		_box_line[i].size = sides[i].size
	# Walls just outside the lines, thick so nobody gets through
	var t := 80.0
	var walls := [Rect2(r.position.x - t, r.position.y - t, r.size.x + 2 * t, t), Rect2(r.position.x - t, r.end.y, r.size.x + 2 * t, t),
			Rect2(r.position.x - t, r.position.y, t, r.size.y), Rect2(r.end.x, r.position.y, t, r.size.y)]
	for i in 4:
		var cs: CollisionShape2D = _wall_shapes[i]
		(cs.shape as RectangleShape2D).size = walls[i].size
		cs.position = walls[i].get_center()
	_text.position = r.position + Vector2(44, 30)
	_text.size = Vector2(r.size.x - 88, r.size.y - 40)
	if _clip:
		_clip.position = r.position
		_clip.size = r.size
		_bullets.position = -r.position
	_target.position = r.get_center()
	_target.scale = Vector2.ONE * minf((r.size.x - 20) / 546.0, (r.size.y - 20) / 115.0)


func _tween_box(r: Rect2, time := 0.35) -> void:
	var from := _box
	var tw := create_tween()
	tw.tween_method(func(f: float): _set_box(Rect2(from.position.lerp(r.position, f), from.size.lerp(r.size, f))), 0.0, 1.0, time)
	await tw.finished


func _say(text: String) -> void:
	_typing = text
	_typed = 0.0
	_text.text = ""
	_text.visible = true


func _play(stream: AudioStream, pitch := 1.0) -> void:
	_sfx.stream = stream
	_sfx.pitch_scale = pitch
	_sfx.play()


# ---------------- PLAYERS ----------------
# Our own players (not other people's online)
func _locals() -> Array:
	var out := []
	for p in get_tree().get_nodes_in_group("Player"):
		if p is CharacterBody2D and p.get("is_player") == true and not BossTargets.is_remote(p) and not p.is_queued_for_deletion():
			out.append(p)
	out.sort_custom(func(a, b): return str(a.get("input_prefix")) < str(b.get("input_prefix")))
	return out


# The AI partners that follow you: they sit this fight out
func _partners() -> Array:
	var out := []
	for p in get_tree().get_nodes_in_group("all_characters"):
		if p is CharacterBody2D and p.get("is_player") != true and not BossTargets.is_remote(p) and not p.is_queued_for_deletion():
			out.append(p)
	return out


func _hide_partners() -> void:
	for p in _partners():
		if p.visible or p.is_physics_processing():
			p.visible = false
			p.velocity = Vector2.ZERO
			p.set_physics_process(false)
			p.global_position = to_global(MENU_BOX.get_center())
		if not _pinned.has(p):
			_pinned.append(p)


func _alive(p) -> bool:
	return is_instance_valid(p) and not p.get("is_player_dead") and not p.has_meta("downed")


func _who(p) -> String:
	return "%d:%d" % [Net.my_id if Net.online else 0, _locals().find(p)]


# Everyone whose vote we wait for (host only)
func _expected() -> Array:
	var out := []
	for p in _locals():
		if _alive(p):
			out.append(_who(p))
	if Net.online:
		for id in Net.peers:
			if int(id) != Net.my_id and not Net._down.has(int(id)):
				out.append("%d:0" % int(id))
	return out


func _many_voters() -> bool:
	return _expected().size() > 1 or (Net.online and not _authority())


# Out of the box: hidden and still
func _stow_players() -> void:
	for p in _locals():
		if not is_instance_valid(p):
			continue
		p.visible = false
		p.velocity = Vector2.ZERO
		p.set_physics_process(false)
		p.global_position = to_global(MENU_BOX.get_center())
		if not _pinned.has(p):
			_pinned.append(p)


# Into the box to dodge
func _let_out_players() -> void:
	var list := _locals().filter(func(p): return _alive(p))
	for i in list.size():
		var p: CharacterBody2D = list[i]
		var x := _box.get_center().x + (float(i) - (list.size() - 1) * 0.5) * 120.0
		p.global_position = to_global(Vector2(x, _box.end.y - 50.0))
		p.velocity = Vector2.ZERO
		p.visible = true
		p.set_physics_process(true)


func _release_players() -> void:
	for p in _pinned:
		if is_instance_valid(p):
			p.visible = true
			p.set_physics_process(true)
	_pinned.clear()


func _player_icon(p) -> Texture2D:
	var id := ""
	if p is String:
		id = p
	elif is_instance_valid(p):
		for e in Content.data().characters:
			if e.scene and e.scene.resource_path == p.scene_file_path:
				id = e.id
	var e2 = Content.character(id) if id != "" else null
	if e2 and e2.select_icon_active:
		return e2.select_icon_active
	return _tex("cursor.png")


func _player_name(p) -> String:
	for e in Content.data().characters:
		if e.scene and is_instance_valid(p) and e.scene.resource_path == p.scene_file_path:
			return str(e.get("display_name") if e.get("display_name") else e.id).to_upper()
	return "YOU"


# ---------------- EVENTS (the host decides, everyone plays them) ----------------
func _authority() -> bool:
	return not Net.online or Net.is_host


func _event(e: Dictionary) -> void:
	_step += 1
	e["n"] = _step
	_last_event = e
	if _online():
		_sync.send_boss_event(self, e.duplicate())
	_apply(e)


func _apply(e: Dictionary) -> void:
	_token += 1
	var tok := _token
	_clear_sub()
	match str(e.get("k", "")):
		"intro":
			state = S.INTRO
			_show_menu_buttons(-1)
			_say("* Chainsaw Man revs into view.\n* The smell of blood fills the air.")
			_later(3.2, tok, func(): _event({"k": "menu"}))
		"menu":
			_turn = int(e.get("t", _turn))
			_open_menu()
		"sub":
			_open_sub(int(e.get("m", ACT)))
		"fight":
			_open_bar()
		"dmg":
			_show_damage(e, tok)
		"act":
			_do_act(int(e.get("i", 0)), tok)
		"item":
			_do_item(int(e.get("i", 0)), tok)
		"say":
			_show_text_then(str(e.get("t", "")), tok)
		"mercy":
			_do_mercy(bool(e.get("ok", false)), tok)
		"atk":
			_start_attack(str(e.get("a", "rain")), int(e.get("s", 0)), int(e.get("lv", 0)), tok)
		"win":
			_win()
		"spared":
			_spared()


# Only the host moves the fight on; everyone else waits for its next event
func _later(time: float, tok: int, f: Callable) -> void:
	await get_tree().create_timer(time, false).timeout
	if tok == _token and _authority() and is_inside_tree():
		f.call()


# ---------------- MENU ----------------
func _open_menu() -> void:
	state = S.MENU
	_votes.clear()
	_locked.clear()
	_clear_marks()
	_target.visible = false
	_stow_players()
	_vote_end = Time.get_ticks_msec() / 1000.0 + vote_time   # before the box moves, or it reads as run out
	await _tween_box(MENU_BOX, 0.2)
	if state != S.MENU:
		return
	var lines := ["* Chainsaw Man revs his chainsaws.", "* Smells like blood.",
			"* Chainsaw Man is thinking about bread.", "* The chains rattle.", "* Chainsaw Man grins with too many teeth."]
	if _spare >= spare_needed:
		lines = ["* Chainsaw Man seems tired of fighting."]
	elif health < max_health * 0.3:
		lines = ["* Chainsaw Man is barely holding together."]
	_say(lines[_turn % lines.size()])
	for p in _locals():
		_cursor[p] = int(_cursor.get(p, FIGHT))
	_vote_end = Time.get_ticks_msec() / 1000.0 + vote_time
	_show_menu_buttons(0)


func _open_sub(kind: int) -> void:
	state = S.SUB
	_sub_kind = kind
	_votes.clear()
	_locked.clear()
	_clear_marks()
	_options = []
	if kind == ACT:
		for a in ACTS:
			_options.append("* " + a)
	else:
		for i in ITEMS.size():
			if _items[i] > 0:
				_options.append(tr("* %s x%d") % [ITEMS[i][0], _items[i]])
	_typing = ""
	_text.text = ""
	for p in _locals():
		_subc[p] = 0
	for i in _options.size():
		var l := _label(TEXT_SIZE)
		l.position = _box.position + Vector2(120 + (i % 2) * 680, 36 + (i / 2) * 70)
		add_child(l)
		_option_labels.append(l)
	_refresh_sub()
	_vote_end = Time.get_ticks_msec() / 1000.0 + vote_time


# Which items are still there, by where they're listed
func _item_at(i: int) -> int:
	var n := -1
	for k in ITEMS.size():
		if _items[k] > 0:
			n += 1
			if n == i:
				return k
	return 0


# The list, with everyone's votes, and our players' icons on the one they're on
func _refresh_sub() -> void:
	for i in _option_labels.size():
		var votes := 0
		for w in _votes:
			if int(_votes[w]) == i:
				votes += 1
		_option_labels[i].text = _options[i] + (tr("   (%d)") % votes if votes > 0 else "")
	var list := _locals()
	for k in list.size():
		var p = list[k]
		var icon: Sprite2D = _sub_icons.get(p)
		if icon == null:
			icon = Sprite2D.new()
			icon.texture = _player_icon(p)
			icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			icon.scale = Vector2.ONE * (44.0 / maxf(icon.texture.get_width(), icon.texture.get_height()))
			add_child(icon)
			_sub_icons[p] = icon
		var c := int(_subc.get(p, 0))
		icon.visible = state == S.SUB and _alive(p) and c < _option_labels.size()
		if icon.visible:
			icon.position = _option_labels[c].position + Vector2(-44.0 - 30.0 * k, 28.0)
			icon.modulate = Color(1, 1, 1, 0.55) if _locked.get(p, false) else Color.WHITE


func _clear_sub() -> void:
	for l in _option_labels:
		l.queue_free()
	_option_labels.clear()
	for icon in _sub_icons.values():
		icon.visible = false


func _show_menu_buttons(_active: int) -> void:
	var on := {}
	var list := _locals()
	for i in list.size():
		var p = list[i]
		var icon: Sprite2D = _cursor_icons.get(p)
		if icon == null:
			icon = Sprite2D.new()
			icon.texture = _player_icon(p)
			icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			var big := maxf(icon.texture.get_width(), icon.texture.get_height())
			icon.scale = Vector2.ONE * (60.0 / big)
			add_child(icon)
			_cursor_icons[p] = icon
		var showing := state == S.MENU and _alive(p)
		icon.visible = showing
		if showing:
			var c := int(_cursor.get(p, 0))
			on[c] = true
			icon.position = _buttons[c].position + Vector2(-102.0, -16.0 + 32.0 * i)
			icon.modulate = Color(1, 1, 1, 0.55) if _locked.get(p, false) else Color.WHITE
	for i in 4:
		_buttons[i].texture = _tex("btn_%s%s.png" % [BUTTONS[i], "_on" if on.has(i) else ""])


func _clear_marks() -> void:
	for row in _vote_marks:
		for c in row.get_children():
			c.queue_free()


func _refresh_marks() -> void:
	_clear_marks()
	if state != S.MENU:
		return
	var by := {}
	for w in _votes:
		var c := int(_votes[w])
		by[c] = by.get(c, []) + [w]
	for c in by:
		for w in by[c]:
			var r := TextureRect.new()
			r.texture = _icon_for(w)
			r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			r.custom_minimum_size = Vector2(34, 34)
			_vote_marks[c].add_child(r)


func _icon_for(who: String) -> Texture2D:
	var peer := int(who.get_slice(":", 0))
	var idx := int(who.get_slice(":", 1))
	if not Net.online or peer == Net.my_id:
		var list := _locals()
		return _player_icon(list[idx] if idx < list.size() else null)
	return _player_icon(str(Net.peers.get(peer, {}).get("char", "Sonic")))


# Our players move their cursors and vote
func _menu_input() -> void:
	var count := 4 if state == S.MENU else _options.size()
	if count <= 0:
		return
	for p in _locals():
		if not _alive(p):
			continue
		var pre := str(p.get("input_prefix"))
		var cur: Dictionary = _cursor if state == S.MENU else _subc
		var c := int(cur.get(p, 0))
		var moved := false
		if not _locked.get(p, false):
			if state == S.MENU:
				if Input.is_action_just_pressed(pre + "ui_left"):
					c = (c + 3) % 4
					moved = true
				elif Input.is_action_just_pressed(pre + "ui_right"):
					c = (c + 1) % 4
					moved = true
			else:
				# Two across: left/right side to side, up/down between rows
				var to := c
				if Input.is_action_just_pressed(pre + "ui_right"):
					to = c + 1 if c % 2 == 0 else c
				elif Input.is_action_just_pressed(pre + "ui_left"):
					to = c - 1 if c % 2 == 1 else c
				elif Input.is_action_just_pressed(pre + "ui_down"):
					to = c + 2
				elif Input.is_action_just_pressed(pre + "ui_up"):
					to = c - 2
				if to != c and to >= 0 and to < count:
					c = to
					moved = true
		if moved:
			cur[p] = c
			_play(SND_MOVE)
		if Input.is_action_just_pressed(pre + "ui_accept") and not _locked.get(p, false):
			_locked[p] = true
			_play(SND_MOVE, 1.3)
			_send_vote(_who(p), c)
		elif Input.is_action_just_pressed(pre + "ui_cancel") and _locked.get(p, false):
			_locked[p] = false   # change your mind before it's decided
			_send_vote(_who(p), -1)
		elif Input.is_action_just_pressed(pre + "ui_cancel") and state == S.SUB and _authority() and not _many_voters():
			_event({"k": "menu"})   # on your own: back out of the list
			return
	if state == S.MENU:
		_show_menu_buttons(0)
	else:
		_refresh_sub()


func _send_vote(who: String, c: int) -> void:
	var m := {"k": "v", "w": who, "c": c, "st": int(state)}
	if _online():
		_sync.send_boss_message(self, m.duplicate())
	_got_vote(m)


func _got_vote(m: Dictionary) -> void:
	if int(m.get("st", -1)) != int(state):
		return
	var who := str(m.get("w", ""))
	if int(m.get("c", -1)) < 0:
		_votes.erase(who)
	else:
		_votes[who] = int(m.c)
	_refresh_marks()
	if state == S.SUB:
		_refresh_sub()
	if _authority():
		_check_votes()


func _check_votes(timed_out := false) -> void:
	var want := _expected()
	var all_in := true
	for w in want:
		if not _votes.has(w):
			all_in = false
	if not all_in and not timed_out:
		return
	# Most votes wins, a tie is a coin toss (FIGHT when nobody voted)
	var count := {}
	for w in _votes:
		count[int(_votes[w])] = int(count.get(int(_votes[w]), 0)) + 1
	var best := []
	var top := 0
	for c in count:
		if count[c] > top:
			top = count[c]
			best = [c]
		elif count[c] == top:
			best.append(c)
	var pick := FIGHT if best.is_empty() else int(best[_rng.randi() % best.size()])
	if state == S.MENU:
		_menu_picked(pick)
	elif state == S.SUB:
		if _sub_kind == ACT:
			_event({"k": "act", "i": pick})
		else:
			_event({"k": "item", "i": _item_at(pick)})


func _menu_picked(pick: int) -> void:
	match pick:
		FIGHT:
			_event({"k": "fight"})
		ACT:
			_event({"k": "sub", "m": ACT})
		ITEM:
			if _items.any(func(n): return n > 0):
				_event({"k": "sub", "m": ITEM})
			else:
				_event({"k": "say", "t": "* You're out of items."})
		MERCY:
			_event({"k": "mercy", "ok": _spare >= spare_needed})


# ---------------- FIGHT ----------------
func _open_bar() -> void:
	state = S.BAR
	_hits.clear()
	_bars.clear()
	_bar_t = 0.0
	_typing = ""
	_text.text = ""
	_target.visible = true
	_show_menu_buttons(-1)
	_clear_marks()
	for n in _bar_nodes.values():
		n.queue_free()
	_bar_nodes.clear()
	var list := _locals().filter(func(p): return _alive(p))
	for i in list.size():
		var p = list[i]
		_bars[p] = {"x": 0.0, "done": false, "delay": 0.25 * i}
		var s := Sprite2D.new()
		s.texture = _tex("cursor.png")
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.scale = Vector2(1.6, _target.scale.y * 0.95)
		s.modulate = Color.WHITE if i == 0 else Color(1, 1, 0.4)
		add_child(s)
		_bar_nodes[p] = s
	_hit_end = Time.get_ticks_msec() / 1000.0 + BAR_TIME + 2.5


func _bar_frame(delta: float) -> void:
	_bar_t += delta
	var half := 546.0 * _target.scale.x * 0.5
	for p in _bars:
		var b: Dictionary = _bars[p]
		var s: Sprite2D = _bar_nodes.get(p)
		if s == null:
			continue
		if not b.done:
			b.x = clampf((_bar_t - float(b.delay)) / BAR_TIME, 0.0, 1.0)
			var pre := str(p.get("input_prefix")) if is_instance_valid(p) else ""
			if b.x > 0.0 and Input.is_action_just_pressed(pre + "ui_accept"):
				b.done = true
				var q := clampf(1.0 - absf(b.x - 0.5) * 2.0, 0.0, 1.0)
				_send_hit(_who(p), q)
				s.modulate = Color(1, 1, 0)
				_play(SND_SLASH)
			elif b.x >= 1.0:
				b.done = true
				_send_hit(_who(p), -1.0)
				s.visible = false
		s.position = _target.position + Vector2(-half + 2.0 * half * float(b.x), 0)


func _send_hit(who: String, q: float) -> void:
	var m := {"k": "h", "w": who, "q": snappedf(q, 0.01)}
	if _online():
		_sync.send_boss_message(self, m.duplicate())
	_got_hit(m)


func _got_hit(m: Dictionary) -> void:
	if state != S.BAR:
		return
	_hits[str(m.get("w", ""))] = float(m.get("q", -1.0))
	if _authority():
		_check_hits(false)


func _check_hits(timed_out: bool) -> void:
	for w in _expected():
		if not _hits.has(w) and not timed_out:
			return
	var total := 0
	var any_hit := false
	for w in _hits:
		var q := float(_hits[w])
		if q < 0.0:
			continue
		any_hit = true
		var d := fight_damage * (0.3 + 0.7 * q) * _power
		if q > 0.95:
			d *= 1.25   # right in the middle
		total += maxi(1, roundi(d))
	_power = 1.0
	_event({"k": "dmg", "d": total, "h": maxi(health - total, 0), "m": not any_hit})


func _show_damage(e: Dictionary, tok: int) -> void:
	state = S.WAIT
	_target.visible = false
	for n in _bar_nodes.values():
		n.queue_free()
	_bar_nodes.clear()
	var d := int(e.get("d", 0))
	var before := health
	health = int(e.get("h", health))
	update_health_bar.emit(health, max_health)
	if health <= 0:
		_music.stop()   # 0 health: the song stops
	if bool(e.get("m", false)) or d <= 0:
		_pop_number("miss", ENEMY_AT + Vector2(0, -80))
	else:
		await _slash()
		if tok != _token:
			return
		_play(SND_HIT)
		_shake_enemy()
		_pop_number(str(d), ENEMY_AT + Vector2(0, -80))
		_show_hp(before, health)
	if health <= 0:
		_later(1.6, tok, func(): _event({"k": "win"}))
	else:
		_later(1.6, tok, _go_enemy)


func _slash() -> void:
	var s := Sprite2D.new()
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.scale = Vector2(5.0, 5.0)
	s.position = ENEMY_AT
	add_child(s)
	_play(SND_SLASH, 0.8)
	for i in 12:
		s.texture = _tex("slash_%02d.png" % i)
		await get_tree().create_timer(0.04, false).timeout
	if is_instance_valid(s):   # (may be gone already)
		s.queue_free()


func _shake_enemy() -> void:
	var tw := create_tween()
	for i in 6:
		tw.tween_property(self, "_shake", (16.0 if i % 2 == 0 else -16.0) * (1.0 - i / 6.0), 0.05)
	tw.tween_property(self, "_shake", 0.0, 0.05)


# Floating, and the trail following where he's been
func _float_frame(delta: float) -> void:
	_float_t += delta
	var bob := Vector2(sin(_float_t * 1.3) * FLOAT_SWAY, sin(_float_t * 2.2) * FLOAT_HEIGHT)
	_enemy.position = ENEMY_AT + bob + Vector2(_shake, 0)
	var tex := _enemy.sprite_frames.get_frame_texture(_enemy.animation, _enemy.frame)
	_fill.texture = _fills[_enemy.frame % _fills.size()]
	_fill.position = _enemy.position
	# Leave an afterimage where he is now; the old ones drift off behind him and fade
	_echo_clock += delta
	if _echo_clock >= ECHO_EVERY:
		_echo_clock = 0.0
		var e: Sprite2D = _echoes[_echo_next]
		e.texture = tex
		e.visible = true
		_echo_age[_echo_next] = [0.0, _enemy.position]
		_echo_root.move_child(e, _echoes.size() - 1)   # newest on top, under his cut-out
		_echo_root.move_child(_fill, -1)
		_echo_next = (_echo_next + 1) % _echoes.size()
	for i in _echoes.size():
		var e: Sprite2D = _echoes[i]
		_echo_age[i][0] += delta
		var t: float = _echo_age[i][0] / ECHO_LIFE
		if t >= 1.0:
			e.visible = false
			continue
		e.position = _echo_age[i][1] + ECHO_DRIFT * t
		e.modulate.a = ECHO_ALPHA * (1.0 - t)


func _show_hp(from: int, to: int) -> void:
	_hp_back.visible = true
	_hp_front.size.x = _hp_back.size.x * float(from) / max_health
	var tw := create_tween()
	tw.tween_property(_hp_front, "size:x", _hp_back.size.x * float(to) / max_health, 0.5)
	tw.tween_interval(0.9)
	tw.tween_callback(func(): _hp_back.visible = false)


# Red numbers (or MISS) that hop up over him
func _pop_number(text: String, at: Vector2) -> void:
	var row := Node2D.new()
	row.position = at
	add_child(row)
	var parts: Array = []
	if text == "miss":
		parts = ["miss"]
	else:
		for i in text.length():
			parts.append(text[i])
	var w := 0.0
	for ch in parts:
		var s := Sprite2D.new()
		s.texture = _tex("num_%s.png" % ch)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.scale = Vector2(2.4, 2.4)
		s.centered = false
		s.position = Vector2(w, 0)
		s.modulate = Color(0.75, 0.75, 0.75) if text == "miss" else Color(1, 0.15, 0.15)
		w += s.texture.get_width() * 2.4 + 3.0
		row.add_child(s)
	row.position.x -= w * 0.5
	var tw := create_tween()
	tw.tween_property(row, "position:y", at.y - 40.0, 0.15).set_ease(Tween.EASE_OUT)
	tw.tween_property(row, "position:y", at.y, 0.2).set_ease(Tween.EASE_IN)
	tw.tween_interval(0.9)
	tw.tween_property(row, "modulate:a", 0.0, 0.2)
	tw.tween_callback(row.queue_free)


# ---------------- ACT / ITEM / MERCY ----------------
func _do_act(i: int, tok: int) -> void:
	var t := ""
	match i:
		0:
			t = "* CHAINSAW MAN - ATK 99 DEF 1\n* Just wants a normal life. And bread with jam."
		1:
			_spare += 1
			t = "* You offer bread with jam.\n* The chainsaws slow down a little."
		2:
			_spare += 1
			_harder = -1
			t = "* You call out for Pochita.\n* Something in the chainsaws whimpers. His next attack is gentler."
		3:
			_harder = 1
			_power = 1.5
			t = "* You rev at him. He revs back, louder.\n* Your next FIGHT hits harder. So does his next attack."
	if _spare >= spare_needed and i in [1, 2]:
		t += "\n* Chainsaw Man doesn't want to fight anymore."
	_show_text_then(t, tok)


func _do_item(k: int, tok: int) -> void:
	_items[k] = maxi(int(_items[k]) - 1, 0)
	var rings := int(ITEMS[k][1])
	for p in _locals():
		if _alive(p):
			p.my_rings = int(p.my_rings) + rings
	_show_text_then(tr("* You share the %s.\n* Everyone gets %d rings.") % [ITEMS[k][0], rings], tok)


func _do_mercy(ok: bool, tok: int) -> void:
	if ok:
		_later(0.1, tok, func(): _event({"k": "spared"}))
		return
	_show_text_then("* You try to spare Chainsaw Man.\n* He isn't done yet.", tok)


func _show_text_then(t: String, tok: int) -> void:
	state = S.WAIT
	_show_menu_buttons(-1)
	_say(t)
	_later(1.2 + t.length() / CHARS_PER_SEC, tok, _go_enemy)


# ---------------- HIS TURN ----------------
func _go_enemy() -> void:
	var lv := clampi(_turn / 2 + _harder + (1 if health < max_health * 0.5 else 0), 0, 3)
	_harder = 0
	var list := ["rain", "sweep", "bounce", "dash"]
	if lv >= 2:
		list.append("mix")
	_event({"k": "atk", "a": list[_rng.randi() % list.size()], "s": _rng.randi(), "lv": lv})


func _start_attack(kind: String, seed_value: int, lv: int, tok: int) -> void:
	state = S.ENEMY
	_typing = ""
	_text.text = ""
	_show_menu_buttons(-1)
	_clear_marks()
	_stow_players()
	await _tween_box(ATTACK_BOX)
	if tok != _token:
		return
	_let_out_players()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	await (Engine.get_main_loop() as SceneTree).create_timer(0.4, false).timeout
	if tok != _token:
		return
	match kind:
		"rain":
			_saw_rain(rng, lv, tok, ATTACK_TIME)
		"sweep":
			_sweeps(rng, lv, tok, ATTACK_TIME)
		"bounce":
			_bouncers(rng, lv, tok)
		"dash":
			_dashes(rng, lv, tok)
		"mix":
			_saw_rain(rng, maxi(lv - 2, 0), tok, ATTACK_TIME)
			_sweeps(rng, maxi(lv - 2, 0), tok, ATTACK_TIME, 1.6)
	await (Engine.get_main_loop() as SceneTree).create_timer(ATTACK_TIME, false).timeout
	if tok != _token:
		return
	for b in _bullets.get_children():
		b.fade()
	_stow_players()
	_turn += 1
	_later(0.4, tok, func(): _event({"k": "menu", "t": _turn}))


func _bullet(tex: Texture2D, shape, at: Vector2, vel: Vector2, scale_by := 1.0) -> Node2D:
	var b: Node2D = BULLET.new()
	b.setup(tex, shape, scale_by)
	b.position = at
	b.vel = vel
	b.box = _box
	_bullets.add_child(b)
	return b


# A white ! where something's about to come from
func _warn(at: Vector2, time := 0.5) -> void:
	var l := _label(48)
	l.text = "!"
	l.add_theme_color_override("font_color", Color(1, 1, 0.3))
	l.position = at - Vector2(10, 30)
	add_child(l)
	var tw := l.create_tween().set_loops(int(time / 0.1))
	tw.tween_property(l, "modulate:a", 0.2, 0.05)
	tw.tween_property(l, "modulate:a", 1.0, 0.05)
	await get_tree().create_timer(time, false).timeout
	if is_instance_valid(l):   # (may be gone already)
		l.queue_free()


func _wait(t: float, tok: int) -> bool:
	await get_tree().create_timer(t, false).timeout
	return tok == _token and state == S.ENEMY


# Saws drop from the top, then roll off along the floor
func _saw_rain(rng: RandomNumberGenerator, lv: int, tok: int, time: float) -> void:
	var count := 7 + 3 * lv
	var gap := (time - 1.6) / count
	for i in count:
		var x := rng.randf_range(_box.position.x + 50, _box.end.x - 50)
		_warn(Vector2(x, _box.position.y + 30), 0.45)
		if not await _wait(0.45, tok):
			return
		var b := _bullet(_saw_tex(), 26.0, Vector2(x, _box.position.y - 40), Vector2(rng.randf_range(-60, 60), 150), 1.0)
		b.mode = "fall"
		b.gravity = 1100.0
		b.spin = 8.0
		b.radius = 30.0
		if not await _wait(maxf(gap - 0.45, 0.05), tok):
			return


# Chainsaws sweep across: low ones to jump, high ones to stay under
func _sweeps(rng: RandomNumberGenerator, lv: int, tok: int, time: float, gap_mul := 1.0) -> void:
	var gap := (1.05 - 0.12 * lv) * gap_mul
	var t := 0.0
	while t < time - 1.4:
		var right := rng.randf() < 0.5
		var low := rng.randf() < 0.6
		var y := _box.end.y - 26.0 if low else _box.end.y - 135.0
		var from_x := _box.end.x + 170 if right else _box.position.x - 170
		_warn(Vector2(_box.end.x - 40 if right else _box.position.x + 30, y), 0.5)
		if not await _wait(0.5, tok):
			return
		var b := _bullet(_bar_tex(), Vector2(280, 34), Vector2(from_x, y), Vector2((-1.0 if right else 1.0) * (760 + 90 * lv), 0))
		b.scale.x = -1.0 if right else 1.0
		t += 0.5 + gap
		if not await _wait(gap, tok):
			return


# Saws bouncing round the box
func _bouncers(rng: RandomNumberGenerator, lv: int, tok: int) -> void:
	var n := 2 + lv
	for i in n:
		var corner := Vector2(_box.position.x + 60 if i % 2 == 0 else _box.end.x - 60, _box.position.y + 60)
		_warn(corner, 0.5)
		if not await _wait(0.5, tok):
			return
		var ang := rng.randf_range(0.4, 1.2) * (1.0 if i % 2 == 0 else -1.0)
		var speed := 360.0 + 45.0 * lv
		var b := _bullet(_saw_tex(), 26.0, corner, Vector2(sin(ang), cos(ang)) * speed, 1.0)
		b.mode = "bounce"
		b.spin = 9.0
		b.radius = 30.0
		b.life = ATTACK_TIME - 0.5 - 0.6 * i
		if not await _wait(0.6, tok):
			return


# He charges along the floor: jump him
func _dashes(rng: RandomNumberGenerator, lv: int, tok: int) -> void:
	var n := 3 + lv
	for i in n:
		var right := rng.randf() < 0.5
		var y := _box.end.y - 44.0
		_warn(Vector2(_box.end.x - 40 if right else _box.position.x + 30, y - 30), 0.6)
		if not await _wait(0.6, tok):
			return
		var b := _bullet(_tex("csm_00.png"), Vector2(120, 80), Vector2(_box.end.x + 200 if right else _box.position.x - 200, y - 20),
				Vector2((-1.0 if right else 1.0) * (1050 + 120 * lv), 0), 0.38)
		b.scale.x = 1.0 if right else -1.0
		if not await _wait(maxf(1.25 - 0.12 * lv, 0.7), tok):
			return


# Drawn here, Undertale style: white on black
var _saw_cache: Texture2D
var _bar_cache: Texture2D

func _saw_tex() -> Texture2D:
	if _saw_cache:
		return _saw_cache
	var r := 32
	var img := Image.create_empty(r * 2 + 2, r * 2 + 2, false, Image.FORMAT_RGBA8)
	var c := Vector2(r + 1, r + 1)
	for y in img.get_height():
		for x in img.get_width():
			var d := Vector2(x, y) - c
			var a := atan2(d.y, d.x)
			var tooth := (fposmod(a / TAU * 14.0, 1.0))   # 14 teeth
			var edge := 24.0 + 8.0 * (1.0 - tooth)
			var len := d.length()
			if len <= edge:
				var col := Color.WHITE
				if len < 18.0 and len > 13.0 or len < 5.0:
					col = Color.BLACK
				img.set_pixel(x, y, col)
	_saw_cache = ImageTexture.create_from_image(img)
	return _saw_cache


func _bar_tex() -> Texture2D:
	if _bar_cache:
		return _bar_cache
	var w := 290
	var h := 40
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var inside := y >= 8 and y < h - 8 and x >= 6
			var tip := x > w - 28 and absf(y - h * 0.5) > (w - x) * 0.6   # rounded nose
			var tooth := (y < 8 and (x / 6) % 3 == 0 and y >= 8 - (x % 6)) or (y >= h - 8 and (x / 6) % 3 == 1 and y < h - 8 + (x % 6))
			if (inside and not tip) or (tooth and x < w - 24):
				var col := Color.WHITE
				if y == h / 2 or y == h / 2 - 1:
					col = Color.BLACK if x % 8 < 5 else Color.WHITE   # the chain
				img.set_pixel(x, y, col)
	_bar_cache = ImageTexture.create_from_image(img)
	return _bar_cache


# ---------------- ENDINGS ----------------
func _win() -> void:
	state = S.OVER
	_music.stop()   # 0 health: the song stops
	_typing = ""
	_text.text = ""
	_stow_players()
	_play(SND_HIT, 0.7)
	_enemy.stop()
	# Falls apart into dust, top to bottom
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = "shader_type canvas_item; uniform float cut = 0.0; void fragment(){ vec4 c = texture(TEXTURE, UV); float n = fract(sin(dot(floor(UV * 90.0), vec2(12.9898, 78.233))) * 43758.5453); if (UV.y < cut + n * 0.08) { c.a = 0.0; } COLOR = c; }"
	mat.shader = sh
	mat.set_shader_parameter("cut", 0.0)
	_enemy.material = mat
	_echo_root.create_tween().tween_property(_echo_root, "modulate:a", 0.0, 0.6)
	var tw := create_tween()
	tw.tween_property(mat, "shader_parameter/cut", 1.1, 1.6)
	await tw.finished
	_hp_back.visible = false
	_say("* YOU WON!\n* Chainsaw Man was torn apart.")
	await (Engine.get_main_loop() as SceneTree).create_timer(3.0, false).timeout
	_finish()


func _spared() -> void:
	state = S.OVER
	_stow_players()
	_enemy.modulate = Color(1, 1, 1, 0.5)   # how Undertale shows a spared monster
	_echo_root.create_tween().tween_property(_echo_root, "modulate:a", 0.0, 0.6)
	_enemy.stop()
	_say("* YOU WON!\n* You spared Chainsaw Man. He goes off to find more jam.")
	await get_tree().create_timer(3.5, false).timeout
	_finish()


func _finish() -> void:
	_finished = true
	_release_players()
	if health > 0:
		health = 0   # spared still counts as beating the floor
		update_health_bar.emit(0, max_health)
	if _music.playing:
		var tw := create_tween()
		tw.tween_property(_music, "volume_db", -60.0, 1.0)
	end.emit()


# ---------------- EVERY FRAME ----------------
func _process(delta: float) -> void:
	if not _fight_requested:
		return
	_float_frame(delta)
	if get_viewport().get_camera_2d() != _cam:
		_cam.make_current()
	Test.pit_y = global_position.y + 3000.0   # no tiles here, so no pit to fall in
	# Typewriter
	if _typing != "" and _text.text.length() < _typing.length():
		_typed += delta * CHARS_PER_SEC
		_text.text = _typing.substr(0, int(_typed))
	_hud.text = _hud_text()
	var now := Time.get_ticks_msec() / 1000.0
	match state:
		S.MENU, S.SUB:
			_menu_input()
			var many := _many_voters()
			_timer_bar.visible = many
			if many:
				var left := clampf((_vote_end - now) / vote_time, 0.0, 1.0)
				_timer_bar.position = _box.position + Vector2(0, -BORDER - 10)
				_timer_bar.size = Vector2(_box.size.x * left, 4)
				if left <= 0.0 and _authority():
					_check_votes(true)
		S.BAR:
			_timer_bar.visible = false
			_bar_frame(delta)
			if _authority() and now > _hit_end:
				_check_hits(true)
		_:
			_timer_bar.visible = false
	if not _finished:
		_hide_partners()
	# While dodging, nobody leaves the box (a fast character can't clip out)
	if state == S.ENEMY:
		var inner := Rect2(to_global(_box.position), _box.size).grow(-4.0)
		for p in _locals():
			if _alive(p) and p.visible and not inner.grow(60.0).has_point(p.global_position):
				p.global_position = to_global(Vector2(_box.get_center().x, _box.end.y - 50.0))
				p.velocity = Vector2.ZERO


func _hud_text() -> String:
	var parts := []
	for p in _locals():
		if is_instance_valid(p):
			parts.append("%s   LV %d   RINGS %d%s" % [_player_name(p), Test.level, int(p.my_rings), "   (down)" if not _alive(p) else ""])
	return "        ".join(parts)


# ---------------- ONLINE ----------------
func net_setup(sync: Node) -> void:
	_sync = sync


func _online() -> bool:
	return _sync != null and Net.online


func net_fight_started() -> bool:
	return _fight_requested


func net_in_middle() -> bool:
	return false


func net_start_middle() -> void:
	pass


# The host's last event: a client that missed it catches up
func net_state() -> Dictionary:
	return {"n": _step, "e": _last_event}


func net_apply_state(d: Dictionary) -> void:
	if d.is_empty() or not _fight_requested:
		return
	if int(d.get("n", 0)) > _step and d.has("e"):
		var e: Dictionary = d.e
		_step = int(e.get("n", _step))
		_last_event = e
		_apply(e)


func net_event(m: Dictionary) -> void:
	if _authority():
		return
	if not _fight_requested:
		begin_fight()
	if int(m.get("n", 0)) <= _step:
		return
	_step = int(m.get("n", _step))
	_last_event = m
	_apply(m)


func net_message(m: Dictionary) -> void:
	match str(m.get("k", "")):
		"v":
			_got_vote(m)
		"h":
			_got_hit(m)


func net_set_health(value: int) -> void:
	if value < health:
		health = value
		update_health_bar.emit(health, max_health)
