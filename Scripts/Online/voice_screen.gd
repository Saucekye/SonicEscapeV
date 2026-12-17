extends CanvasLayer
# MIC & SPEAKERS screen

signal closed

const METER_FULL := 0.25         # mic level that fills the meter

var _mic_pick: OptionButton
var _out_pick: OptionButton
var _meter: ProgressBar
var _first: Control
var _test_mic: AudioStreamPlayer   # listening for the meter while this screen is open


static func open(parent: Node) -> Node:
	var s = load("res://Scripts/Online/voice_screen.gd").new()
	parent.add_child(s)
	return s


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.92)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	var page := VBoxContainer.new()
	page.set_anchors_preset(Control.PRESET_CENTER)
	page.custom_minimum_size = Vector2(760, 0)
	page.add_theme_constant_override("separation", 18)
	root.add_child(page)

	var title := Label.new()
	title.text = "MIC & SPEAKERS"
	title.add_theme_font_size_override("font_size", 40)
	page.add_child(title)

	_mic_pick = _devices(page, "Microphone", AudioServer.get_input_device_list(), AudioServer.input_device,
			func(name: String) -> void: Test.save_audio_device("input", name))
	_meter = ProgressBar.new()
	_meter.show_percentage = false
	_meter.max_value = 1.0
	_meter.custom_minimum_size = Vector2(0, 18)
	page.add_child(_meter)
	_slider(page, "Mic Volume", Test.mic_volume, func(v: float) -> void: Test.save_voice_level("mic_volume", v))
	_out_pick = _devices(page, "Speakers", AudioServer.get_output_device_list(), AudioServer.output_device,
			func(name: String) -> void: Test.save_audio_device("output", name))
	_slider(page, "Voices Volume", Test.voices_volume, func(v: float) -> void: Test.save_voice_level("voices_volume", v))

	var back := Button.new()
	back.text = "Back"
	back.focus_mode = Control.FOCUS_ALL
	back.pressed.connect(_close)
	page.add_child(back)

	await get_tree().process_frame
	page.position = (root.size - page.size) * 0.5
	_first.grab_focus()
	_listen()


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = 260
	return l


# A row picking one of the devices
func _devices(page: Control, title: String, names: PackedStringArray, current: String, pick: Callable) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_child(_label(title))
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_ALL
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.fit_to_longest_item = false
	opt.clip_text = true
	for n in names:
		opt.add_item(n)
		if n == current:
			opt.select(opt.item_count - 1)
	opt.item_selected.connect(func(i: int) -> void: pick.call(opt.get_item_text(i)))
	row.add_child(opt)
	page.add_child(row)
	if _first == null:
		_first = opt
	return opt


func _slider(page: Control, title: String, value: float, changed: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_child(_label(title))
	var s := HSlider.new()
	s.focus_mode = Control.FOCUS_ALL
	s.min_value = 0.0
	s.max_value = 2.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var shown := Label.new()
	shown.custom_minimum_size.x = 90
	shown.text = "%d%%" % roundi(value * 100.0)
	s.value_changed.connect(func(v: float) -> void:
		shown.text = "%d%%" % roundi(v * 100.0)
		changed.call(v))
	row.add_child(s)
	row.add_child(shown)
	page.add_child(row)


# While this screen is open the mic runs
func _listen() -> void:
	if Net.voice and Net.voice.has_method("mic_level"):
		Net.voice.start_meter()


func _process(_delta: float) -> void:
	if Net.voice and Net.voice.has_method("mic_level"):
		_meter.value = clampf(Net.voice.mic_level() * Test.mic_volume / METER_FULL, 0.0, 1.0)


func _input(event: InputEvent) -> void:
	var back: bool = event.is_action_pressed("ui_cancel") \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B)
	if back:
		for o in [_mic_pick, _out_pick]:
			if o.get_popup().visible:
				return
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	if Net.voice and Net.voice.has_method("stop_meter"):
		Net.voice.stop_meter()
	closed.emit()
	queue_free()
