extends Control
# Touch controls

const SIZE := 0.95              # how big the stick and buttons are by default (Touch Size in settings multiplies this)
const STICK_RADIUS := 105.0     # how far the knob travels
# Share of the radius before a push counts: Stick Sensitivity 0 -> 1 goes from the first to the second
const STICK_DEAD_RANGE := Vector2(0.55, 0.12)       # left / right
const STICK_DEAD_VERTICAL_RANGE := Vector2(0.8, 0.3)   # up / down need a firmer push
const LEFT_ZONE := 0.45         # share of the screen width that belongs to the stick
const TOP_SAFE := 0.22          # top share of the screen left alone
const STICK_REST := Vector2(200, 170)   # resting stick, from the bottom-left corner
const DPAD_CENTER := Vector2(210, 200)   # from the bottom-left corner
const DPAD_RADIUS := 125.0      # size of the cross
const SIZE_MIN := 0.5           # how small / big one control can be made in Edit Layout
const SIZE_MAX := 2.2
const DPAD_REACH := 1.5         # touches this far out
const DPAD_DIAGONAL := 28.0     # degrees either side of 45° that press both directions
# Rest areas and boss arenas have a fixed camera
const ARENA_ZOOM := 0.8         # times the arena camera's own zoom
const ARENA_DOWN := 0.08        # and moved down this share of the screen
const OPACITY_PRESSED := 0.9
const HOLD_REACH := 1.6         # a held button keeps your thumb this far out
const BOOST_REARM := 0.3        # holding Boost starts it again this often after something stopped it

# Buttons: action pressed, art, position from the bottom-right corner, radius
var BUTTONS := [
	{"name": "jump", "actions": ["ui_accept", "dash"], "tex": "res://misc/JumpButton.png", "tex_on": "res://misc/JumpButton2.png", "pos": Vector2(185, 150), "r": 92.0},
	{"name": "boost", "actions": ["airspin"], "tex": "res://misc/DashButton.png", "tex_on": "res://misc/DashButton2.png", "pos": Vector2(375, 118), "r": 66.0},
	{"name": "trick", "actions": ["trick"], "tex": "res://Sprites/UI/TouchScreen/trick.png", "tex_on": "", "pos": Vector2(175, 345), "r": 60.0},
	{"name": "airup", "actions": ["airup"], "tex": "res://misc/DashButtonUp.png", "tex_on": "res://misc/DashButtonUp2.png", "pos": Vector2(345, 300), "r": 60.0},
	{"name": "spin", "actions": ["ui_down", "crouch"], "tex": "res://Sprites/UI/TouchScreen/SpinButton.png", "tex_on": "res://Sprites/UI/TouchScreen/SpinButton2.png", "pos": Vector2(540, 140), "r": 62.0},
]
# Spin button: hold it running to roll. Standing still: mash it to rev a spindash, stop and you launch
# (Settings > Touch > Auto Spindash: hold it instead and it revs by itself, let go to launch)
const SPIN_MASH_WAIT := 0.45     # stop mashing this long and you launch
const SPIN_REV_EVERY := 0.16     # seconds between revs
const SPIN_REVS_FAST := 3        # revs at that pace, then slower to keep the charge up
const SPIN_REV_SLOW := 0.4
const SPIN_TAP := 0.05           # how long each rev holds jump
# Stick directions and the actions they press
const DIR_ACTIONS := {"left": ["ui_left"], "right": ["ui_right"], "up": ["ui_up"], "down": ["ui_down", "crouch"]}

var old_controls: Control          # the scene's original touch controls
var edit_mode := false             # Edit Layout: drag to move, pinch to resize
var _home: Node                    # where we started, even after being lifted

var _stick_touch := -1
var _stick_origin := Vector2.ZERO
var _stick_vec := Vector2.ZERO     # -1..1
var _held_dirs := {}               # "left" -> true
var _touch_button := {}            # touch index -> button index
var _held_actions := {}            # action -> count of things holding it
var _tex := {}
var _style := -1
var _stick_dirs := {}              # what the stick wants, before the spindash
var _spin_revving := false
var _spin_next := 0.0
var _spin_revs := 0
var _spin_tap_end := 0.0
var _pc: Node
# A thumb still on the stick when the next floor loads keeps going
static var _carry_touch := -1
static var _carry_origin := Vector2.ZERO
static var _carry_pos := Vector2.ZERO


func _ready() -> void:
	_home = get_parent()
	add_to_group("touch_controls")
	Test.touch_controls_v2 = true   # turns off the old joystick bridge in player_base.gd
	if edit_mode:
		_start_editing()
		return
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	for b in BUTTONS:
		for key in ["tex", "tex_on"]:
			var path: String = b[key]
			if path != "" and ResourceLoader.exists(path) and not _tex.has(path):
				_tex[path] = load(path)
	# The trick button's art lives on the old TouchScreenButton node
	if old_controls:
		var trick := old_controls.find_child("trick", true, false) as TouchScreenButton
		if trick and trick.texture_normal:
			BUTTONS[2].tex = "_trick"
			_tex["_trick"] = trick.texture_normal
			if trick.texture_pressed:
				BUTTONS[2].tex_on = "_trick_on"
				_tex["_trick_on"] = trick.texture_pressed
		# Switch the old controls off
		for child in old_controls.get_children():
			if child is CanvasItem:
				child.visible = false
			child.process_mode = Node.PROCESS_MODE_DISABLED
	_resume_stick.call_deferred()
	_add_online_buttons()


# Where everything sits: the default spot, or wherever it was moved in Edit Layout
func _op_idle() -> float:
	return float(Test.topt("opacity"))

func _s() -> float:
	return SIZE * Test.touch_size

func _item(n: String) -> Dictionary:
	var d = Test.touch_layout.get(n, {})
	return d if d is Dictionary else {}

func _item_s(n: String) -> float:
	return float(_item(n).get("s", 1.0))

func _stick_r() -> float:
	return STICK_RADIUS * _s() * _item_s("stick")

func _dpad_r() -> float:
	return DPAD_RADIUS * _s() * _item_s("dpad")

func _from_bottom_left(n: String, default: Vector2) -> Vector2:
	var off: Vector2 = _item(n).get("pos", default * _s())
	return Vector2(off.x, get_viewport_rect().size.y - off.y).clamp(Vector2.ZERO, get_viewport_rect().size)

func _stick_rest() -> Vector2:
	return _from_bottom_left("stick", STICK_REST)

func _button_r(b: int) -> float:
	return float(BUTTONS[b].r) * _s() * _item_s(BUTTONS[b].name)


# Move only these controls onto their own layer, above anything covering the screen
func lift_above(layer_number: int) -> void:
	var old := get_parent()
	while old and not old is CanvasLayer:
		old = old.get_parent()
	if old and (old as CanvasLayer).layer >= layer_number:
		return
	var lifted := CanvasLayer.new()
	lifted.layer = layer_number
	if old:
		lifted.transform = (old as CanvasLayer).transform
	get_tree().current_scene.add_child(lifted)
	reparent(lifted)


# ONLINE on a phone: no T or V keys, so Chat and (push to talk) Talk buttons up top
const ONLINE_BUTTON_SIZE := Vector2(130, 56)
const ONLINE_BUTTON_TOP := 72.0
var _online_row: HBoxContainer
var _talk: Button

func _add_online_buttons() -> void:
	_online_row = HBoxContainer.new()
	_online_row.add_theme_constant_override("separation", 12)
	_online_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_online_row)
	var chat := Button.new()
	chat.text = "CHAT"
	chat.custom_minimum_size = ONLINE_BUTTON_SIZE
	chat.focus_mode = Control.FOCUS_NONE
	chat.pressed.connect(func(): Net.chat.open())
	_online_row.add_child(chat)
	_talk = Button.new()
	_talk.text = "TALK"
	_talk.custom_minimum_size = ONLINE_BUTTON_SIZE
	_talk.focus_mode = Control.FOCUS_NONE
	_talk.button_down.connect(func(): Input.action_press("voice_talk"))
	_talk.button_up.connect(func(): Input.action_release("voice_talk"))
	_online_row.add_child(_talk)
	for b in [chat, _talk]:
		b.add_theme_font_size_override("font_size", 22)
		b.modulate.a = 0.75

func _update_online_buttons() -> void:
	if _online_row == null:
		return
	_online_row.visible = Net.online and not get_tree().paused
	_talk.visible = Test.voice_mode == 2   # push to talk
	# Centred, under the Pause button
	var w := get_viewport_rect().size.x
	_online_row.size = _online_row.get_combined_minimum_size()
	_online_row.position = Vector2((w - _online_row.size.x) * 0.5, ONLINE_BUTTON_TOP)


func _resume_stick() -> void:
	if _carry_touch == -1 or _stick_touch != -1:
		return
	_stick_touch = _carry_touch
	_stick_origin = _carry_origin
	if Test.touch_style == 1:
		_update_dpad(_carry_pos)
	else:
		_update_stick(_carry_pos)


func _process(_delta: float) -> void:
	if edit_mode:
		queue_redraw()
		return
	_update_online_buttons()
	var show: bool = (old_controls.visible if old_controls else bool(Test.mobile)) and not Pause.visible
	if show != visible:
		visible = show
		if not show:
			_release_all()
	if Test.touch_style != _style:
		_style = Test.touch_style
		_release_all()
	if (get_tree().paused or Pause.visible) and (not _held_actions.is_empty() or _stick_touch != -1):
		_release_all()
	if visible:
		_fit_arena_camera()
	_spin_update()
	_boost_update()
	queue_redraw()


# Holding Boost keeps boosting: after a rail, a light dash or a hit stopped it, it starts again
var _boost_next := 0.0
var _boost_press_at := 0.0

func _boost_update() -> void:
	var b := _button_index("boost")
	var now := Time.get_ticks_msec() / 1000.0
	if _boost_press_at > 0.0 and now >= _boost_press_at:
		_boost_press_at = 0.0
		if b >= 0 and _is_button_held(b):
			_send("airspin", true)
		return
	if b < 0 or not _is_button_held(b) or not Test.topt("boost_hold"):
		return
	var p := _player()
	if not (p is CharacterBody2D) or now < _boost_next or p.get("is_boosting") != false:
		return
	if not p.is_on_floor() or p.get("ball") or p.get("crouch") or p.get("is_spinning"):
		return
	if not (p.get("motion") is Vector2) or absf(p.motion.x) < 1.0 or float(p.get("my_meter")) < 50.0:
		return
	_boost_next = now + BOOST_REARM
	# lift and press again, a moment apart so the game sees a fresh press
	_send("airspin", false)
	_boost_press_at = now + 0.05


func _player() -> Node:
	if not is_instance_valid(_pc):
		_pc = get_tree().current_scene.find_child("PlayerController", true, false) if get_tree().current_scene else null
	return _pc.get("current_character") if _pc else null


# Mashing Spin
var _spin_mashing := false
var _spin_down := false          # Spin is holding down for us
var _spin_last_tap := 0.0
var _spin_rev_queued := false

func _player_still(p) -> bool:
	return p is CharacterBody2D and p.is_on_floor() and p.get("motion") is Vector2 and is_zero_approx(p.motion.x) and not p.get("ball")


func _spin_press() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not _spin_down:
		_spin_down = true
		_hold("ui_down", true)
		_hold("crouch", true)
	if _spin_mashing or _player_still(_player()):
		if not _spin_mashing:
			_spin_mashing = true
			_spin_revving = true
			_set_dirs(_stick_dirs.duplicate())
			_spin_next = now + 0.08   # crouch first
		_spin_last_tap = now
		_spin_rev_queued = true


func _spin_release() -> void:
	if not _spin_mashing:
		_spin_lift()   # rolling: let go and you stand


func _spin_lift() -> void:
	if _spin_down:
		_spin_down = false
		_hold("ui_down", false)
		_hold("crouch", false)


func _spin_update() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _spin_tap_end > 0.0 and now >= _spin_tap_end:
		_spin_tap_end = 0.0
		_send("ui_accept", false)
	var b := _button_index("spin")
	if not Test.topt("spin_auto"):
		# Each tap is one rev
		if _spin_rev_queued and now >= _spin_next and _spin_tap_end == 0.0 and not _held_actions.has("ui_accept"):
			_spin_rev_queued = false
			_send("ui_accept", true)
			_spin_tap_end = now + SPIN_TAP
		# Stopped mashing: let go of down and off you go
		if _spin_mashing and not _spin_rev_queued and _spin_tap_end == 0.0 and not (b >= 0 and _is_button_held(b)) and now - _spin_last_tap > SPIN_MASH_WAIT:
			_spin_mashing = false
			_spin_revving = false
			_spin_lift()
			_set_dirs(_stick_dirs.duplicate())
		return
	var p := _player()
	var still := false
	if b >= 0 and _is_button_held(b) and p is CharacterBody2D and p.is_on_floor():
		still = p.get("motion") is Vector2 and is_zero_approx(p.motion.x) and not p.get("ball")
	if still and not _spin_revving:
		_spin_revving = true
		_spin_revs = 0
		_spin_next = now + 0.08   # crouch first
		_set_dirs(_stick_dirs.duplicate())
	elif not still and _spin_revving and not (b >= 0 and _is_button_held(b)):
		_spin_revving = false
		_set_dirs(_stick_dirs.duplicate())
	if _spin_revving and still and now >= _spin_next and _spin_tap_end == 0.0 and not _held_actions.has("ui_accept"):
		_send("ui_accept", true)
		_spin_tap_end = now + SPIN_TAP
		_spin_revs += 1
		_spin_next = now + (SPIN_REV_EVERY if _spin_revs < SPIN_REVS_FAST else SPIN_REV_SLOW)


# A rest area's or boss arena's camera
func _fit_arena_camera() -> void:
	var cam := get_viewport().get_camera_2d()
	if cam == null or cam.get_script() != null or cam.has_meta("touch_fitted"):
		return
	cam.set_meta("touch_fitted", true)
	var h := get_viewport().get_visible_rect().size.y
	var z0 := cam.zoom.y
	var bottom := cam.offset.y + h * 0.5 / z0          # the old bottom edge, from the camera
	cam.zoom *= ARENA_ZOOM
	var z1 := cam.zoom.y
	cam.offset.y = bottom - h * (0.5 - ARENA_DOWN) / z1


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_all()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not event.pressed and event.index == _carry_touch:
		_carry_touch = -1
	elif event is InputEventScreenDrag and event.index == _carry_touch:
		_carry_pos = event.position
	if edit_mode:
		_edit_input(event)
		return
	if not visible or get_tree().paused or Pause.visible:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
	elif event is InputEventScreenDrag:
		_touch_move(event.index, event.position)


# Touch handling
func _touch_down(index: int, pos: Vector2) -> void:
	var size := get_viewport_rect().size
	if _tapped_icon(pos):
		return
	var b := _button_at(pos, 1.25)
	if b >= 0:
		_touch_button[index] = b
		_press_button(b)
		return
	if _stick_touch != -1:
		return
	if Test.touch_style == 1:
		if pos.distance_to(_dpad_center()) <= _dpad_r() * DPAD_REACH:
			_stick_touch = index
			_update_dpad(pos)
	elif _in_stick_zone(pos, size):
		_stick_touch = index
		_stick_origin = _stick_rest() if Test.topt("fixed_stick") else pos
		_update_stick(pos)
	if _stick_touch == index:
		_carry_touch = index
		_carry_origin = _stick_origin
		_carry_pos = pos


func _touch_move(index: int, pos: Vector2) -> void:
	if index == _stick_touch and Test.touch_style == 1:
		_update_dpad(pos)
	elif index == _stick_touch:
		# Let the stick follow a thumb that drifts far
		var d := pos - _stick_origin
		if d.length() > _stick_r() * 1.6 and not Test.topt("fixed_stick"):
			_stick_origin = pos - d.normalized() * _stick_r() * 1.6
		_update_stick(pos)
		_carry_origin = _stick_origin
	elif _touch_button.has(index):
		# A held button stays held while your thumb rolls about on it. Only a slide right onto another one switches
		var cur: int = _touch_button[index]
		if pos.distance_to(_button_center(cur)) <= _button_r(cur) * HOLD_REACH:
			return
		var b := _button_at(pos, 0.85)
		if b >= 0 and b != cur:
			_release_button(_touch_button[index])
			_touch_button[index] = b
			_press_button(b)


func _touch_up(index: int) -> void:
	if index == _stick_touch:
		_stick_touch = -1
		_stick_vec = Vector2.ZERO
		_set_dirs({})
	elif _touch_button.has(index):
		_release_button(_touch_button[index])
		_touch_button.erase(index)


# The side of the screen the stick sits on
func _in_stick_zone(pos: Vector2, size: Vector2) -> bool:
	if pos.y <= size.y * TOP_SAFE:
		return false
	if _stick_rest().x < size.x * 0.5:
		return pos.x < size.x * LEFT_ZONE
	return pos.x > size.x * (1.0 - LEFT_ZONE)


func _update_stick(pos: Vector2) -> void:
	var d := (pos - _stick_origin) / _stick_r()
	if d.length() > 1.0:
		d = d.normalized()
	_stick_vec = d
	var dirs := {}
	var dead := lerpf(STICK_DEAD_RANGE.x, STICK_DEAD_RANGE.y, float(Test.topt("stick_sens")))
	var dead_v := lerpf(STICK_DEAD_VERTICAL_RANGE.x, STICK_DEAD_VERTICAL_RANGE.y, float(Test.topt("down_sens")))
	if d.x > dead:
		dirs["right"] = true
	elif d.x < -dead:
		dirs["left"] = true
	if d.y > dead_v:
		dirs["down"] = true
	elif d.y < -dead_v:
		dirs["up"] = true
	_set_dirs(dirs)


func _dpad_center() -> Vector2:
	return _from_bottom_left("dpad", DPAD_CENTER)


func _update_dpad(pos: Vector2) -> void:
	# Direction from the angle around the centre
	var d := pos - _dpad_center()
	var dirs := {}
	if d.length() > _dpad_r() * 0.18:
		var ang := rad_to_deg(atan2(-d.y, d.x))   # 0 = right, 90 = up
		ang = fposmod(ang, 360.0)
		var octant := fposmod(ang, 90.0)
		var diag := DPAD_DIAGONAL if Test.topt("diagonals") else 0.0
		var diagonal := absf(octant - 45.0) < diag
		if ang < 45.0 + (diag if diagonal else 0.0) or ang > 315.0 - (diag if diagonal else 0.0):
			dirs["right"] = true
		if ang > 135.0 - (diag if diagonal else 0.0) and ang < 225.0 + (diag if diagonal else 0.0):
			dirs["left"] = true
		if ang > 45.0 - (diag if diagonal else 0.0) and ang < 135.0 + (diag if diagonal else 0.0):
			dirs["up"] = true
		if ang > 225.0 - (diag if diagonal else 0.0) and ang < 315.0 + (diag if diagonal else 0.0):
			dirs["down"] = true
	_stick_vec = d.limit_length(_dpad_r()) / _dpad_r()
	_set_dirs(dirs)


func _set_dirs(dirs: Dictionary) -> void:
	if _spin_revving:   # a spindash goes the way you're facing
		dirs.erase("left")
		dirs.erase("right")
	_stick_dirs = dirs
	for dname in DIR_ACTIONS:
		var want := dirs.has(dname)
		if want and not _held_dirs.has(dname):
			_held_dirs[dname] = true
			for a in DIR_ACTIONS[dname]:
				_hold(a, true)
		elif not want and _held_dirs.has(dname):
			_held_dirs.erase(dname)
			for a in DIR_ACTIONS[dname]:
				_hold(a, false)


func _button_center(b: int) -> Vector2:
	var size := get_viewport_rect().size
	var off: Vector2 = _item(BUTTONS[b].name).get("pos", (BUTTONS[b].pos as Vector2) * _s())
	var r := _button_r(b)
	return (size - off).clamp(Vector2(r, r), size - Vector2(r, r))


func _button_at(pos: Vector2, reach: float) -> int:
	var best := -1
	var best_d := INF
	for i in BUTTONS.size():
		var d := pos.distance_to(_button_center(i))
		if d <= _button_r(i) * reach * 1.15 * float(Test.topt("reach")) and d < best_d:
			best = i
			best_d = d
	return best


func _press_button(b: int) -> void:
	if BUTTONS[b].name == "spin" and not Test.topt("spin_auto"):
		_spin_press()
		if Test.topt("haptics"):
			Input.vibrate_handheld(12)
		return
	for a in BUTTONS[b].actions:
		_hold(a, true)
	if Test.topt("haptics"):
		Input.vibrate_handheld(12)


func _release_button(b: int) -> void:
	if BUTTONS[b].name == "spin" and not Test.topt("spin_auto"):
		_spin_release()
		return
	for a in BUTTONS[b].actions:
		_hold(a, false)


func _is_button_held(b: int) -> bool:
	return _touch_button.values().has(b)


func _hold(action: String, on: bool) -> void:
	# Counted, so two touches holding the same action release it only when both lift
	var n: int = _held_actions.get(action, 0) + (1 if on else -1)
	if n <= 0:
		_held_actions.erase(action)
		_send(action, false)
	else:
		if not _held_actions.has(action):
			_send(action, true)
		_held_actions[action] = n


func _send(action: String, pressed: bool) -> void:
	if not InputMap.has_action(action):
		return
	var e := InputEventAction.new()
	e.action = action
	e.pressed = pressed
	e.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(e)
	# local co-op: the screen's buttons are Player 1's
	if InputMap.has_action("p1_" + action):
		var e1 := InputEventAction.new()
		e1.action = "p1_" + action
		e1.pressed = pressed
		e1.strength = e.strength
		Input.parse_input_event(e1)


func _release_all() -> void:
	if _spin_tap_end > 0.0:
		_spin_tap_end = 0.0
		_send("ui_accept", false)
	_spin_revving = false
	_spin_mashing = false
	_spin_down = false
	_spin_rev_queued = false
	_stick_dirs = {}
	for a in _held_actions.keys():
		_send(a, false)
	_held_actions.clear()
	_held_dirs.clear()
	_touch_button.clear()
	_stick_touch = -1
	_stick_vec = Vector2.ZERO


# Drawing
func _draw() -> void:
	var size := get_viewport_rect().size
	if edit_mode:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, EDIT_DIM))
	if Test.touch_style == 1:
		_draw_dpad()
	else:
		_draw_stick(size)
	_draw_buttons()
	if edit_mode and _sel != "":
		draw_arc(_edit_center(_sel), _edit_r(_sel) + 10.0, 0, TAU, 48, Color(1, 0.85, 0.1, 0.95), 5.0)


# The D-pad, drawn with the game's own arrow buttons
const DPAD_ART := {
	"left": ["res://misc/Left.png", "res://misc/Left2.png"],
	"right": ["res://misc/Right.png", "res://misc/Right2.png"],
	"up": ["res://Sprites/UI/TouchScreen/Up.png", "res://Sprites/UI/TouchScreen/Up2.png"],
	"down": ["res://misc/Down.png", "res://misc/Down2.png"],
}

func _draw_dpad() -> void:
	var c := _dpad_center()
	var active := _stick_touch != -1
	var dirs := {"right": Vector2.RIGHT, "left": Vector2.LEFT, "up": Vector2.UP, "down": Vector2.DOWN}
	var arm := _dpad_r() * 0.46      # each arrow button's half-size
	for dname in dirs:
		var v: Vector2 = dirs[dname]
		var held := _held_dirs.has(dname)
		var path: String = DPAD_ART[dname][1 if held else 0]
		if not _tex.has(path) and ResourceLoader.exists(path):
			_tex[path] = load(path)
		var t: Texture2D = _tex.get(path)
		if t == null:
			continue
		var a := OPACITY_PRESSED if held or active or edit_mode else _op_idle()
		var s := arm * 2.0 / float(maxi(t.get_width(), t.get_height())) * (0.92 if held else 1.0)
		var sz := Vector2(t.get_width(), t.get_height()) * s
		var at := c + v * _dpad_r() * 0.8
		draw_texture_rect(t, Rect2(at - sz / 2.0, sz), false, Color(1, 1, 1, a))


func _draw_stick(size: Vector2) -> void:
	# Stick: shows where your thumb is, or a faint resting stick in the corner
	var origin := _stick_origin if _stick_touch != -1 else _stick_rest()
	var a := OPACITY_PRESSED if _stick_touch != -1 else _op_idle() * 0.7
	if edit_mode:
		a = OPACITY_PRESSED
	var r := _stick_r()
	var k := r / STICK_RADIUS   # this stick's own scale
	draw_circle(origin, r, Color(0, 0, 0, 0.28 * a))
	draw_arc(origin, r, 0, TAU, 48, Color(1, 1, 1, 0.55 * a), 4.0)
	for i in 4:   # direction ticks
		var dir := Vector2.RIGHT.rotated(i * PI / 2.0)
		draw_line(origin + dir * (r - 18 * k), origin + dir * (r - 6 * k), Color(1, 1, 1, 0.5 * a), 4.0)
	var knob := origin + _stick_vec * r
	draw_circle(knob, 44.0 * k, Color(1, 1, 1, 0.8 * a))
	draw_arc(knob, 44.0 * k, 0, TAU, 32, Color(0.85, 0.08, 0.12, 0.9 * a), 5.0)


func _draw_buttons() -> void:
	for i in BUTTONS.size():
		var b: Dictionary = BUTTONS[i]
		var held := _is_button_held(i)
		var c := _button_center(i)
		var key: String = b.tex_on if (held and b.tex_on != "" and _tex.has(b.tex_on)) else b.tex
		var t: Texture2D = _tex.get(key)
		var op := OPACITY_PRESSED if held or edit_mode else _op_idle()
		var r := _button_r(i)
		if t:
			var s: float = r * 2.0 / float(max(t.get_width(), t.get_height())) * (0.92 if held else 1.0)
			var sz := Vector2(t.get_width(), t.get_height()) * s
			draw_texture_rect(t, Rect2(c - sz / 2.0, sz), false, Color(1, 1, 1, op))
		else:
			draw_circle(c, r, Color(0, 0, 0, 0.35 * op))
			draw_arc(c, r, 0, TAU, 40, Color(1, 1, 1, op), 4.0)


# Tap your character's picture
func _tapped_icon(pos: Vector2) -> bool:
	var icon := (_home.get_node_or_null("Sprite2Dicon") if is_instance_valid(_home) else null) as Sprite2D
	if icon == null or icon.texture == null or not icon.visible:
		return false
	var pc := get_tree().current_scene.find_child("PlayerController", true, false) if get_tree().current_scene else null
	if pc == null or pc.characters.size() <= 1 or pc.get("coop") != null:
		return false
	var half: Vector2 = icon.texture.get_size() * icon.global_scale.abs() * 0.5
	if not Rect2(icon.global_position - half, half * 2.0).grow(16.0).has_point(pos):
		return false
	var press := InputEventAction.new()
	press.action = "switch"
	press.pressed = true
	Input.parse_input_event(press)
	var lift := InputEventAction.new()
	lift.action = "switch"
	lift.pressed = false
	Input.parse_input_event.call_deferred(lift)
	# a little squash so you can tell it took
	var base := icon.scale
	var tw := icon.create_tween()
	tw.tween_property(icon, "scale", base * 0.85, 0.06)
	tw.tween_property(icon, "scale", base, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return true


# ---------------- EDIT LAYOUT ----------------
# Opened from Settings > Display. Drag a control to move it, pinch (or Bigger / Smaller) to resize
signal edit_done

const EDIT_DIM := 0.45        # darkens the game behind
const EDIT_GRAB := 1.3        # how far out a touch still grabs a control
const EDIT_STEP := 0.1        # Bigger / Smaller
var _sel := ""
var _touches := {}            # touch index -> position
var _drag_idx := -1
var _drag_off := Vector2.ZERO
var _pinch_d0 := 0.0
var _pinch_s0 := 1.0
var _bar: Control

func _start_editing() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	for b in BUTTONS:
		for key in ["tex", "tex_on"]:
			var path: String = b[key]
			if path != "" and ResourceLoader.exists(path) and not _tex.has(path):
				_tex[path] = load(path)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.75)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	for t in [["Smaller", func(): _bump(-EDIT_STEP)], ["Bigger", func(): _bump(EDIT_STEP)], ["Reset", _reset_layout], ["Done", _finish_editing]]:
		var b := Button.new()
		b.text = t[0]
		b.custom_minimum_size = Vector2(150, 60)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 24)
		b.pressed.connect(t[1])
		row.add_child(b)
	var hint := Label.new()
	hint.text = "Drag to move. Pinch or Bigger / Smaller to resize."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 20)
	box.add_child(hint)
	_bar = panel
	_place_bar.call_deferred()


func _place_bar() -> void:
	_bar.size = _bar.get_combined_minimum_size()
	_bar.position = Vector2((get_viewport_rect().size.x - _bar.size.x) * 0.5, 24)


func _edit_names() -> Array:
	var names := ["dpad" if Test.touch_style == 1 else "stick"]
	for b in BUTTONS:
		names.append(b.name)
	return names


func _button_index(n: String) -> int:
	for i in BUTTONS.size():
		if BUTTONS[i].name == n:
			return i
	return -1


func _edit_center(n: String) -> Vector2:
	if n == "stick":
		return _stick_rest()
	if n == "dpad":
		return _dpad_center()
	return _button_center(_button_index(n))


func _edit_r(n: String) -> float:
	if n == "stick":
		return _stick_r()
	if n == "dpad":
		return _dpad_r()
	return _button_r(_button_index(n))


func _edit_at(pos: Vector2) -> String:
	var best := ""
	var best_d := INF
	for n in _edit_names():
		var d := pos.distance_to(_edit_center(n))
		if d <= _edit_r(n) * EDIT_GRAB and d < best_d:
			best = n
			best_d = d
	return best


func _save_item(n: String, center: Vector2, s: float) -> void:
	var size := get_viewport_rect().size
	var r := _edit_r(n) / _item_s(n) * s
	center = center.clamp(Vector2(r, r), size - Vector2(r, r))   # stays on screen
	var pos := size - center   # buttons: from the bottom-right
	if n == "stick" or n == "dpad":
		pos = Vector2(center.x, size.y - center.y)   # from the bottom-left
	Test.touch_layout[n] = {"pos": pos, "s": s}


func _bump(step: float) -> void:
	if _sel == "":
		# nothing picked: everything together
		Test.touch_size = clampf(Test.touch_size + step, SIZE_MIN, 1.6)
		return
	_save_item(_sel, _edit_center(_sel), clampf(_item_s(_sel) + step, SIZE_MIN, SIZE_MAX))


func _reset_layout() -> void:
	Test.touch_layout = {}
	Test.touch_size = 1.0
	_sel = ""


func _finish_editing() -> void:
	Test.save_touch_layout()
	edit_done.emit()
	queue_free()


func _edit_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and _sel != "":
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_bump(EDIT_STEP * 0.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_bump(-EDIT_STEP * 0.5)
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_finish_editing()
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			if _touches.is_empty() and _bar and _bar.get_global_rect().has_point(event.position):
				return   # the buttons up top
			_touches[event.index] = event.position
			if _touches.size() == 1:
				_sel = _edit_at(event.position)
				_drag_idx = event.index if _sel != "" else -1
				if _sel != "":
					_drag_off = _edit_center(_sel) - event.position
			elif _touches.size() == 2 and _sel != "":
				var p: Array = _touches.values()
				_pinch_d0 = maxf((p[0] as Vector2).distance_to(p[1]), 1.0)
				_pinch_s0 = _item_s(_sel)
			get_viewport().set_input_as_handled()
		elif _touches.has(event.index):
			_touches.erase(event.index)
			_pinch_d0 = 0.0
			# the finger left over carries on dragging
			if _touches.size() == 1 and _sel != "":
				_drag_idx = _touches.keys()[0]
				_drag_off = _edit_center(_sel) - (_touches[_drag_idx] as Vector2)
			elif _touches.is_empty():
				_drag_idx = -1
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_touches[event.index] = event.position
		if _sel == "":
			return
		if _touches.size() >= 2 and _pinch_d0 > 0.0:
			var p: Array = _touches.values()
			var d := (p[0] as Vector2).distance_to(p[1])
			_save_item(_sel, _edit_center(_sel), clampf(_pinch_s0 * d / _pinch_d0, SIZE_MIN, SIZE_MAX))
		elif event.index == _drag_idx:
			_save_item(_sel, event.position + _drag_off, _item_s(_sel))
		get_viewport().set_input_as_handled()
