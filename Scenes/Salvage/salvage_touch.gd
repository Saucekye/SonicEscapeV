extends Control
# Touch controls for Salvage

var STICK_RADIUS := 105.0        # how far the knob travels
const STICK_DEAD_RANGE := Vector2(0.3, 0.06)   # dead zone, Stick Sensitivity 0 -> 1
const STICK_REST := Vector2(200, 170)          # the faint resting stick, from the bottom-left
const HOLD_REACH := 1.6          # a held button keeps your thumb this far out
const CAPTION_SIZE := 18         # the little names under the buttons
const LEFT_ZONE := 0.42          # share of the screen width that belongs to the stick
const TOP_SAFE := 0.2            # top share of the left side left alone
const TAP_TIME := 0.25           # a touch shorter than this, that barely moved, is a tap
const TAP_MOVE := 18.0
const OPACITY_IDLE := 0.5       # times Button Opacity (Settings > Touch) over its default
const OPACITY_PRESSED := 0.9

# Around your right thumb: Jump in the corner, Run and Use beside it, Crouch and Trick above, Stun when you have one
var BUTTONS := [
	{"action": "sv_jump", "tex": "res://misc/JumpButton.png", "tex_on": "res://misc/JumpButton2.png", "pos": Vector2(170, 150), "r": 88.0, "corner": "bottom", "caption": "JUMP"},
	{"action": "sv_sprint", "tex": "res://misc/DashButton.png", "tex_on": "res://misc/DashButton2.png", "pos": Vector2(355, 112), "r": 64.0, "corner": "bottom", "caption": "RUN"},
	{"action": "sv_crouch", "tex": "res://misc/Down.png", "tex_on": "res://misc/Down2.png", "pos": Vector2(165, 340), "r": 60.0, "corner": "bottom", "caption": "CROUCH"},
	{"action": "sv_map", "tex": "res://misc/mapbutton.png", "tex_on": "res://misc/mapbuttonpress.png", "pos": Vector2(90, 150), "r": 50.0, "corner": "top", "caption": "MAP"},
	{"action": "sv_trick", "tex": "", "tex_on": "", "label": "TRICK", "pos": Vector2(340, 290), "r": 56.0, "corner": "bottom"},
	{"action": "sv_interact", "tex": "", "tex_on": "", "label": "USE", "pos": Vector2(530, 130), "r": 60.0, "corner": "bottom"},
	{"action": "sv_stun", "tex": "", "tex_on": "", "label": "STUN", "pos": Vector2(515, 295), "r": 54.0, "corner": "bottom", "only_with_stuns": true},
]
const AUTO_RUN := 0.92           # stick pushed this far: running, without holding Sprint

var game: Node3D                 # salvage.gd
var player                       # salvage_player.gd
var look_speed := 1.6            # look drag speed, times the mouse's
var button_scale := 1.0          # size of the buttons

var _stick_touch := -1
var _stick_origin := Vector2.ZERO
var _stick_vec := Vector2.ZERO
var _look_touch := -1
var _look_start := 0.0
var _look_moved := 0.0
var _touch_button := {}          # touch index -> button index
var _tex := {}
var _pause_button: Button
var _auto_running := false


func setup(game_node: Node3D, who) -> void:
	game = game_node
	player = who
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	button_scale *= Test.touch_size   # Touch Size in Settings > Touch
	STICK_RADIUS *= Test.touch_size
	for b in BUTTONS:
		b.pos *= button_scale
		b.r *= button_scale
		for key in ["tex", "tex_on"]:
			var path: String = b[key]
			if path != "" and ResourceLoader.exists(path) and not _tex.has(path):
				_tex[path] = load(path)
	# Pause: top middle, where the levels have it
	_pause_button = Button.new()
	_pause_button.text = "Pause"
	_pause_button.focus_mode = Control.FOCUS_NONE
	_pause_button.add_theme_font_size_override("font_size", 26)
	_pause_button.size = PAUSE_SIZE
	_pause_button.pressed.connect(_press_pause)
	add_child(_pause_button)
	_place_pause()
	get_viewport().size_changed.connect(_place_pause)


const PAUSE_SIZE := Vector2(160, 56)
const PAUSE_TOP := 22.0

func _place_pause() -> void:
	_pause_button.size = PAUSE_SIZE
	_pause_button.position = Vector2((get_viewport_rect().size.x - PAUSE_SIZE.x) * 0.5, PAUSE_TOP)


func _op_idle() -> float:
	# the levels' default is 0.38; Salvage is darker, so a little stronger
	return clampf(OPACITY_IDLE * float(Test.topt("opacity")) / 0.38, 0.08, 1.0)


func _shown(i: int) -> bool:
	if BUTTONS[i].get("only_with_stuns", false):
		return game != null and player != null and game.has_method("stuns_left") and game.stuns_left(player) > 0
	return true


func _stick_rest() -> Vector2:
	return Vector2(STICK_REST.x * Test.touch_size, get_viewport_rect().size.y - STICK_REST.y * Test.touch_size)


func _press_pause() -> void:
	_release_all()
	var e := InputEventAction.new()
	e.action = "ui_cancel"
	e.pressed = true
	Input.parse_input_event(e)
	get_tree().create_timer(0.1, true).timeout.connect(func():
		var up := InputEventAction.new()
		up.action = "ui_cancel"
		up.pressed = false
		Input.parse_input_event(up))


func _process(_delta: float) -> void:
	if (get_tree().paused or game.menu_open()) and (_stick_touch != -1 or _look_touch != -1 or not _touch_button.is_empty()):
		_release_all()
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_all()


func _input(event: InputEvent) -> void:
	if not visible or get_tree().paused or game.menu_open():
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
	elif event is InputEventScreenDrag:
		_touch_move(event.index, event.position, event.relative)


func _touch_down(index: int, pos: Vector2) -> void:
	if _pause_button.get_global_rect().has_point(pos):
		return
	var size := get_viewport_rect().size
	var b := _button_at(pos, 1.25)
	if b >= 0:
		_touch_button[index] = b
		_send(BUTTONS[b].action, true)
		if Test.topt("haptics"):
			Input.vibrate_handheld(12)
	elif pos.x < size.x * LEFT_ZONE:
		if _stick_touch == -1 and pos.y > size.y * TOP_SAFE:
			_stick_touch = index
			_stick_origin = _stick_rest() if Test.topt("fixed_stick") else pos
			_update_stick(pos)
	elif _look_touch == -1:
		_look_touch = index
		_look_start = Time.get_ticks_msec() / 1000.0
		_look_moved = 0.0


func _touch_move(index: int, pos: Vector2, relative: Vector2) -> void:
	if index == _stick_touch:
		var d := pos - _stick_origin
		if d.length() > STICK_RADIUS * 1.6 and not Test.topt("fixed_stick"):
			_stick_origin = pos - d.normalized() * STICK_RADIUS * 1.6   # follow a drifting thumb
		_update_stick(pos)
	elif index == _look_touch:
		_look_moved += relative.length()
		if not player.escaped:
			player.look_mouse(relative * look_speed * float(Test.topt("look_sens")))
	elif _touch_button.has(index):
		# Stays held while your thumb rolls about on it
		var cur: int = _touch_button[index]
		if pos.distance_to(_button_center(cur)) <= float(BUTTONS[cur].r) * HOLD_REACH:
			return
		var b := _button_at(pos, 0.85)
		if b >= 0 and b != _touch_button[index]:
			_send(BUTTONS[_touch_button[index]].action, false)
			_touch_button[index] = b
			_send(BUTTONS[b].action, true)


func _touch_up(index: int) -> void:
	if index == _stick_touch:
		_stick_touch = -1
		_update_stick(_stick_origin)
	elif index == _look_touch:
		_look_touch = -1
		if Time.get_ticks_msec() / 1000.0 - _look_start < TAP_TIME and _look_moved < TAP_MOVE:
			# A tap: interact with what's in the middle of your view
			_send("sv_interact", true)
			get_tree().create_timer(0.1).timeout.connect(_send.bind("sv_interact", false))
	elif _touch_button.has(index):
		_send(BUTTONS[_touch_button[index]].action, false)
		_touch_button.erase(index)


# Walking: the stick presses sv_forward / sv_back / sv_left / sv_right as hard as it's pushed
func _update_stick(pos: Vector2) -> void:
	var d := (pos - _stick_origin) / STICK_RADIUS
	if d.length() > 1.0:
		d = d.normalized()
	var dead := lerpf(STICK_DEAD_RANGE.x, STICK_DEAD_RANGE.y, float(Test.topt("stick_sens")))
	_stick_vec = d if d.length() > dead else Vector2.ZERO
	_strength("sv_right", maxf(_stick_vec.x, 0.0))
	_strength("sv_left", maxf(-_stick_vec.x, 0.0))
	_strength("sv_back", maxf(_stick_vec.y, 0.0))
	_strength("sv_forward", maxf(-_stick_vec.y, 0.0))
	var run := _stick_vec.length() >= AUTO_RUN
	if run != _auto_running and not _touch_button.values().any(func(i): return BUTTONS[i].action == "sv_sprint"):
		_auto_running = run
		_send("sv_sprint", run)


func _strength(action: String, s: float) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = s > 0.0
	e.strength = s
	Input.parse_input_event(e)


func _send(action: String, pressed: bool) -> void:
	if not InputMap.has_action(action):
		return
	var e := InputEventAction.new()
	e.action = action
	e.pressed = pressed
	e.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(e)


func _release_all() -> void:
	for i in _touch_button:
		_send(BUTTONS[_touch_button[i]].action, false)
	_touch_button.clear()
	if _stick_touch != -1:
		_stick_touch = -1
		_update_stick(_stick_origin)
	_look_touch = -1


func _button_center(b: int) -> Vector2:
	var size := get_viewport_rect().size
	var p: Vector2 = BUTTONS[b].pos
	if BUTTONS[b].corner == "top":
		return Vector2(size.x - p.x, p.y)
	return size - p


func _button_at(pos: Vector2, reach: float) -> int:
	var best := -1
	var best_d := INF
	for i in BUTTONS.size():
		if not _shown(i):
			continue
		var d := pos.distance_to(_button_center(i))
		if d <= float(BUTTONS[i].r) * reach * float(Test.topt("reach")) and d < best_d:
			best = i
			best_d = d
	return best


func _draw() -> void:
	if game.menu_open():
		return   # the TV game and the like use the whole screen
	# The stick: where your thumb is, or a faint one resting in the corner so you know where to walk from
	var on := _stick_touch != -1
	var so := _stick_origin if on else _stick_rest()
	var sa := OPACITY_PRESSED if on else _op_idle() * 0.7
	var k := STICK_RADIUS / 105.0
	draw_circle(so, STICK_RADIUS, Color(0, 0, 0, 0.28 * sa))
	draw_arc(so, STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.55 * sa), 4.0)
	var knob := so + _stick_vec * STICK_RADIUS
	draw_circle(knob, 44.0 * k, Color(1, 1, 1, 0.8 * sa))
	draw_arc(knob, 44.0 * k, 0, TAU, 32, Color(0.85, 0.08, 0.12, 0.9 * sa), 5.0)
	var f := get_theme_default_font()
	for i in BUTTONS.size():
		if not _shown(i):
			continue
		var b: Dictionary = BUTTONS[i]
		var held: bool = _touch_button.values().has(i)
		var label: String = b.get("label", "")
		if b.get("only_with_stuns", false):
			label = tr("STUN %d") % game.stuns_left(player)
		if label != "":
			var cc := _button_center(i)
			var opl := OPACITY_PRESSED if held else _op_idle()
			draw_circle(cc, float(b.r) * (0.92 if held else 1.0), Color(0, 0, 0, 0.45 * opl))
			draw_arc(cc, float(b.r), 0, TAU, 40, Color(1, 1, 1, opl), 4.0)
			var fs := int(float(b.r) * (0.42 if label.length() > 4 else 0.5))
			var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(f, cc + Vector2(-w * 0.5, fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, opl))
			continue
		var key: String = b.tex_on if held and _tex.has(b.tex_on) else b.tex
		var t: Texture2D = _tex.get(key)
		var op := OPACITY_PRESSED if held else _op_idle()
		var c := _button_center(i)
		if t:
			var s: float = float(b.r) * 2.0 / float(max(t.get_width(), t.get_height())) * (0.92 if held else 1.0)
			var sz := Vector2(t.get_width(), t.get_height()) * s
			draw_texture_rect(t, Rect2(c - sz / 2.0, sz), false, Color(1, 1, 1, op))
		# its name underneath
		var cap: String = b.get("caption", "")
		if cap != "":
			var cw := f.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, CAPTION_SIZE).x
			draw_string(f, c + Vector2(-cw * 0.5, float(b.r) * 0.85 + CAPTION_SIZE), cap, HORIZONTAL_ALIGNMENT_LEFT, -1, CAPTION_SIZE, Color(1, 1, 1, op))
