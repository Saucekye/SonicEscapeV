extends CanvasLayer
# A controller cursor for the screens made for the mouse (character select, the level maker, the online
# lobby, results): the left stick moves a pointer, A clicks, B right-clicks (the level maker's eraser),
# the right stick scrolls / zooms. So everything that works with a mouse works with just a controller.
# Never during play. It goes away when you use the real mouse or touch the screen.
# If a button already has focus (menus you can move round with the D-pad), A is left to press it.

const SCREENS := ["character_select_screen", "level_maker", "online_lobby", "Results"]
@export var speed := 1100.0        ## pointer speed at full tilt (screen px a second)
@export var dpad_speed := 650.0
@export var deadzone := 0.2
@export var scroll_every := 0.09   ## right stick: a scroll step this often

var _pos := Vector2(-1, -1)
var _shown := false
var _a := false
var _b := false
var _scroll_t := 0.0
var _arrow: Sprite2D


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_arrow = Sprite2D.new()
	_arrow.texture = _make_arrow()
	_arrow.centered = false
	_arrow.scale = Vector2.ONE * 3.0
	_arrow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_arrow.visible = false
	add_child(_arrow)


static func _make_arrow() -> Texture2D:
	var rows := ["X.........", "XX........", "XWX.......", "XWWX......", "XWWWX.....", "XWWWWX....", "XWWWWWX...",
		"XWWWWWWX..", "XWWWWXXXX.", "XWXWWX....", "XX.XWWX...", "X...XWX...", "....XX...."]
	var img := Image.create(10, rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in 10:
			var ch: String = rows[y][x]
			if ch == "X":
				img.set_pixel(x, y, Color8(20, 16, 40))
			elif ch == "W":
				img.set_pixel(x, y, Color8(255, 255, 255))
	return ImageTexture.create_from_image(img)


func _here() -> bool:
	var s := get_tree().current_scene
	if s == null or Pause.visible:
		return false
	var path := s.scene_file_path
	for k in SCREENS:
		if path.contains(k):
			return true
	return false


func _input(e: InputEvent) -> void:
	# the real mouse / a finger: the pointer goes
	if (e is InputEventMouseMotion and not e.has_meta("pad")) or e is InputEventScreenTouch:
		if _shown and not (e is InputEventMouseMotion and (e as InputEventMouseMotion).relative.length() < 0.5):
			_hide()


func _hide() -> void:
	_shown = false
	_arrow.visible = false


func _pads() -> Array:
	var p := Input.get_connected_joypads()
	return p if not p.is_empty() else [0]


func _process(delta: float) -> void:
	if not _here():
		if _shown:
			_release()
			_hide()
		return
	var vp := get_viewport().get_visible_rect().size
	if _pos.x < 0.0:
		_pos = vp * 0.5
	var move := Vector2.ZERO
	var scroll := 0.0
	var a := false
	var b := false
	var focus := get_viewport().gui_get_focus_owner()
	var focused: bool = focus != null and focus.is_visible_in_tree()
	for d in _pads():
		var st := Vector2(Input.get_joy_axis(d, JOY_AXIS_LEFT_X), Input.get_joy_axis(d, JOY_AXIS_LEFT_Y))
		if st.length() > deadzone:
			move += st.normalized() * pow(clampf((st.length() - deadzone) / (1.0 - deadzone), 0.0, 1.0), 1.6) * speed
		if not focused:   # (the D-pad moves round focused buttons when there are some)
			var dp := Vector2(float(Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_RIGHT)) - float(Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_LEFT)),
				float(Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_DOWN)) - float(Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_UP)))
			move += dp * dpad_speed
		var ry := Input.get_joy_axis(d, JOY_AXIS_RIGHT_Y)
		if absf(ry) > 0.5:
			scroll = signf(ry)
		a = a or Input.is_joy_button_pressed(d, JOY_BUTTON_A)
		b = b or Input.is_joy_button_pressed(d, JOY_BUTTON_B)
	if move != Vector2.ZERO:
		if not _shown:
			_shown = true
			_arrow.visible = true
		_pos = (_pos + move * delta).clamp(Vector2.ZERO, vp - Vector2.ONE)
		_motion(move * delta)
	_arrow.position = _pos.round()
	if not _shown:
		return
	# A clicks (unless a focused button's taking it), B right-clicks
	if a != _a and (not focused or not a):
		_click(MOUSE_BUTTON_LEFT, a)
	_a = a and (not focused or _a)
	if b != _b:
		_click(MOUSE_BUTTON_RIGHT, b)
	_b = b
	# right stick: scroll (lists) / zoom (the level maker)
	_scroll_t -= delta
	if scroll != 0.0 and _scroll_t <= 0.0:
		_scroll_t = scroll_every
		_click(MOUSE_BUTTON_WHEEL_DOWN if scroll > 0.0 else MOUSE_BUTTON_WHEEL_UP, true)
		_click(MOUSE_BUTTON_WHEEL_DOWN if scroll > 0.0 else MOUSE_BUTTON_WHEEL_UP, false)


func _mask() -> int:
	return (MOUSE_BUTTON_MASK_LEFT if _a else 0) | (MOUSE_BUTTON_MASK_RIGHT if _b else 0)


func _motion(rel: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = _pos
	m.global_position = _pos
	m.relative = rel
	m.button_mask = _mask()
	m.set_meta("pad", true)
	get_tree().root.push_input(m, true)   # (in the game's own screen coordinates)


func _click(button: MouseButton, down: bool) -> void:
	var c := InputEventMouseButton.new()
	c.button_index = button
	c.pressed = down
	c.position = _pos
	c.global_position = _pos
	if button == MOUSE_BUTTON_LEFT:
		_a = down
	elif button == MOUSE_BUTTON_RIGHT:
		_b = down
	c.button_mask = _mask()
	get_tree().root.push_input(c, true)


func _release() -> void:
	if _a:
		_click(MOUSE_BUTTON_LEFT, false)
	if _b:
		_click(MOUSE_BUTTON_RIGHT, false)
