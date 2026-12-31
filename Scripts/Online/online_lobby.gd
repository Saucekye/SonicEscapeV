extends Control
# Online lobby: host / join with a room code, pick characters, host starts

const RED := Color(0.86, 0.08, 0.08)
const ROOM_POLL := 5.0   # seconds between room list refreshes

var _menu: Control
var _rooms_ok := false     # the server answered the last room list
var _name_edit: LineEdit
var _max_pick: OptionButton
var _public_check: CheckButton
var _create_btn: Button
var _room_list: VBoxContainer
var _code_edit: LineEdit
var _server_edit: LineEdit
var _status: Label
var _room: VBoxContainer
var _code_label: Label
var _address_label: Label   # HOST ON MY PC: the addresses friends type in SERVER
var _router_line := ""
var _direct_label: Label    # "Direct connections
var _slots: Array = []        # [Label, TextureRect] per player slot
var _start_btn: Button
var _mode_btn: Button
var _icons := {}
var _online_label: Label    # "12 ONLINE"
var _voice_btn: Button
const VOICE_NAMES := ["VOICE: OFF", "VOICE: OPEN MIC", "VOICE: PUSH TO TALK (V)"]
var _asked_at := -100.0     # when we last asked to host / join / matchmaking
var _rejoin_btn: Button     # REJOIN, after the game closed in a room


func _ready() -> void:
	Test.add_version_label(self)
	Pause.current_scene = ""
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.02, 0.03)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var title := _label("ONLINE", 72, Color.WHITE)
	title.position = Vector2(0, 40)
	title.size = Vector2(1600, 90)
	add_child(title)
	_online_label = _label("", 24, Color(0.45, 0.95, 0.55))
	_online_label.position = Vector2(0, 112)
	_online_label.size = Vector2(1600, 30)
	add_child(_online_label)
	_show_online(Net.online_now)
	Net.online_counted.connect(_show_online)

	# Create a room, or find one
	_menu = Control.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_menu)
	var create := _column(Vector2(230, 150), "CREATE A ROOM")
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "ROOM NAME"
	_name_edit.max_length = 24
	_name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_edit.add_theme_font_size_override("font_size", 28)
	_name_edit.custom_minimum_size = Vector2(0, 56)
	create.add_child(_name_edit)
	var size_row := HBoxContainer.new()
	size_row.alignment = BoxContainer.ALIGNMENT_CENTER
	size_row.add_theme_constant_override("separation", 16)
	size_row.add_child(_label("PLAYERS", 24, Color(0.85, 0.85, 0.9)))
	_max_pick = OptionButton.new()
	for n in range(2, Net.MAX_PLAYERS + 1):
		_max_pick.add_item(str(n), n)
	_max_pick.select(_max_pick.item_count - 1)
	_max_pick.add_theme_font_size_override("font_size", 24)
	size_row.add_child(_max_pick)
	_public_check = CheckButton.new()
	_public_check.text = "PUBLIC"
	_public_check.button_pressed = true
	_public_check.add_theme_font_size_override("font_size", 24)
	size_row.add_child(_public_check)
	create.add_child(size_row)
	_create_btn = _button("CREATE ROOM", _on_host)
	create.add_child(_create_btn)
	# Player to player
	if not OS.has_feature("web"):
		create.add_child(_button("HOST ON MY PC", _on_host_pc))

	var find := _column(Vector2(860, 150), "FIND A ROOM")
	find.add_child(_button("MATCHMAKING", _on_quick))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 150)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	find.add_child(scroll)
	_room_list = VBoxContainer.new()
	_room_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_room_list)
	find.add_child(_button("REFRESH", _on_refresh))
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 12)
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "CODE"
	_code_edit.max_length = 4
	_code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_edit.add_theme_font_size_override("font_size", 32)
	_code_edit.custom_minimum_size = Vector2(0, 60)
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.text_changed.connect(func(t): _code_edit.text = t.to_upper(); _code_edit.caret_column = t.length())
	_code_edit.text_submitted.connect(func(_t): _on_join())
	code_row.add_child(_code_edit)
	code_row.add_child(_button("JOIN", _on_join))
	find.add_child(code_row)
	# Back into the room you were in when the game closed
	var seat := Net.saved_seat()
	if not seat.is_empty():
		_rejoin_btn = _button(tr("REJOIN %s") % str(seat.code), _on_rejoin)
		_rejoin_btn.add_theme_color_override("font_color", Color(0.45, 0.95, 0.55))
		find.add_child(_rejoin_btn)

	var bottom := VBoxContainer.new()
	bottom.position = Vector2(560, 610)
	bottom.size = Vector2(480, 100)
	bottom.add_theme_constant_override("separation", 10)
	_menu.add_child(bottom)
	# Which relay server to meet on
	var server_row := HBoxContainer.new()
	server_row.add_theme_constant_override("separation", 10)
	var server_l := _label("SERVER", 20, Color(0.75, 0.75, 0.8))
	server_row.add_child(server_l)
	_server_edit = LineEdit.new()
	_server_edit.text = Net.server_url()
	_server_edit.placeholder_text = "a friend's address, or empty for the online server"
	_server_edit.add_theme_font_size_override("font_size", 18)
	_server_edit.custom_minimum_size = Vector2(380, 40)
	_server_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_edit.select_all_on_focus = true
	_server_edit.text_submitted.connect(func(_t): _apply_server(); _on_refresh())
	_server_edit.focus_exited.connect(_apply_server)
	server_row.add_child(_server_edit)
	bottom.add_child(server_row)
	var last_row := HBoxContainer.new()
	last_row.alignment = BoxContainer.ALIGNMENT_CENTER
	last_row.add_theme_constant_override("separation", 20)
	# Direct connections between players on or off
	if Net.p2p and Net.p2p.supported:
		var direct := CheckButton.new()
		direct.text = "DIRECT CONNECTIONS"
		direct.button_pressed = Net.p2p.is_enabled()
		direct.add_theme_font_size_override("font_size", 20)
		direct.toggled.connect(func(on: bool) -> void: Net.p2p.set_enabled(on))
		last_row.add_child(direct)
	var set_btn := _button("SETTINGS", func(): pass)
	set_btn.pressed.connect(func(): Pause.open_from_menu(set_btn))
	last_row.add_child(set_btn)
	last_row.add_child(_button("BACK", _on_back))
	bottom.add_child(last_row)

	# In a room
	_room = VBoxContainer.new()
	_room.position = Vector2(300, 150)
	_room.size = Vector2(1000, 500)
	_room.add_theme_constant_override("separation", 14)
	_room.visible = false
	add_child(_room)
	_code_label = _label("", 48, Color.WHITE)
	_room.add_child(_code_label)
	_address_label = _label("", 22, Color(0.75, 0.9, 1.0))
	_address_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_address_label.custom_minimum_size = Vector2(1000, 0)
	_address_label.visible = false
	_room.add_child(_address_label)
	# Eight places, four to a row
	var row: HBoxContainer
	for i in Net.MAX_PLAYERS:
		if i % 4 == 0:
			row = HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			row.add_theme_constant_override("separation", 30)
			_room.add_child(row)
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(210, 150)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(104, 104)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		col.add_child(icon)
		var name_l := _label("", 22, Color.WHITE)
		col.add_child(name_l)
		row.add_child(col)
		_slots.append([name_l, icon])
		# Tap your own character to switch to the next one
		var slot_id := _slots.size()
		icon.mouse_filter = Control.MOUSE_FILTER_STOP
		icon.gui_input.connect(func(ev: InputEvent):
			if slot_id == Net.my_id and ((ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT) or (ev is InputEventScreenTouch and ev.pressed)):
				_cycle(1))
	var hint := _label("Tap  <  >  or your character to change" if Test.mobile else "LEFT / RIGHT to choose your character", 22, Color(0.75, 0.75, 0.8))
	_room.add_child(hint)
	_direct_label = _label("", 18, Color(0.55, 0.85, 0.6))
	_room.add_child(_direct_label)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	_room.add_child(buttons)
	var prev := _button("<", func(): _cycle(-1))
	var next := _button(">", func(): _cycle(1))
	if Test.mobile:   # big enough for a thumb
		for arrow in [prev, next]:
			arrow.custom_minimum_size = Vector2(110, 80)
			arrow.add_theme_font_size_override("font_size", 40)
	buttons.add_child(prev)
	_start_btn = _button("START", _on_start)
	buttons.add_child(_start_btn)
	# what to play: a run, Boss Rush or Salvage mode (the host picks)
	_mode_btn = _button("RUN", func() -> void:
		var i := Net.RUN_MODES.find(Net.run_mode)
		Net.set_run_mode(Net.RUN_MODES[(i + 1) % Net.RUN_MODES.size()]))
	buttons.add_child(_mode_btn)
	buttons.add_child(next)
	var room_set := _button("SETTINGS", func(): pass)
	room_set.pressed.connect(func(): Pause.open_from_menu(room_set))
	buttons.add_child(room_set)
	buttons.add_child(_button("LEAVE", _on_leave))
	# Talking: text chat and voice chat, here in the room as in the game
	var talk := HBoxContainer.new()
	talk.alignment = BoxContainer.ALIGNMENT_CENTER
	talk.add_theme_constant_override("separation", 24)
	_room.add_child(talk)
	talk.add_child(_button("CHAT" if Test.mobile else "PRESS T TO CHAT", func(): Net.chat.open()))
	_voice_btn = _button("", _cycle_voice)
	talk.add_child(_voice_btn)
	_show_voice()

	_status = _label("", 26, Color(1, 0.4, 0.4))
	_status.position = Vector2(0, 760)
	_status.size = Vector2(1600, 40)
	add_child(_status)

	Net.room_created.connect(func(_c): _show_room())
	Net.rooms_listed.connect(_show_rooms)
	Net.net_status.connect(func(t): _status.text = t)
	Net.joined_room.connect(func(_c, _i): _show_room())
	Net.peers_changed.connect(_refresh)
	if Net.p2p:
		Net.p2p.changed.connect(_refresh)
	Net.net_error.connect(func(t): _rooms_ok = false; _status.text = t; if Net.room_code == "": _show_menu())
	if Net.last_error != "":
		_status.text = Net.last_error
		Net.last_error = ""
	if Net.room_code != "":
		_show_room()   # back from a run
	else:
		_show_menu()
		_on_refresh()
	# Keep the room list fresh while you look at it
	var poll := Timer.new()
	poll.wait_time = ROOM_POLL
	poll.autostart = true
	poll.timeout.connect(func():
		if _rooms_ok and _menu.visible and Net.room_code == "" and not _server_edit.has_focus() and _now() - _asked_at > 10.0:
			Net.list_rooms())
	add_child(poll)
	# Automated tests
	var auto := OS.get_environment("SONIC_ONLINE_TEST")
	if auto == "host":
		_on_host()
	elif auto.begins_with("join:"):
		_code_edit.text = auto.substr(5)
		_on_join()


func _apply_server() -> void:
	if _server_edit:
		_server_edit.text = Net.set_server_url(_server_edit.text)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 8)
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 32)
	b.custom_minimum_size = Vector2(0, 60)
	b.pressed.connect(cb)
	return b


func _show_menu() -> void:
	_menu.visible = true
	_room.visible = false
	_online_label.visible = true
	_create_btn.grab_focus()


# A titled column of the menu
func _column(at: Vector2, title: String) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.position = at
	col.size = Vector2(510, 420)
	col.add_theme_constant_override("separation", 14)
	col.add_child(_label(title, 34, Color.WHITE))
	_menu.add_child(col)
	return col


func _on_refresh() -> void:
	_apply_server()
	Net.list_rooms()


# The open rooms
func _show_rooms(rooms: Array) -> void:
	if not _menu.visible:
		return
	_rooms_ok = true
	for c in _room_list.get_children():
		c.queue_free()
	if rooms.is_empty():
		_room_list.add_child(_label("NO OPEN ROOMS", 24, Color(0.5, 0.5, 0.55)))
		return
	for r in rooms:
		var full: bool = int(r.players) >= int(r.max)
		var b := _button("%s   %d/%d" % [str(r.name), int(r.players), int(r.max)], func(): _join_code(str(r.code)))
		b.add_theme_font_size_override("font_size", 26)
		b.disabled = full
		_room_list.add_child(b)
	_status.text = ""


func _join_code(code: String) -> void:
	_code_edit.text = code
	_on_join()


func _show_room() -> void:
	_menu.visible = false
	_room.visible = true
	_online_label.visible = false
	_status.text = ""
	_start_btn.grab_focus()
	_refresh()


func _refresh() -> void:
	if not _room.visible:
		return
	_code_label.text = ("%s     CODE:  %s" % [Net.room_name.to_upper(), Net.room_code]) if Net.room_name != "" else tr("ROOM CODE:  ") + Net.room_code
	_address_label.visible = Net.hosting_on_my_pc()
	if Net.hosting_on_my_pc():
		var addrs := Net.LOCAL_RELAY.local_addresses()
		_address_label.text = tr("Friends type this in SERVER, then the code:\n%s%s") % [
			"   or   ".join(addrs) if not addrs.is_empty() else "(no network found)", _router_line]
	for i in _slots.size():
		var id := i + 1
		var name_l: Label = _slots[i][0]
		var icon: TextureRect = _slots[i][1]
		icon.get_parent().visible = id <= maxi(Net.room_max, Net.peers.size())
		if Net.peers.has(id):
			var c: String = Net.peers[id]["char"]
			name_l.text = "%dP%s\n%s" % [id, "  (YOU)" if id == Net.my_id else "", Content.display_name(c).to_upper()]
			name_l.add_theme_color_override("font_color", Net.TAG_COLORS[i])
			icon.texture = _icon(c)
			icon.modulate = Color.WHITE
		else:
			name_l.text = "%dP\nWAITING..." % id
			name_l.add_theme_color_override("font_color", Color(0.4, 0.4, 0.45))
			icon.texture = null
	var direct := Net.direct_status()
	_direct_label.text = (tr("Direct connections: ") + direct) if direct != "" else ""
	_start_btn.disabled = not Net.is_host
	_start_btn.text = "START" if Net.is_host else "1P STARTS"
	if _mode_btn:
		_mode_btn.text = tr("MODE: ") + str(Net.RUN_MODE_NAMES.get(Net.run_mode, "RUN"))
		_mode_btn.disabled = not Net.is_host


func _icon(char_name: String) -> Texture2D:
	if not _icons.has(char_name):
		var tex: Texture2D = null
		var scene := Content.character_scene(char_name)
		if scene:
			var inst = scene.instantiate()
			tex = inst.get("icon_character")
			inst.free()
		var e := Content.character(char_name)
		if e == null or e.id != char_name:
			return tex
		_icons[char_name] = tex
	return _icons[char_name]


func _cycle(dir: int) -> void:
	if not Net.peers.has(Net.my_id):
		return
	var names := Content.selectable_ids()
	var i := names.find(Net.peers[Net.my_id]["char"])
	Net.pick(names[wrapi(i + dir, 0, names.size())])


func _unhandled_input(event: InputEvent) -> void:
	if not _room.visible or Pause.visible:
		return
	if event.is_action_pressed("ui_left"):
		_cycle(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		_cycle(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_on_leave()


# Whoever's talking shows a green tint on their picture
func _process(_delta: float) -> void:
	if not _room.visible or Net.voice == null:
		return
	for i in _slots.size():
		var id := i + 1
		var icon: TextureRect = _slots[i][1]
		if Net.peers.has(id):
			icon.modulate = Color(0.55, 1.0, 0.55) if Net.voice.is_speaking(id) else Color.WHITE


func _cycle_voice() -> void:
	Test.save_voice_mode((Test.voice_mode + 1) % VOICE_NAMES.size())
	_show_voice()


func _show_voice() -> void:
	_voice_btn.text = VOICE_NAMES[clampi(Test.voice_mode, 0, VOICE_NAMES.size() - 1)]
	if Test.mobile:
		_voice_btn.text = _voice_btn.text.replace(" (V)", "")   # a TALK button on screen instead


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _show_online(n: int) -> void:
	_online_label.text = ("%d ONLINE" % n) if n >= 0 else ""


func _on_quick() -> void:
	_apply_server()
	_status.text = "Finding a room..."
	_asked_at = _now()
	Net.quick_match()


func _on_host() -> void:
	_apply_server()
	_status.text = "Connecting..."
	_asked_at = _now()
	Net.host_room(_room_name(), _max_pick.get_selected_id(), _public_check.button_pressed)


func _on_host_pc() -> void:
	_status.text = "Starting the game server on this PC..."
	_router_line = "\n(checking whether the router lets friends in over the internet...)"
	var problem := Net.host_on_my_pc(_room_name(), _max_pick.get_selected_id(), _public_check.button_pressed)
	if problem != "":
		_status.text = problem
		return
	if Net.local_relay:
		Net.local_relay.router_result.connect(func(ip: String) -> void:
			_router_line = ("\n" + tr("Over the internet:  %s   (the router opened port %d)") % [ip, Net.LOCAL_RELAY.PORT]) if ip != "" \
				else "\n" + tr("Friends outside your home: use Tailscale or Radmin VPN (the router didn't open port %d)") % Net.LOCAL_RELAY.PORT
			_refresh())


func _on_join() -> void:
	_apply_server()
	if _code_edit.text.strip_edges().length() != 4:
		_status.text = "Type the 4-letter room code"
		return
	# The room we dropped out of: back in as the same player
	if str(Net.saved_seat().get("code", "")) == _code_edit.text.strip_edges().to_upper():
		_on_rejoin()
		return
	_status.text = "Joining..."
	_asked_at = _now()
	Net.join_room(_code_edit.text)


func _on_rejoin() -> void:
	_status.text = "Rejoining..."
	_asked_at = _now()
	if not Net.rejoin_saved():
		_status.text = "That game has closed"
		if _rejoin_btn:
			_rejoin_btn.queue_free()
			_rejoin_btn = null


func _on_start() -> void:
	if Net.is_host:
		Net.start_game()


func _on_leave() -> void:
	Net.leave()
	_show_menu()
	_on_refresh()


# What your room is called
func _room_name() -> String:
	var typed := _name_edit.text.strip_edges()
	return typed if typed != "" else "%s's room" % Test.characterone.capitalize()


func _on_back() -> void:
	Net.leave()
	get_tree().change_scene_to_file("res://Scenes/Menu/character_select_screen.tscn")
