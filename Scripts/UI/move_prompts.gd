extends Control
# Move prompts, like Sonic Adventure 2's and Dragon Ball Xenoverse's

var controller: Node            # player_controller.gd
var _rows: Array = []           # [name, [actions], hold?] shown now
var _key := ""
var _device := "keys"           # "keys", "pad" or "touch"
var _box: VBoxContainer
var _over: HBoxContainer        # "Down + Trick" over your head when the trick finisher's ready
var _over_key := ""
var _over_in := 1.0             # 0 -> 1 as it fades in
# Stuck on a wall or slope: a quiet "Spin Dash  hold Down  tap Jump" over your head, so new players find out
var _stuck: HBoxContainer
var _stuck_key := ""
var _stuck_t := 0.0
var _stuck_left := 0.0
const STUCK_AFTER := 1.2        # pushing against something this long without getting anywhere
const STUCK_SHOW := 2.5         # stays up at least this long once it shows
const STUCK_SPEED := 80.0       # slower than this while holding a direction counts as stuck
# Loops and steep slopes: not fast enough to get round, so it shows straight away
const STEEP := 0.9              # how steep (radians from flat) counts
const STEEP_SPEED := 300.0      # slower than this up there and you're not making it
var _was_steep := false

const ROW_HEIGHT := 38
const SEE_THROUGH := 0.45       # how solid the prompts are
const FONT_SIZE := 20
const FROM_TOP := 0.30          # where the list starts, as a share of the screen height
const ON_LEFT := true           # down the left side (buttons first), or the right
const TOUCH_ART := {"ui_accept": "res://misc/JumpButton.png", "airspin": "res://misc/DashButton.png",
	"airup": "res://misc/DashButtonUp.png", "trick": "res://Sprites/UI/TouchScreen/trick.png"}
# Controller buttons by number, Xbox names
const PAD_NAMES := {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_BACK: "Back",
	JOY_BUTTON_START: "Start", JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
	JOY_BUTTON_DPAD_UP: "Up", JOY_BUTTON_DPAD_DOWN: "Down", JOY_BUTTON_DPAD_LEFT: "Left", JOY_BUTTON_DPAD_RIGHT: "Right"}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 4)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.modulate.a = SEE_THROUGH
	add_child(_box)
	_over = HBoxContainer.new()
	_over.add_theme_constant_override("separation", 3)
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.visible = false
	add_child(_over)
	_stuck = HBoxContainer.new()
	_stuck.add_theme_constant_override("separation", 6)
	_stuck.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stuck.visible = false
	add_child(_stuck)
	if Test.mobile:
		_device = "touch"


func _input(event: InputEvent) -> void:
	var was := _device
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		_device = "pad"
	elif event is InputEventKey:
		_device = "keys"
	elif event is InputEventScreenTouch:
		_device = "touch"
	if was != _device:
		_key = ""   # redraw with the other buttons


func _process(_delta: float) -> void:
	var p: Node = controller.get("current_character") if controller else null
	var on: bool = Test.display == null or Test.display.move_prompts
	visible = on and p != null and is_instance_valid(p) and not Pause.visible and not p.get("is_player_dead")
	if not visible:
		_stuck_t = 0.0
		_stuck_left = 0.0
		return
	_stuck_hint(p, _delta)
	var rows := _moves(p)
	var key := str(rows) + _device
	if key != _key:
		_key = key
		_rows = rows
		_rebuild()
	var vp := get_viewport_rect().size
	_box.position = Vector2(18 if ON_LEFT else vp.x - _box.size.x - 18, vp.y * FROM_TOP)
	_finisher_over(p)


# Over your head, when the trick finisher's ready
const OVER_HEAD := 78.0   # how far above the character

func _finisher_over(p: Node) -> void:
	var ready: bool = not p.is_on_floor() and not p.get("finished_in_air") and GlobalCanvasLayer.tricks >= 3 \
			and p.find_children("*", "", false, false).any(func(c): return c.scene_file_path.get_file().get_basename() == "trick")
	if ready and not _over.visible:
		# a quick fade in, nothing fancy
		_over_in = 0.0
		_over.scale = Vector2.ONE
		_over.create_tween().tween_property(self, "_over_in", 1.0, FADE)
	_over.visible = ready
	if not ready:
		return
	if _over_key != _device:
		_over_key = _device
		for c in _over.get_children():
			c.queue_free()
		_over.add_child(_glyph("ui_down"))
		var plus := Label.new()
		plus.text = "+"
		plus.add_theme_font_size_override("font_size", FONT_SIZE)
		plus.add_theme_color_override("font_outline_color", Color.BLACK)
		plus.add_theme_constant_override("outline_size", 4)
		_over.add_child(plus)
		_over.add_child(_glyph("trick"))
		_over.reset_size()
	var at: Vector2 = (p as CanvasItem).get_global_transform_with_canvas().origin
	_over.pivot_offset = Vector2(_over.size.x * 0.5, _over.size.y)
	_over.position = at - Vector2(_over.size.x * 0.5, OVER_HEAD + _over.size.y)
	_over.modulate.a = _over_in * SEE_THROUGH


func _stuck_hint(p: Node, delta: float) -> void:
	var speed := minf(absf(p.motion.x), p.get_real_velocity().length())   # what you're really moving at
	var pushing: bool = p.is_physics_processing() and p.is_on_floor() and int(p.get("direction")) != 0 and speed < STUCK_SPEED \
			and not p.get("is_spinningdash") and not p.get("ball") and not p.get("grinding")
	_stuck_t = _stuck_t + delta if pushing else 0.0
	if _stuck_t >= STUCK_AFTER:
		_stuck_left = STUCK_SHOW
	# Running up a loop or steep slope too slowly, or falling off one
	var angle := absf(wrapf(float(p.get("slopeangle") if p.get("slopeangle") != null else 0.0), -PI, PI))
	var going := signf(p.motion.x) if p.motion.x != 0.0 else float(int(p.get("direction")))
	var uphill: bool = going * wrapf(float(p.get("slopeangle")), -PI, PI) < 0.0 or angle > 2.0   # or upside down
	var steep: bool = p.is_on_floor() and angle > STEEP and uphill
	var spinning: bool = p.get("is_spinningdash") or p.get("ball")
	if not spinning and p.is_physics_processing():
		if steep and speed < STEEP_SPEED:
			_stuck_left = STUCK_SHOW
		elif _was_steep and not p.is_on_floor() and not p.get("is_jumping") and speed < STEEP_SPEED * 1.5:
			_stuck_left = STUCK_SHOW   # slid off
	_was_steep = steep
	_stuck_left -= delta
	if p.get("is_spinningdash") or p.get("ball"):
		_stuck_left = 0.0   # got it
	var show := _stuck_left > 0.0
	_stuck.visible = show
	if not show:
		return
	if _stuck_key != _device:
		_stuck_key = _device
		for c in _stuck.get_children():
			c.queue_free()
		var name := Label.new()
		name.text = "Spin Dash"
		name.add_theme_font_size_override("font_size", FONT_SIZE)
		name.add_theme_color_override("font_outline_color", Color.BLACK)
		name.add_theme_constant_override("outline_size", 4)
		_stuck.add_child(name)
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(12, 0)
		_stuck.add_child(gap)
		# hold Down, tap Jump (let go of Down to go)
		for part in ["hold", "ui_down", "tap", "ui_accept"]:
			if part.begins_with("ui_"):
				_stuck.add_child(_glyph(part))
				continue
			var word := Label.new()
			word.text = part
			word.add_theme_font_size_override("font_size", FONT_SIZE)
			word.add_theme_color_override("font_outline_color", Color.BLACK)
			word.add_theme_constant_override("outline_size", 4)
			_stuck.add_child(word)
		_stuck.reset_size()
	var at: Vector2 = (p as CanvasItem).get_global_transform_with_canvas().origin
	_stuck.pivot_offset = Vector2(_stuck.size.x * 0.5, _stuck.size.y)
	_stuck.position = at - Vector2(_stuck.size.x * 0.5, OVER_HEAD + _stuck.size.y)
	_stuck.modulate.a = clampf(_stuck_left / 0.3, 0.0, 1.0) * SEE_THROUGH   # as see-through as the other prompts


# What this character can do right now, without crowding the screen
func _moves(p: Node) -> Array:
	var has := {}
	for c in p.get_children():
		var path: String = c.scene_file_path
		if path != "" and c.has_method("action") and not (c.name in p.get("skip_abilities") if "skip_abilities" in p else false):
			has[path.get_file().get_basename()] = c
	var out: Array = []
	var meter: float = p.my_meter
	var down: bool = p.inp_pressed("ui_down")
	var up: bool = p.inp_pressed("ui_up")
	if p.get("hanging_on_wall"):
		out.append(["Wall Jump", ["ui_accept"], false])
		if has.has("wall_climb"):
			out.append(["Climb", ["ui_up"], true])
		return out
	# Up near a line of rings
	var light: bool = up and not down and p.has_method("light_dash_ready") and p.light_dash_ready()
	if p.is_on_floor():
		if light:
			out.append(["Light Speed Dash", ["trick"], false])   # up's already held
			return out
		if down:
			out.append(["Spin Dash", ["ui_accept"], false])   # down's already held
		elif up and has.has("peelout") and absf(p.motion.x) < 1.0:
			out.append(["Peel Out", ["ui_accept"], false])
		elif up and has.has("meter_charge") and absf(p.motion.x) < 1.0:
			out.append(["Charge Meter", ["ui_accept"], true])   # hold it
		elif absf(p.motion.x) > 300.0 and has.has("ground_boost") and meter >= _cost(has.ground_boost) and not p.get("is_boosting"):
			out.append(["Boost", ["airspin"], true])   # running: you could boost
		return out
	# In the air
	if down:
		if has.has("stomp") and p.can_stomp:
			out.append(["Stomp", ["airspin"], false])
		if has.has("trick") and not p.flying and GlobalCanvasLayer.tricks >= 3:
			out.append(["Trick Finisher", ["trick"], false])
		return out
	if up:
		if light:
			out.append(["Light Speed Dash", ["trick"], false])
			return out
		var up_move = has.get("airup", has.get("airspinup"))
		if up_move and meter >= _cost(up_move) and not p.flying:
			out.append(["Up Boost", ["airspin"], false])
		if not p.get("is_super") and not p.is_in_group("super_form") and (Test.chaos_emeralds >= Test.SUPER_EMERALDS or (Test.super_start and p.get_meta("character_id", "") == "Sonic")) and p.my_rings >= Test.SUPER_RINGS:
			out.append(["Hyper" if Test.super_emeralds >= Test.SUPER_EMERALDS else "Super", ["trick"], false])
		return out
	# The jump button's move
	var homing = has.get("homing_attack")
	if homing and homing.has_method("has_target") and homing.has_target():
		out.append(["Homing Attack", ["ui_accept"], false])
	elif has.has("flick") and p.can_dash:
		out.append(["Air Dash", ["ui_accept"], false])
	elif has.has("fly") and (p.flying or p.can_dash):
		out.append(["Fly Up" if p.flying else "Fly", ["ui_accept"], p.flying])
	elif (has.has("glide") or has.has("hover")) and not p.flying:
		out.append(["Glide" if has.has("glide") else "Hover", ["ui_accept"], true])
	# The boost button's move
	if has.has("airspin") and meter >= _cost(has.airspin):
		out.append(["Air Boost", ["airspin"], false])
	elif has.has("swipe_attack") and not p.swipe:
		out.append(["Swipe", ["airspin"], false])
	if has.has("trick") and not p.flying:
		out.append(["Trick", ["trick"], false])
	return out


func _cost(ability: Node) -> float:
	return Test.meter_cost(ability.get("meter_cost")) if "meter_cost" in ability else 0.0


# The list changed
const FADE := 0.1
var _shown := {}             # row key -> its holder

func _rebuild() -> void:
	var keys: Array = []
	for r in _rows:
		keys.append(str(r) + _device)
	for k in _shown.keys():
		if not k in keys:
			_leave(_shown[k])
			_shown.erase(k)
	var at := 0
	for i in _rows.size():
		var k: String = keys[i]
		if not _shown.has(k):
			var r: Array = _rows[i]
			var holder := Control.new()
			holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
			holder.size_flags_horizontal = Control.SIZE_SHRINK_END
			var bar := _row(r[0], r[1], r[2])
			holder.add_child(bar)
			_box.add_child(holder)
			var want := bar.get_combined_minimum_size()
			bar.size = want
			holder.custom_minimum_size = want
			_enter(bar)
			_shown[k] = holder
		_box.move_child(_shown[k], at)
		at += 1


func _enter(bar: Control) -> void:
	bar.modulate.a = 0.0
	bar.create_tween().tween_property(bar, "modulate:a", 1.0, FADE)


func _leave(holder: Control) -> void:
	if not is_instance_valid(holder):
		return
	var tw := holder.create_tween()
	tw.tween_property(holder, "modulate:a", 0.0, FADE)
	tw.chain().tween_callback(holder.queue_free)


# One prompt: the move's name on a bar like the menu's, then its buttons
func _row(text: String, actions: Array, hold: bool) -> Control:
	var bar := PanelContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color(RushTheme.BLACK, RushTheme.BAR_ALPHA)
	st.border_color = RushTheme.GREY
	st.set_border_width_all(1)
	st.anti_aliasing = false
	st.content_margin_left = 6 if ON_LEFT else 14
	st.content_margin_right = 14 if ON_LEFT else 6
	st.content_margin_top = 2
	st.content_margin_bottom = 2
	bar.add_theme_stylebox_override("panel", st)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_BEGIN if ON_LEFT else BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(row)
	var l := Label.new()
	l.text = text + ("  (hold)" if hold else "")
	l.add_theme_font_size_override("font_size", FONT_SIZE)
	l.add_theme_color_override("font_color", RushTheme.WHITE)
	l.add_theme_color_override("font_outline_color", RushTheme.INK)
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	for i in actions.size():
		if i > 0:
			var plus := Label.new()
			plus.text = "+"
			plus.add_theme_font_size_override("font_size", FONT_SIZE)
			plus.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(plus)
		row.add_child(_glyph(str(actions[i])))
	if ON_LEFT:
		row.move_child(l, -1)
	return bar


# The button for an action
func _glyph(action: String) -> Control:
	if _device == "touch":
		if TOUCH_ART.has(action) and ResourceLoader.exists(TOUCH_ART[action]):
			var tr := TextureRect.new()
			tr.texture = load(TOUCH_ART[action])
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(ROW_HEIGHT - 4, ROW_HEIGHT - 4)
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			return tr
		return _cap({"ui_up": "Up", "ui_down": "Down", "switch": "Switch", "trick": "Trick", "airspin": "Boost", "ui_accept": "Jump"}.get(action, action))
	if _device == "pad":
		var n := _pad_name(action)
		return _cap(n)
	return _cap(_key_name(action))


# A button, white like the menu
func _cap(text: String) -> Control:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = RushTheme.WHITE
	st.border_color = RushTheme.INK
	st.set_border_width_all(1)
	st.anti_aliasing = false
	st.content_margin_left = 8
	st.content_margin_right = 8
	p.add_theme_stylebox_override("panel", st)
	p.custom_minimum_size = Vector2(ROW_HEIGHT - 6, ROW_HEIGHT - 6)
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", FONT_SIZE - 2)
	l.add_theme_color_override("font_color", RushTheme.INK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return p


func _events(action: String) -> Array:
	var prefix: String = controller.current_character.get("input_prefix") if controller and controller.current_character else ""
	var name := prefix + action if InputMap.has_action(prefix + action) else action
	return InputMap.action_get_events(name) if InputMap.has_action(name) else []


func _key_name(action: String) -> String:
	for e in _events(action):
		if e is InputEventKey:
			var code: int = e.physical_keycode if e.physical_keycode != 0 else e.keycode
			if code in [KEY_ENTER, KEY_KP_ENTER]:
				continue   # Enter works too, but isn't the one to show
			return OS.get_keycode_string(code)
	return action


func _pad_name(action: String) -> String:
	for e in _events(action):
		if e is InputEventJoypadButton and PAD_NAMES.has(e.button_index):
			return PAD_NAMES[e.button_index]
	for e in _events(action):
		if e is InputEventJoypadMotion:
			match e.axis:
				JOY_AXIS_TRIGGER_RIGHT: return "RT"
				JOY_AXIS_TRIGGER_LEFT: return "LT"
				JOY_AXIS_LEFT_Y: return "Up" if e.axis_value < 0 else "Down"
				JOY_AXIS_LEFT_X: return "Left" if e.axis_value < 0 else "Right"
	return action
