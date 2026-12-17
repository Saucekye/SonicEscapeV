extends CanvasLayer
# Online text chat

const OPEN_KEY := KEY_T
const SHOW_FOR := 10.0          # seconds a message stays before it fades
const MOST := 7                 # lines on screen at once
const FONT := preload("res://Fonts/diest64.ttf")

var _log: VBoxContainer
var _edit: LineEdit
var _stashed := {}              # while typing: action -> its keyboard events, put back after


func _ready() -> void:
	layer = 105   # over the game, under the pause menu
	process_mode = Node.PROCESS_MODE_ALWAYS
	_log = VBoxContainer.new()
	_log.alignment = BoxContainer.ALIGNMENT_END
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.add_theme_constant_override("separation", 2)
	add_child(_log)
	_edit = LineEdit.new()
	_edit.max_length = Net.CHAT_LENGTH
	_edit.add_theme_font_override("font", FONT)
	_edit.add_theme_font_size_override("font_size", 22)
	_edit.visible = false
	_edit.text_submitted.connect(_send)
	add_child(_edit)
	Net.chat_received.connect(_add)
	get_viewport().size_changed.connect(_place)
	_place()


func _place() -> void:
	var view := get_viewport().get_visible_rect().size
	_log.position = Vector2(24, view.y - 330)
	_log.size = Vector2(minf(720.0, view.x - 48.0), 260)
	_edit.position = Vector2(24, view.y - 62)
	_edit.size = Vector2(minf(720.0, view.x - 48.0), 44)


func _process(_delta: float) -> void:
	if _edit.visible and Net.room_code == "":
		_close()   # left the room mid-sentence


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if _edit.visible:
		if event.keycode == KEY_ESCAPE:
			_close()
			get_viewport().set_input_as_handled()
		return
	if event.keycode != OPEN_KEY or Net.room_code == "" or Test.mobile:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return   # typing a room code or an address
	get_viewport().set_input_as_handled()
	_open()


# Open the text box
func open() -> void:
	if Net.room_code != "" and not _edit.visible:
		_open()


func _open() -> void:
	_hold_keys(true)
	_edit.text = ""
	_edit.visible = true
	_edit.grab_focus()


func _close() -> void:
	_edit.visible = false
	_edit.release_focus()
	_hold_keys(false)


func _send(text: String) -> void:
	Net.say(text)
	_close()


# While you type, letters mustn't jump, dash or walk
func _hold_keys(on: bool) -> void:
	if on:
		for action in InputMap.get_actions():
			if String(action).begins_with("ui_text"):
				continue
			var keys := InputMap.action_get_events(action).filter(func(e): return e is InputEventKey)
			if keys.is_empty():
				continue
			_stashed[action] = keys
			for e in keys:
				InputMap.action_erase_event(action, e)
		for action in _stashed:
			Input.action_release(action)
	else:
		for action in _stashed:
			if InputMap.has_action(action):
				for e in _stashed[action]:
					InputMap.action_add_event(action, e)
		_stashed.clear()


func _add(id: int, text: String) -> void:
	var line := RichTextLabel.new()
	line.bbcode_enabled = true
	line.fit_content = true
	line.scroll_active = false
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_font_override("normal_font", FONT)
	line.add_theme_font_size_override("normal_font_size", 22)
	line.add_theme_color_override("font_outline_color", Color.BLACK)
	line.add_theme_constant_override("outline_size", 6)
	var col: Color = Net.TAG_COLORS[clampi(id - 1, 0, Net.TAG_COLORS.size() - 1)]
	line.text = "[color=#%s]%dP[/color]  %s" % [col.to_html(false), id, text.replace("[", "[lb]")]
	_log.add_child(line)
	while _log.get_child_count() > MOST:
		_log.get_child(0).free()
	var t := line.create_tween()
	t.tween_interval(SHOW_FOR)
	t.tween_property(line, "modulate:a", 0.0, 1.5)
	t.tween_callback(line.queue_free)
