extends CanvasLayer

signal resume_game

var camera = null
var current_scene = ""

# PHONES: the menu bigger, and the game dimmed behind it so it's easy to read
const MOBILE_MENU_SCALE := 1.6   # times the menu's size on a computer
const MOBILE_DIM := 0.82         # how dark the game goes behind the menu
const MOBILE_ROW_GAP := 12       # more room between settings rows, for thumbs
var _dim: ColorRect
var _gap_for_mobile := false

func _ready():
	_dim = ColorRect.new()
	_dim.name = "MobileDim"
	_dim.color = Color(0, 0, 0, MOBILE_DIM)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.visible = false
	add_child(_dim)
	move_child(_dim, 0)   # behind the menu
	Test.add_version_label(self)   # shows with the pause menu
	_add_restart_run()
	# Initially hidden
	visible = false
	
	# Set up focus mode for all buttons
	_setup_button_focus()
	_add_zoom_setting()
	_add_song_picker()
	_apply_rush_style()
	_load_saved_settings.call_deferred()
	# The moves of whoever you're playing as, beside the pause menu
	_moves_card = preload("res://Scripts/Menu/ability_card.gd").new()
	_moves_card.name = "MovesCard"
	add_child(_moves_card)
	_moves_card.setup_pause()
	# Every sound follows the Music / SFX sliders
	get_tree().node_added.connect(_route_audio)
	for n in get_tree().root.find_children("*", "", true, false):
		_route_audio(n)
	_add_character_picker.call_deferred()

func _apply_rush_style():
	# Bold slanted Rush/XG-style buttons, sliders and labels
	var rush_theme = preload("res://Scripts/UI/rush_theme.gd")
	$Panel.theme = rush_theme.build()
	# Dim the game behind the menus
	if not $Panel.has_node("Backdrop"):
		var backdrop := ColorRect.new()
		backdrop.name = "Backdrop"
		backdrop.color = Color(rush_theme.BLACK, 0.6)
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.position = Vector2(-4000, -4000)
		backdrop.size = Vector2(8000, 8000)
		$Panel.add_child(backdrop)
		$Panel.move_child(backdrop, 0)
	# A little more room between buttons so the slanted shapes don't touch
	for box in ["Menu", "Settings", "Keybind"]:
		if $Panel.has_node(box):
			$Panel.get_node(box).add_theme_constant_override("separation", 6)

func _add_zoom_setting():
	# Zoom option, built here so the scene file doesn't need editing
	var settings = get_node_or_null("Panel/Settings")
	if settings == null or settings.has_node("ZoomBox"):
		return
	var row := HBoxContainer.new()
	row.name = "ZoomBox"
	var label := Label.new()
	label.text = "Zoom"
	row.add_child(label)
	var picker := OptionButton.new()
	picker.name = "Zoom"
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.focus_mode = Control.FOCUS_ALL
	for option in ["Wide", "Close", "Closest"]:
		picker.add_item(option)
	picker.select(Test.zoom_level)
	picker.item_selected.connect(func(index):
		Test.zoom_level = index
		Test.zoom_chosen = true)
	settings.visibility_changed.connect(func(): picker.select(Test.zoom_level))
	row.add_child(picker)
	settings.add_child(row)
	# Music widget always on screen, or only as a brief card
	var mw_row := HBoxContainer.new()
	mw_row.name = "MusicWidgetBox"
	var mw_label := Label.new()
	mw_label.text = "Music Box"
	mw_row.add_child(mw_label)
	var mw_toggle := CheckButton.new()
	mw_toggle.focus_mode = Control.FOCUS_ALL
	mw_toggle.button_pressed = Test.music_widget_always
	mw_toggle.toggled.connect(func(on): Test.music_widget_always = on)
	mw_row.add_child(mw_toggle)
	settings.add_child(mw_row)
	# CRT on/off
	var crt_row := HBoxContainer.new()
	crt_row.name = "CRTBox"
	var crt_label := Label.new()
	crt_label.text = "CRT"
	crt_row.add_child(crt_label)
	var crt_toggle := CheckButton.new()
	crt_toggle.focus_mode = Control.FOCUS_ALL
	crt_toggle.button_pressed = Test.crt_enabled
	crt_toggle.toggled.connect(func(on): Test.crt_enabled = on)
	crt_row.add_child(crt_toggle)
	settings.add_child(crt_row)
	# Sonic.exe on/off
	var js_row := HBoxContainer.new()
	js_row.name = "JumpscareBox"
	var js_label := Label.new()
	js_label.text = "Jumpscares"
	js_row.add_child(js_label)
	var js_toggle := CheckButton.new()
	js_toggle.focus_mode = Control.FOCUS_ALL
	js_toggle.button_pressed = Test.jumpscares
	js_toggle.toggled.connect(func(on):
		Test.jumpscares = on
		Test.save_setting("jumpscares", on))
	js_row.add_child(js_toggle)
	settings.add_child(js_row)
	# Touch controls
	var tc_row := HBoxContainer.new()
	tc_row.name = "TouchBox"
	var tc_label := Label.new()
	tc_label.text = "Touch"
	tc_row.add_child(tc_label)
	var tc_picker := OptionButton.new()
	tc_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tc_picker.focus_mode = Control.FOCUS_ALL
	for option in ["Thumbstick", "D-Pad"]:
		tc_picker.add_item(option)
	tc_picker.select(Test.touch_style)
	tc_picker.item_selected.connect(func(index): Test.save_touch_style(index))
	tc_row.add_child(tc_picker)
	tc_row.visible = Test.mobile
	settings.add_child(tc_row)
	settings.visibility_changed.connect(func(): tc_row.visible = Test.mobile)
	# How big the touch controls are, all together
	var ts_row := HBoxContainer.new()
	ts_row.name = "TouchSizeBox"
	var ts_label := Label.new()
	ts_label.text = "Touch Size"
	ts_row.add_child(ts_label)
	var ts_slider := HSlider.new()
	ts_slider.min_value = TOUCH_SIZE_MIN
	ts_slider.max_value = TOUCH_SIZE_MAX
	ts_slider.step = 0.05
	ts_slider.value = Test.touch_size
	ts_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ts_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ts_slider.focus_mode = Control.FOCUS_ALL
	ts_slider.value_changed.connect(func(v):
		Test.touch_size = v
		Test.save_touch_layout())
	ts_row.add_child(ts_slider)
	settings.add_child(ts_row)
	settings.visibility_changed.connect(func(): ts_slider.set_value_no_signal(Test.touch_size))
	# Move and resize each control
	var te_btn := Button.new()
	te_btn.name = "TouchEditBox"
	te_btn.text = "Edit Touch Layout"
	te_btn.focus_mode = Control.FOCUS_ALL
	te_btn.pressed.connect(_edit_touch_layout)
	settings.add_child(te_btn)
	# How moving feels
	_touch_slider(settings, "TouchSensBox", "Stick Sensitivity", "stick_sens", 0.0, 1.0)
	_touch_slider(settings, "TouchDownBox", "Up / Down Sensitivity", "down_sens", 0.0, 1.0)
	_touch_toggle(settings, "TouchFixedBox", "Fixed Stick", "fixed_stick")
	_touch_toggle(settings, "TouchDiagBox", "D-Pad Diagonals", "diagonals")
	_touch_slider(settings, "TouchReachBox", "Button Hit Area", "reach", 0.8, 1.6)
	_touch_slider(settings, "TouchOpacityBox", "Button Opacity", "opacity", 0.1, 0.9)
	_touch_toggle(settings, "TouchSpinBox", "Auto Spindash", "spin_auto")
	_touch_toggle(settings, "TouchBoostBox", "Hold Boost", "boost_hold")
	_touch_toggle(settings, "TouchHapticsBox", "Vibration", "haptics")
	_touch_slider(settings, "TouchLookBox", "Look Sensitivity", "look_sens", 0.3, 2.5)
	var tr_btn := Button.new()
	tr_btn.name = "TouchResetBox"
	tr_btn.text = "Reset Touch Settings"
	tr_btn.focus_mode = Control.FOCUS_ALL
	tr_btn.pressed.connect(func():
		Test.touch_opts = {}
		Test.touch_layout = {}
		Test.touch_size = 1.0
		Test.save_touch_layout()
		ts_slider.set_value_no_signal(Test.touch_size)
		for f in _touch_refresh:
			f.call())
	settings.add_child(tr_btn)
	settings.visibility_changed.connect(func():
		for f in _touch_refresh:
			f.call())
	# Local co-op: the second character picked is Player 2
	var co_row := HBoxContainer.new()
	co_row.name = "CoopBox"
	var co_label := Label.new()
	co_label.text = "Co-op"
	co_row.add_child(co_label)
	var co_toggle := CheckButton.new()
	co_toggle.focus_mode = Control.FOCUS_ALL
	co_toggle.button_pressed = Test.coop_enabled
	co_toggle.toggled.connect(func(on): Test.save_coop(on))
	co_row.add_child(co_toggle)
	settings.add_child(co_row)
	# Co-op: boosting into your partner steals a few of their rings
	var rs_row := HBoxContainer.new()
	rs_row.name = "RingStealBox"
	var rs_label := Label.new()
	rs_label.text = "Co-op Ring Steal"
	rs_row.add_child(rs_label)
	var rs_toggle := CheckButton.new()
	rs_toggle.focus_mode = Control.FOCUS_ALL
	rs_toggle.button_pressed = Test.coop_ring_steal
	rs_toggle.toggled.connect(func(on): Test.save_coop_ring_steal(on))
	rs_row.add_child(rs_toggle)
	settings.add_child(rs_row)
	# Salvage from above instead of first person
	var td_row := HBoxContainer.new()
	td_row.name = "TopDownBox"
	var td_label := Label.new()
	td_label.text = "Salvage Top-Down"
	td_row.add_child(td_label)
	var td_toggle := CheckButton.new()
	td_toggle.focus_mode = Control.FOCUS_ALL
	td_toggle.button_pressed = Test.salvage_top_down
	td_toggle.toggled.connect(func(on):
		Test.save_top_down(on)
		var here := get_tree().current_scene
		if here and here.has_method("set_top_down"):
			here.set_top_down(on))   # straight away, not next visit
	td_row.add_child(td_toggle)
	settings.add_child(td_row)
	# Window, resolution, brightness, look sensitivity
	var ls_row := Button.new()
	ls_row.name = "DisplayControls"
	ls_row.text = "Display & Controls"
	ls_row.focus_mode = Control.FOCUS_ALL
	ls_row.pressed.connect(_open_display_screen)
	settings.add_child(ls_row)
	# Proximity voice chat
	var vc_row := HBoxContainer.new()
	vc_row.name = "VoiceBox"
	var vc_label := Label.new()
	vc_label.text = "Voice Chat"
	vc_row.add_child(vc_label)
	var vc_pick := OptionButton.new()
	vc_pick.focus_mode = Control.FOCUS_ALL
	for item in ["Off", "Open Mic", "Push to Talk (V)"]:
		vc_pick.add_item(item)
	vc_pick.select(clampi(Test.voice_mode, 0, 2))
	vc_pick.item_selected.connect(func(i): Test.save_voice_mode(i))
	vc_row.add_child(vc_pick)
	settings.add_child(vc_row)
	# Which mic and speakers, and how loud
	var mic_btn := Button.new()
	mic_btn.name = "MicSpeakers"
	mic_btn.text = "Mic & Speakers"
	mic_btn.focus_mode = Control.FOCUS_ALL
	mic_btn.pressed.connect(_open_voice_screen)
	settings.add_child(mic_btn)
	# Your own music and playlists
	var music_btn := Button.new()
	music_btn.name = "MusicPlaylists"
	music_btn.text = "Music Playlists"
	music_btn.focus_mode = Control.FOCUS_ALL
	music_btn.pressed.connect(_open_music_screen)
	settings.add_child(music_btn)
	# Download your save / load one
	var save_btn := Button.new()
	save_btn.name = "SaveFile"
	save_btn.text = "Save File"
	save_btn.focus_mode = Control.FOCUS_ALL
	save_btn.pressed.connect(_open_save_screen)
	settings.add_child(save_btn)
	# Sit just above the Keybind button, under the other settings rows
	var keybind = settings.get_node_or_null("Keybind")
	if keybind:
		settings.move_child(row, keybind.get_index())
		settings.move_child(mw_row, keybind.get_index())
		settings.move_child(crt_row, keybind.get_index())
		settings.move_child(tc_row, keybind.get_index())
		settings.move_child(co_row, keybind.get_index())
		settings.move_child(td_row, keybind.get_index())
		settings.move_child(ls_row, keybind.get_index())
		settings.move_child(vc_row, keybind.get_index())
		settings.move_child(mic_btn, keybind.get_index())
		settings.move_child(music_btn, keybind.get_index())
		settings.move_child(save_btn, keybind.get_index())
	_organize_settings(settings)


# SETTINGS TABS: Sound / Display / Game / Online along the top, one page showing at a time
const SETTING_TABS := [
	["Sound", ["HBoxContainer0", "HBoxContainer", "HBoxContainer2", "MusicWidgetBox", "MusicPlaylists"]],
	["Display", ["ZoomBox", "CRTBox", "TetoBox", "DisplayControls"]],
	["Game", ["JumpscareBox", "SpiderBox", "CoopBox", "TopDownBox", "Keybind", "SaveFile"]],
	["Online", ["VoiceBox", "MicSpeakers"]],
	# phones only
	["Buttons", ["TouchBox", "TouchSizeBox", "TouchEditBox", "TouchOpacityBox", "TouchReachBox", "TouchHapticsBox", "TouchResetBox"]],
	["Moving", ["TouchSensBox", "TouchDownBox", "TouchFixedBox", "TouchDiagBox", "TouchSpinBox", "TouchBoostBox", "TouchLookBox"]],
]
const TOUCH_TAB := 4   # this tab and the ones after it are phones only
const TAB_GAP := 18   # space under the tabs
const TAB_DIM := 0.45  # the other tabs, faded
var _tab := 0
var _tab_buttons: Array = []
var _kept_hidden := {}   # rows that are off whatever tab (the Spider's)

func _organize_settings(settings: VBoxContainer) -> void:
	for t in SETTING_TABS:
		for row_name in t[1]:
			var row := settings.get_node_or_null(row_name) as Control
			if row and not row.visible and not row_name.begins_with("Touch"):
				_kept_hidden[row_name] = true
	# the tabs
	var bar := HBoxContainer.new()
	bar.name = "Tabs"
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	for i in SETTING_TABS.size():
		var b := Button.new()
		b.text = SETTING_TABS[i][0]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_ALL
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_show_tab.bind(i))
		b.focus_entered.connect(_show_tab.bind(i))   # left/right along the tabs flips pages
		bar.add_child(b)
		_tab_buttons.append(b)
	settings.add_child(bar)
	settings.move_child(bar, 0)
	var gap := Control.new()
	gap.custom_minimum_size.y = TAB_GAP
	settings.add_child(gap)
	settings.move_child(gap, 1)
	# Back stays at the bottom whatever page you're on
	var push := Control.new()
	push.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings.add_child(push)
	var back := settings.get_node_or_null("Back")
	for t in SETTING_TABS:   # each page's rows in this order, then the gap and Back
		for row_name in t[1]:
			var row := settings.get_node_or_null(row_name)
			if row:
				settings.move_child(row, -1)
	settings.move_child(push, -1)
	if back:
		settings.move_child(back, -1)
	_show_tab(0)
	settings.visibility_changed.connect(func():
		if settings.is_visible_in_tree() and not _lined_up:
			_line_up(settings)
		_show_tab(_tab))   # after the Touch row sorts itself


# Measured once it's on screen with its real font
var _lined_up := false

func _line_up(settings: VBoxContainer) -> void:
	_lined_up = true
	var was := _tab
	# labels all the same width so the sliders and switches line up
	var widest := 0.0
	for row in settings.get_children():
		if row is HBoxContainer and row.get_child_count() and row.get_child(0) is Label:
			widest = maxf(widest, row.get_child(0).get_combined_minimum_size().x)
	for row in settings.get_children():
		if row is HBoxContainer and row.get_child_count() > 1 and row.get_child(0) is Label:
			row.get_child(0).custom_minimum_size.x = widest + 24
			var c: Control = row.get_child(1)
			if c is OptionButton or c is Slider:
				c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# big enough for the biggest page, so it doesn't jump about
	var biggest := Vector2.ZERO
	for i in SETTING_TABS.size():
		_show_tab(i)
		biggest = biggest.max(settings.get_combined_minimum_size())
	settings.custom_minimum_size = biggest
	_show_tab(was)


func _show_tab(i: int) -> void:
	if i >= TOUCH_TAB and not Test.mobile:
		i = 0
	for t in range(TOUCH_TAB, _tab_buttons.size()):
		_tab_buttons[t].visible = Test.mobile
	_tab = i
	var settings := get_node_or_null("Panel/Settings")
	if settings == null:
		return
	for t in SETTING_TABS.size():
		for row_name in SETTING_TABS[t][1]:
			var row := settings.get_node_or_null(row_name) as Control
			if row:
				row.visible = t == i and not _kept_hidden.has(row_name) and (not row_name.begins_with("Touch") or Test.mobile)
	# up from the top row goes to this page's tab, down from the tab to the top row
	var first: Control = null
	for row in settings.get_children():
		if row.visible and row is Button and row.get_parent() == settings:
			first = row; break
		if row.visible and row is HBoxContainer and row.name != "Tabs" and row.get_child_count() > 1:
			first = row.get_child(1); break
	if first and i < _tab_buttons.size():
		first.focus_neighbor_top = first.get_path_to(_tab_buttons[i])
		_tab_buttons[i].focus_neighbor_bottom = _tab_buttons[i].get_path_to(first)
	for k in _tab_buttons.size():
		_tab_buttons[k].set_pressed_no_signal(k == i)
		_tab_buttons[k].modulate.a = 1.0 if k == i else TAB_DIM   # the page you're on stands out

# Touch tab rows: a slider or a switch for one of Test.touch_opts
var _touch_refresh: Array = []   # puts each row back to the saved value

func _touch_slider(settings: Control, row_name: String, text: String, key: String, lo: float, hi: float) -> void:
	var row := HBoxContainer.new()
	row.name = row_name
	var label := Label.new()
	label.text = text
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = 0.05
	slider.value = float(Test.topt(key))
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_ALL
	slider.value_changed.connect(func(v): Test.set_topt(key, v))
	row.add_child(slider)
	settings.add_child(row)
	_touch_refresh.append(func(): slider.set_value_no_signal(float(Test.topt(key))))


func _touch_toggle(settings: Control, row_name: String, text: String, key: String) -> void:
	var row := HBoxContainer.new()
	row.name = row_name
	var label := Label.new()
	label.text = text
	row.add_child(label)
	var toggle := CheckButton.new()
	toggle.focus_mode = Control.FOCUS_ALL
	toggle.button_pressed = bool(Test.topt(key))
	toggle.toggled.connect(func(on): Test.set_topt(key, on))
	row.add_child(toggle)
	settings.add_child(row)
	_touch_refresh.append(func(): toggle.set_pressed_no_signal(bool(Test.topt(key))))


# EDIT TOUCH LAYOUT: the controls on their own over the game, the menu hidden till Done
const TOUCH_SIZE_MIN := 0.6
const TOUCH_SIZE_MAX := 1.6

func _edit_touch_layout() -> void:
	if has_node("TouchEditor"):
		return
	var shown := []
	for c in get_children():
		if c is CanvasItem and c.visible:
			c.visible = false
			shown.append(c)
	var live := []   # the controls in the game, so they don't show twice
	for n in get_tree().get_nodes_in_group("touch_controls"):
		if n is CanvasItem and n.visible:
			n.visible = false
			live.append(n)
	var layer := CanvasLayer.new()
	layer.name = "TouchEditor"
	layer.layer = 128
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var ed = preload("res://Scripts/UI/mobile_controls.gd").new()
	ed.edit_mode = true
	layer.add_child(ed)
	ed.edit_done.connect(func():
		for c in shown + live:
			if is_instance_valid(c):
				c.visible = true
				c.queue_redraw()
		layer.queue_free()
		var back := get_node_or_null("Panel/Settings/TouchEditBox") as Control
		if back:
			back.grab_focus.call_deferred())


func _open_voice_screen() -> void:
	if has_node("VoiceScreen"):
		return
	var screen = load("res://Scripts/Online/voice_screen.gd").open(self)
	screen.name = "VoiceScreen"
	$Panel.visible = false
	screen.closed.connect(func() -> void:
		$Panel.visible = true
		if has_node("Panel/Settings/MicSpeakers"):
			$Panel/Settings/MicSpeakers.grab_focus())


func _open_display_screen() -> void:
	if has_node("DisplayScreen"):
		return
	var screen = load("res://Scripts/UI/display_screen.gd").open(self)
	screen.name = "DisplayScreen"
	$Panel.visible = false
	screen.closed.connect(func() -> void:
		$Panel.visible = true
		if has_node("Panel/Settings/DisplayControls"):
			$Panel/Settings/DisplayControls.grab_focus())


func _open_music_screen() -> void:
	if has_node("MusicScreen"):
		return
	var screen = load("res://Scripts/Music/music_screen.gd").open(self)
	screen.name = "MusicScreen"
	$Panel.visible = false
	screen.closed.connect(func() -> void:
		$Panel.visible = true
		if has_node("Panel/Settings/MusicPlaylists"):
			$Panel/Settings/MusicPlaylists.grab_focus())


func _setup_button_focus():
	# Main menu buttons
	if has_node("Panel/Menu/Resume"):
		$Panel/Menu/Resume.focus_mode = Control.FOCUS_ALL
	if has_node("Panel/Menu/Settings"):
		$Panel/Menu/Settings.focus_mode = Control.FOCUS_ALL
	if has_node("Panel/Menu/Keybind"):
		$Panel/Menu/Keybind.focus_mode = Control.FOCUS_ALL
	if has_node("Panel/Menu/Quit"):
		$Panel/Menu/Quit.focus_mode = Control.FOCUS_ALL
	
	# Settings buttons
	if has_node("Panel/Settings/Back"):
		$Panel/Settings/Back.focus_mode = Control.FOCUS_ALL
	if has_node("Panel/Settings/SFX"):
		$Panel/Settings/SFX.focus_mode = Control.FOCUS_ALL
	if has_node("Panel/Settings/Music"):
		$Panel/Settings/Music.focus_mode = Control.FOCUS_ALL
	
	for path in ["Panel/Settings/HBoxContainer0/Volume", "Panel/Settings/HBoxContainer/Music", "Panel/Settings/HBoxContainer2/SFX", "Panel/Settings/TetoBox/CheckButton", "Panel/Settings/Keybind", "Panel/Menu/Restart", "Panel/Keybind/Button2"]:
		if has_node(path):
			get_node(path).focus_mode = Control.FOCUS_ALL
	# Keybind buttons
	if has_node("Panel/Keybind/Button"):
		$Panel/Keybind/Button.focus_mode = Control.FOCUS_ALL

var _moves_card: CanvasLayer
var _moves_for: Node = null

const MOVES_ROOM := 0.42   # share of the screen the move list gets, left of the menu

func _moves_wanted() -> bool:
	return visible and not from_menu and $Panel/Menu.visible and current_scene in ["Node2D", "Boss"]


func _show_moves() -> void:
	var p: Node = null
	if _moves_wanted():
		p = get_tree().get_first_node_in_group("active_player")
	if p == _moves_for:
		return
	_moves_for = p
	if p == null:
		_moves_card.hide_card()
	else:
		# Left of the menu (under the HUD) or under it, whichever lets it be bigger
		var vp := get_viewport().get_visible_rect().size
		var m := ($Panel/Menu as Control).get_global_rect()
		var pad := vp.y * 0.02
		_moves_card.show_player(p, [
			Rect2(pad, vp.y * 0.2, maxf(m.position.x - pad * 2, 1.0), vp.y * 0.78),
			Rect2(m.position.x, m.end.y + pad, m.size.x, maxf(vp.y - m.end.y - pad * 2, 1.0))])


func _process(delta):
	_dim.visible = Test.mobile and visible and not has_node("TouchEditor")
	if Test.mobile != _gap_for_mobile and has_node("Panel/Settings"):
		_gap_for_mobile = Test.mobile
		if Test.mobile:
			$Panel/Settings.add_theme_constant_override("separation", MOBILE_ROW_GAP)
		else:
			$Panel/Settings.remove_theme_constant_override("separation")
	if visible and Test.mobile and not has_node("TouchEditor"):
		for n in get_tree().get_nodes_in_group("touch_controls"):
			if n is CanvasItem and n.visible:
				n.visible = false   # they come back by themselves when you resume
	_fit_settings()
	_sort_wait -= delta
	if _sort_wait <= 0.0 and not _unsorted.is_empty():
		_sort_wait = 0.25
		_sort_audio()
	var camera = get_viewport().get_camera_2d()

	if current_scene == "Salvage":
		# No 2D camera in there
		$Panel.position = get_viewport().get_visible_rect().size * 0.5
		$Panel.scale = Vector2(2, 2)
	else:
		# On the screen, not in the world: the same size it looked before, centred
		follow_viewport_enabled = false
		$Panel.position = get_viewport().get_visible_rect().size * 0.5
		$Panel.scale = camera.zoom if camera else Vector2.ONE
		if Test.mobile:
			$Panel.scale = Vector2(MOBILE_MENU_SCALE, MOBILE_MENU_SCALE)
		# Room on the left for the move list: the menu slides over to the right
		if _moves_wanted():
			var vp := get_viewport().get_visible_rect().size
			var w: float = ($Panel/Menu as Control).size.x * $Panel.scale.x
			var shift := minf(maxf(vp.x * MOVES_ROOM - (vp.x - w) * 0.5, 0.0), maxf(vp.x * 0.98 - (vp.x + w) * 0.5, 0.0))
			$Panel.position.x += shift
	_show_moves()
	if has_node("Panel/Menu/RestartRun"):
		$Panel/Menu/RestartRun.visible = current_scene in ["Node2D", "Boss", "Salvage"] and not Net.online and not Test.maker_playing and not Test.salvage_mode   # not when trying a Level Maker level or in Salvage mode
		if not visible:
			_restart_run_armed = false
			$Panel/Menu/RestartRun.text = RESTART_RUN_TEXT
	# Salvage: no Restart
	if has_node("Panel/Menu/Restart"):
		$Panel/Menu/Restart.visible = current_scene != "Salvage" and not Net.online   # online it would restart only your copy of the floor
		
	if current_scene == "Character_Select_Screen" or current_scene == "Node2D" or current_scene == "Salvage":   # Salvage too, so nobody's stuck in there
		$Panel/Menu/Quit.visible = true
	else:
		$Panel/Menu/Quit.visible = false
	
func _on_resume_pressed():
	visible = false
	get_tree().call_group("hidden_while_paused", "show")
	get_tree().paused = false
	_keep_music(false)
	if current_scene == "Salvage" and not Test.mobile and not Test.salvage_top_down:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # back to looking around
	emit_signal("resume_game")

func _on_quit_pressed():
	if current_scene == "Salvage":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if current_scene == "Node2D" or current_scene == "Salvage":
		visible = false
		# Stays paused while it fades out, so nothing can hit you mid-quit
		Test.fade_and_change_scene()

# Toggle pause menu with Esc or controller Start button
func _unhandled_input(event):
	if has_node("MusicScreen") or has_node("SaveScreen") or has_node("VoiceScreen") or has_node("DisplayScreen") or has_node("TouchEditor"):
		return   # those screens handle going back themselves
	if from_menu and visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		var kb = get_node_or_null("Panel/Keybind")
		if kb and kb.visible:
			if not kb.get("waiting_for_rebind"):
				_on_button_pressed()
		else:
			close_from_menu()
		return
	if event.is_action_pressed("ui_cancel") and current_scene in ["Node2D", "Boss", "Salvage"]:   # boss fights too
		if visible:
			_on_resume_pressed()
		else:
			visible = true
			get_tree().call_group("hidden_while_paused", "hide")
			$Panel/Menu.visible = true
			$Panel/Settings.visible = false
			$Panel/Keybind.visible = false
			# Online the game keeps going for everyone else
			get_tree().paused = not Net.online
			_keep_music(true)
			if current_scene == "Salvage":
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			# Set focus to first button when opening menu
			if has_node("Panel/Menu/Resume"):
				$Panel/Menu/Resume.grab_focus()

# Settings from a menu (title, character select, online): just the settings, nothing paused
var from_menu := false
var _menu_focus: Control

func open_from_menu(back_to: Control = null) -> void:
	if visible:
		return
	from_menu = true
	_menu_focus = back_to
	visible = true
	$Panel/Keybind.visible = false
	_on_settings_pressed()


func close_from_menu() -> void:
	from_menu = false
	visible = false
	$Panel/Settings.visible = false
	$Panel/Keybind.visible = false
	$Panel/Menu.visible = true
	if is_instance_valid(_menu_focus) and _menu_focus.focus_mode != Control.FOCUS_NONE:
		_menu_focus.grab_focus()


func _on_settings_pressed() -> void:
	$Panel/Settings.visible = true
	$Panel/Menu.visible = false
	_show_tab(0)
	# Grab focus on first settings element
	if has_node("Panel/Settings/HBoxContainer0/Volume"):
		$Panel/Settings/HBoxContainer0/Volume.grab_focus()
	elif has_node("Panel/Settings/HBoxContainer/Music"):
		$Panel/Settings/HBoxContainer/Music.grab_focus()
	elif has_node("Panel/Settings/Back"):
		$Panel/Settings/Back.grab_focus()

func _on_button_3_pressed() -> void:
	if visible:
		_on_resume_pressed()
	else:
		visible = true
		get_tree().call_group("hidden_while_paused", "hide")
		$Panel/Menu.visible = true
		$Panel/Settings.visible = false
		get_tree().paused = not Net.online
		_keep_music(true)
		# Set focus when opening
		if has_node("Panel/Menu/Resume"):
			$Panel/Menu/Resume.grab_focus()

# Sliders: twice as far = about twice as loud (a squared curve), and the usual spot is as loud as before.
# Anything else that changes these buses (2011X's fade, Salvage) goes from these.
const SFX_USUAL := 0.8333
const MUSIC_USUAL := 0.8125
var music_db := 0.0
var sfx_db := 0.0
# A mix on top of the sliders (boss fights: the music and the sounds balanced for that fight)
var mix_music_db := 0.0
var mix_sfx_db := 0.0

func set_mix(music: float, sfx: float) -> void:
	mix_music_db = music
	mix_sfx_db = sfx
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), music_db + mix_music_db)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), sfx_db + mix_sfx_db)

static func _slider_db(value: float, usual: float) -> float:
	return linear_to_db(maxf(value * value, 0.000001)) - linear_to_db(usual * usual)


# Everything at once (the Master bus), on top of Music and SFX
func _on_volume_value_changed(value: float) -> void:
	AudioServer.set_bus_volume_db(0, _slider_db(value, 1.0))
	AudioServer.set_bus_mute(0, value <= 0.01)
	if not _loading_settings:
		Test.save_setting("master_volume", value)


func _on_sfx_value_changed(value: float) -> void:
	sfx_db = _slider_db(value, SFX_USUAL)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), sfx_db + mix_sfx_db)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("SFX"), value <= 0.01)
	if not _loading_settings:
		Test.save_setting("sfx_volume", value)
	
func _on_music_value_changed(value: float) -> void:
	# The slider turns the whole Music bus (the level music, bosses, rest areas, cutscenes...)
	# up or down from where the level music normally sits
	music_db = _slider_db(value, MUSIC_USUAL)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), music_db + mix_music_db)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), value <= 0.01)
	if not _loading_settings:
		Test.save_setting("music_volume", value)

func _on_back_pressed() -> void:
	if from_menu:
		close_from_menu()
		return
	$Panel/Menu.visible = true
	$Panel/Settings.visible = false
	# Return focus to Settings button in main menu
	if has_node("Panel/Menu/Settings"):
		$Panel/Menu/Settings.grab_focus()
	
func _on_keybind_pressed() -> void:
	$Panel/Menu.visible = false
	$Panel/Settings.visible = false
	$Panel/Keybind.visible = true
	$Panel/Keybind.use_salvage_keys(current_scene == "Salvage")   # Salvage's own controls in there
	$Panel/Keybind.first_button().grab_focus()
	
func _on_button_pressed() -> void:
	$Panel/Settings.visible = true
	$Panel/Menu.visible = false
	$Panel/Keybind.visible = false
	# Return focus to back button or first settings element
	if has_node("Panel/Settings/Back"):
		$Panel/Settings/Back.grab_focus()

func _on_restart_pressed() -> void:
	#if $TouchScreenButton.visible == true:
		#Test.mobile = true
	#else:
		#Test.mobile = false
	visible = false
	Test.meter = 100
	Test.rings = 0
	Test.p2_meter = 100
	Test.p2_rings = 0
	get_tree().reload_current_scene()

# RESTART RUN: a whole new run from the first floor, same characters. Press twice (so it's never by accident)
const RESTART_RUN_TEXT := "Restart Run"
const RESTART_RUN_SURE := "Sure? Press again"
const RESTART_RUN_WAIT := 3.0   # how long the second press is waited for
var _restart_run_armed := false

func _add_restart_run() -> void:
	if not has_node("Panel/Menu/Restart"):
		return
	var b := Button.new()
	b.name = "RestartRun"
	b.text = RESTART_RUN_TEXT
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(_on_restart_run_pressed)
	$Panel/Menu.add_child(b)
	$Panel/Menu.move_child(b, $Panel/Menu/Restart.get_index() + 1)


func _on_restart_run_pressed() -> void:
	var b := $Panel/Menu/RestartRun as Button
	if not _restart_run_armed:
		_restart_run_armed = true
		b.text = RESTART_RUN_SURE
		await get_tree().create_timer(RESTART_RUN_WAIT, true).timeout
		if _restart_run_armed and is_instance_valid(b):
			_restart_run_armed = false
			b.text = RESTART_RUN_TEXT
		return
	_restart_run_armed = false
	b.text = RESTART_RUN_TEXT
	# Everything back to how a run starts (like picking your characters again)
	Test.level = 0
	Test.complete = false
	Test.current_character_index = 0
	Test.rings = 0
	Test.p2_rings = 0
	Test.meter = 100
	Test.p2_meter = 100
	Test.mikus_saved = 0
	Test.p2_mikus_saved = 0
	Test.tricks_done = 0
	Test.p2_tricks_done = 0
	Test.died_this_run = false
	Test.elapsed_sesion_time = 0.0
	Test.back_from_salvage = false
	Test.boss_rotation_order = []   # bosses shuffled again
	Test.clear_upgrades()           # (the first floor does this too)
	Test.super_kept = {}
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE   # in case it's from Salvage
	visible = false
	(Engine.get_main_loop() as SceneTree).call_group("hidden_while_paused", "show")
	(Engine.get_main_loop() as SceneTree).paused = false
	_keep_music(false)
	(Engine.get_main_loop() as SceneTree).change_scene_to_file("res://Scenes/Level/test3.tscn")


# Arachnophobia mode: the Spider in Salvage is just the word SPIDER
var arachnophobia := false

func _on_arachnophobia_toggled(on: bool) -> void:
	arachnophobia = on
	if not _loading_settings:
		Test.save_setting("arachnophobia", on)


func _on_check_button_toggled(toggled_on: bool) -> void:
	GlobalSignals.set_teto_display.emit(toggled_on)
	MusicManager.display_teto = toggled_on
	if not _loading_settings:
		Test.save_setting("teto_display", toggled_on)


# Sounds on the Master bus go on Music or SFX, so the sliders work on everything.
# Long tracks (or anything in Music/) are music, the rest sound effects. Voice chat's left alone.
const MUSIC_MIN_LENGTH := 25.0
var _unsorted: Array = []
var _sort_wait := 0.0

func _route_audio(n: Node) -> void:
	if n is AudioStreamPlayer or n is AudioStreamPlayer2D or n is AudioStreamPlayer3D or n is VideoStreamPlayer:
		if n != MusicManager:
			_unsorted.append(n)
			_sort_audio.call_deferred()   # once its stream's set


func _sort_audio() -> void:
	for n in _unsorted.duplicate():
		if not is_instance_valid(n) or n.bus != &"Master":
			_unsorted.erase(n)   # gone, or already on a bus of its own
			continue
		if n is VideoStreamPlayer:
			n.bus = &"Music"
			_unsorted.erase(n)
			continue
		var s: AudioStream = n.stream
		if s == null:
			continue   # nothing to play yet: looked at again in a moment
		_unsorted.erase(n)
		if s is AudioStreamGenerator or s is AudioStreamMicrophone:
			continue   # voice chat
		var loops: bool = (s is AudioStreamMP3 or s is AudioStreamOggVorbis) and s.loop \
				or s is AudioStreamWAV and s.loop_mode != AudioStreamWAV.LOOP_DISABLED
		var music: bool = s.resource_path.contains("/Music/") or s.get_length() >= MUSIC_MIN_LENGTH \
				or (loops and s.get_length() >= 10.0)   # a looping track is music even if it's short
		n.bus = &"Music" if music else &"SFX"


# Volumes, the Teto display and arachnophobia mode, as they were last time
var _loading_settings := false

func _load_saved_settings() -> void:
	_loading_settings = true
	var vol = get_node_or_null("Panel/Settings/HBoxContainer0/Volume")
	if vol:
		if not vol.value_changed.is_connected(_on_volume_value_changed):
			vol.value_changed.connect(_on_volume_value_changed)
		vol.value = float(Test.load_setting("master_volume", vol.value))
		_on_volume_value_changed(vol.value)
	var music = get_node_or_null("Panel/Settings/HBoxContainer/Music")
	if music:
		music.value = float(Test.load_setting("music_volume", music.value))
		_on_music_value_changed(music.value)
	var sfx = get_node_or_null("Panel/Settings/HBoxContainer2/SFX")
	if sfx:
		sfx.value = float(Test.load_setting("sfx_volume", sfx.value))
		_on_sfx_value_changed(sfx.value)
	var spider = get_node_or_null("Panel/Settings/SpiderBox/Arachnophobia")
	arachnophobia = bool(Test.load_setting("arachnophobia", false))
	if spider:
		spider.button_pressed = arachnophobia
	var teto = Test.load_setting("teto_display", null)
	if teto != null:
		for c in $Panel/Settings.find_children("*", "CheckButton", true, false):
			if c.toggled.is_connected(_on_check_button_toggled):
				c.button_pressed = bool(teto)
				_on_check_button_toggled(bool(teto))
	_loading_settings = false


func _open_save_screen() -> void:
	if has_node("SaveScreen"):
		return
	var screen = load("res://Scripts/UI/save_screen.gd").new()
	screen.name = "SaveScreen"
	add_child(screen)
	$Panel.visible = false
	screen.closed.connect(func() -> void:
		$Panel.visible = true
		if has_node("Panel/Settings/SaveFile"):
			$Panel/Settings/SaveFile.grab_focus())


# Controller extras
func _input(event: InputEvent) -> void:
	# B steps back one screen while the pause menu is open
	if not visible or not (event is InputEventJoypadButton) or not event.pressed or has_node("MusicScreen") or has_node("SaveScreen") or has_node("VoiceScreen") or has_node("DisplayScreen") or has_node("TouchEditor"):
		return
	if event.button_index != JOY_BUTTON_B:
		return
	var kb = get_node_or_null("Panel/Keybind")
	if kb and kb.visible and kb.get("waiting_for_rebind"):
		return    # B is being bound to an action right now
	get_viewport().set_input_as_handled()
	if kb and kb.visible:
		_on_button_pressed()
		if has_node("Panel/Settings/Keybind"):
			$Panel/Settings/Keybind.grab_focus()
	elif $Panel/Settings.visible:
		var open_popup := false
		for o in $Panel/Settings.find_children("*", "OptionButton", true, false):
			if o.get_popup().visible:
				open_popup = true
		if not open_popup:
			_on_back_pressed()
	elif $Panel/Menu.visible:
		if _song_picker and _song_picker.get_popup().visible:
			return
		_on_resume_pressed()


var _song_picker: OptionButton

func _add_song_picker() -> void:
	# Change the level music from the pause menu with a controller
	var menu = get_node_or_null("Panel/Menu")
	if menu == null or menu.has_node("SongBox"):
		return
	var row := HBoxContainer.new()
	row.name = "SongBox"
	var label := Label.new()
	label.text = "Song"
	row.add_child(label)
	_song_picker = OptionButton.new()
	_song_picker.name = "Song"
	_song_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_song_picker.focus_mode = Control.FOCUS_ALL
	_song_picker.clip_text = true
	# Fixed width: long song names are cut off rather than widening the menu
	_song_picker.fit_to_longest_item = false
	_song_picker.custom_minimum_size.x = 360
	_song_picker.item_selected.connect(_on_song_chosen)
	_song_picker.gui_input.connect(_on_song_gui_input)
	row.add_child(_song_picker)
	menu.add_child(row)
	# The menu box sat 18px right of the middle
	menu.offset_left = -250.0
	menu.offset_right = 250.0
	if menu.has_node("Resume"):
		menu.move_child(row, menu.get_node("Resume").get_index() + 1)
	visibility_changed.connect(_refresh_song_picker)


# Online: change character without leaving the game
var _char_picker: OptionButton
func _add_character_picker() -> void:
	var menu = get_node_or_null("Panel/Menu")
	if menu == null or menu.has_node("CharacterBox"):
		return
	var row := HBoxContainer.new()
	row.name = "CharacterBox"
	var label := Label.new()
	label.text = "Character"
	row.add_child(label)
	_char_picker = OptionButton.new()
	_char_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_char_picker.focus_mode = Control.FOCUS_ALL
	_char_picker.item_selected.connect(func(i): Net.change_character(str(_char_picker.get_item_metadata(i))))
	row.add_child(_char_picker)
	menu.add_child(row)
	if menu.has_node("Resume"):
		menu.move_child(row, menu.get_node("Resume").get_index() + 1)
	visibility_changed.connect(_refresh_character_picker)


func _refresh_character_picker() -> void:
	if _char_picker == null or not visible:
		return
	var row = _char_picker.get_parent()
	row.visible = Net.online and Net.peers.has(Net.my_id) and Test.in_rest_area and current_scene != "Salvage"   # only at the rest tree
	if not row.visible:
		return
	_char_picker.clear()
	var mine: String = Net.peers[Net.my_id]["char"]
	for id in Content.selectable_ids():
		_char_picker.add_item(Content.display_name(id))
		_char_picker.set_item_metadata(_char_picker.item_count - 1, id)
		if id == mine:
			_char_picker.select(_char_picker.item_count - 1)


func _refresh_song_picker() -> void:
	if _song_picker == null or not visible:
		return
	var row = _song_picker.get_parent()
	row.visible = current_scene == "Node2D" and MusicManager.node2d_music_pool.size() > 0 and not Test.music_locked   # no song changes in boss arenas
	if not row.visible:
		return
	_song_picker.clear()
	for song in MusicManager.node2d_music_pool:
		var nice := str(song.resource_path if song is Resource else song).get_file().get_basename()
		_song_picker.add_item(nice)
	_song_picker.select(clampi(MusicManager.node2d_track_index, 0, _song_picker.item_count - 1))


func _on_song_gui_input(event: InputEvent) -> void:
	if _song_picker.get_popup().visible:
		return
	var step := 0
	if event.is_action_pressed("ui_left", true):
		step = -1
	elif event.is_action_pressed("ui_right", true):
		step = 1
	if step != 0 and _song_picker.item_count > 0:
		var i := posmod(_song_picker.selected + step, _song_picker.item_count)
		_song_picker.select(i)
		_on_song_chosen(i)
		_song_picker.accept_event()


func _on_song_chosen(i: int) -> void:
	if Test.music_locked:
		return
	# Hand it to the HUD music box so everything stays in sync
	for n in get_tree().root.find_children("*", "Node2D", true, false):
		if n.has_method("_on_option_button_item_selected") and n.get("dropdown"):
			n.dropdown.select(i)
			n._on_option_button_item_selected(i)
			_song_picker.grab_focus()   # the HUD handler releases focus from its own dropdown only
			return
	# No music box found
	if MusicManager.can_play and i < MusicManager.node2d_music_pool.size():
		MusicManager.stream = MusicManager.node2d_music_pool[i]
		MusicManager.play()
		MusicManager.node2d_track_index = i

# SETTINGS ON SMALL SCREENS: the list is taller than a phone's screen, so it's shrunk to fit (and centred)
const SETTINGS_SCREEN_USE := 0.94   # how much of the screen's height it may use

func _fit_settings() -> void:
	for box in ["Panel/Settings", "Panel/Keybind"]:   # the key list is long in Salvage
		_fit_box(get_node_or_null(box) as Control)


func _fit_box(st: Control) -> void:
	if st == null or not st.is_visible_in_tree():
		return
	var need: Vector2 = st.get_combined_minimum_size()
	var room: Vector2 = get_viewport().get_visible_rect().size / $Panel.scale   # in the Panel's own size
	var k := minf(1.0, minf(room.y * SETTINGS_SCREEN_USE / maxf(need.y, 1.0), room.x * SETTINGS_SCREEN_USE / maxf(need.x, 1.0)))
	var w := maxf(st.size.x, need.x)
	st.size = Vector2(w, need.y)
	st.pivot_offset = Vector2.ZERO
	st.scale = Vector2(k, k)
	st.position = Vector2(-w * k * 0.5, -need.y * k * 0.5)   # the Panel sits in the middle of the screen


# The music keeps playing while you're paused (the boss fights' own songs too)
func _keep_music(on: bool) -> void:
	if on:
		for n in get_tree().root.find_children("*", "", true, false):
			if (n is AudioStreamPlayer or n is AudioStreamPlayer2D or n is VideoStreamPlayer) and n.bus == &"Music" \
					and n.process_mode != Node.PROCESS_MODE_ALWAYS:
				n.set_meta("pause_mode_was", n.process_mode)
				n.process_mode = Node.PROCESS_MODE_ALWAYS
	else:
		for n in get_tree().root.find_children("*", "", true, false):
			if n.has_meta("pause_mode_was"):
				n.process_mode = n.get_meta("pause_mode_was")
				n.remove_meta("pause_mode_was")
