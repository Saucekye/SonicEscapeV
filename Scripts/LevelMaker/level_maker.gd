extends Node2D
# THE LEVEL MAKER: paint ground on a grid, place rings, springs, rails, loops and enemies,
# set the start and the finish, then play it, save it, or share it as a code or a file.
# Mouse: left uses the tool, right erases, middle-drag (or space-drag) moves, wheel zooms.
# Touch: one finger uses the tool, two fingers move and pinch to zoom (or use the Move tool).

const ZOOM_MIN := 0.12
const ZOOM_MAX := 1.6
const ZOOM_START := 0.45
const UNDO_STEPS := 60
const GRID_COLOUR := Color(1, 1, 1, 0.09)
const BOUNDS_COLOUR := Color(1, 1, 1, 0.5)
const ERASE_REACH := 1.2          # how near (in squares) the eraser has to be to remove a thing
const UI_FONT := 26
# Phones: everything bigger and easy to hit with a thumb
const MOBILE_FONT := 36
const MOBILE_BTN_H := 96.0
const MOBILE_TOOL_W := 170.0
const MOBILE_BTN_W := 200.0
const MOBILE_SIDE := 250.0
const ZOOM_START_MOBILE := 0.65
const PANEL_BG := Color(0.05, 0.05, 0.1, 0.92)

# Tools: id, button text
const TOOLS := [["ground", "Ground"], ["up", "Slope /"], ["down", "Slope \\"], ["shape", "Slopes..."], ["tile", "Tiles..."], ["pick", "Pick tile"], ["select", "Select"], ["piece", "Pieces..."], ["erase", "Erase"],
	["rings", "Rings"], ["ring", "Ring"], ["spring", "Spring"], ["rail", "Rail"], ["loop", "Loop"], ["loop2", "Loop 2"],
	["pawn", "Egg Pawn"], ["flapper", "Flapper"], ["start", "Start"], ["goal", "Finish"], ["move", "Move"]]
# Phones: the tools in groups, one group showing at a time, so the bar stays two rows high
const GROUPS := [["Build", ["ground", "shape", "up", "down", "tile", "pick", "erase"]],
	["Copy", ["select", "piece", "erase"]],
	["Things", ["rings", "ring", "spring", "rail", "loop", "loop2"]],
	["Enemies", ["pawn", "flapper", "start", "goal", "erase"]]]
const TURNS := [0.0, 45.0, 90.0, 135.0, 180.0, -135.0, -90.0, -45.0]   # Turn: how things you place are angled (springs and the rest)

var data: Dictionary
var tool := "ground"
var _preview: Node2D
var _map: TileMapLayer
var _overlay: Node2D
var _cam: Camera2D
var _ui: CanvasLayer
var _status: Label
var _name_edit: LineEdit
var _tool_buttons := {}
var _undo: Array = []
var _painting := false
var _panning := false
var _rail_from := Vector2(-1, -1)
var _rail_to := Vector2(-1, -1)
var _touches := {}
var _pinch_start := 0.0
var _zoom_start := 1.0
var _dirty_objects := false
var _window: Control
var _tile := [2, 1, 0]          # the Tiles tool's tile: atlas x, atlas y, flips
var _flip_h := false
var _flip_v := false
var _piece: Dictionary = {}     # the Pieces tool's piece
var _piece_name := ""
var _clip: Dictionary = {}      # Select's Copy: pasted with the Pieces tool
var _sel_a := Vector2i(-1, -1)  # the box being selected
var _sel_b := Vector2i(-1, -1)
var _recent: Array = []         # tiles used lately
var _turn := 0
var _turn_btn: Button
var _group_buttons: Array = []


func _show_group(g: int) -> void:
	for i in _group_buttons.size():
		_group_buttons[i].button_pressed = i == g
	for t in _tool_buttons:
		_tool_buttons[t].visible = t in GROUPS[g][1] or t == "move"


func _ready() -> void:
	Pause.current_scene = ""
	get_tree().paused = false
	data = Test.maker_data if not Test.maker_data.is_empty() else CustomLevel.blank()
	Test.maker_data = data
	Test.maker_playing = false
	RenderingServer.set_default_clear_color(Color(0.07, 0.08, 0.16))   # (put back when you leave: _exit_tree)
	_preview = CustomLevel.build(data, true)
	_preview.process_mode = Node.PROCESS_MODE_DISABLED   # things sit still while you build
	add_child(_preview)
	_map = _preview.get_node("Level/TileMapLayer")
	_overlay = Node2D.new()
	_overlay.z_index = 50
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_cam = Camera2D.new()
	_cam.zoom = Vector2.ONE * (ZOOM_START_MOBILE if Test.mobile else ZOOM_START)
	add_child(_cam)
	_cam.make_current()
	_cam.position = CustomLevel.to_world(Vector2(data.start[0] + 12, data.start[1] - 4))
	_build_ui()
	_show_look()
	_pick_tool("ground")
	_say("Tap or drag to paint, two fingers to move and zoom. Pick Erase to remove things." if Test.mobile else "Paint ground, place things, then Play. Right click erases.")


# --- Input -----------------------------------------------------------------------

# Leaving the level maker (playing it, or quitting): the game's usual background colour again, or rest areas
# and boss fights come out blue
func _exit_tree() -> void:
	RenderingServer.set_default_clear_color(ProjectSettings.get_setting("rendering/environment/defaults/default_clear_color", Color.BLACK))


var _hover := Vector2.ZERO   # where the pointer is (the mouse, or the controller's cursor)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_hover = event.position
		if _overlay:
			_overlay.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_window) and _window.visible:
		return
	if event is InputEventScreenTouch:
		_touch(event)
		return
	if event is InputEventScreenDrag:
		_touch_drag(event)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(1.12, mb.position)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(1.0 / 1.12, mb.position)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE or (mb.button_index == MOUSE_BUTTON_LEFT and (Input.is_key_pressed(KEY_SPACE) or tool == "move")):
			_panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin(_cell_at(mb.position), false)
			else:
				_end(_cell_at(mb.position))
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_begin(_cell_at(mb.position), true)
			else:
				_end(_cell_at(mb.position))
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			_cam.position -= mm.relative / _cam.zoom
		elif _painting:
			_drag(_cell_at(mm.position), Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))
		_overlay.queue_redraw()
	elif event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_Z and (k.ctrl_pressed or k.meta_pressed):
			_undo_once()


func _touch(e: InputEventScreenTouch) -> void:
	if e.pressed:
		_touches[e.index] = e.position
	else:
		_touches.erase(e.index)
	if _touches.size() >= 2:
		if _painting:
			_painting = false   # a second finger: moving, not painting
			_undo_once()
		var p: Array = _touches.values()
		_pinch_start = (p[0] as Vector2).distance_to(p[1])
		_zoom_start = _cam.zoom.x
		return
	if e.index != 0 and not _touches.is_empty():
		return
	if tool == "move":
		return
	if e.pressed:
		_begin(_cell_at(e.position), false)
	else:
		_end(_cell_at(e.position))


func _touch_drag(e: InputEventScreenDrag) -> void:
	var before: Vector2 = _touches.get(e.index, e.position)
	_touches[e.index] = e.position
	if _touches.size() >= 2:
		var p: Array = _touches.values()
		var d := (p[0] as Vector2).distance_to(p[1])
		_cam.position -= (e.position - before) / _cam.zoom / float(_touches.size())
		if _pinch_start > 10.0:
			_cam.zoom = Vector2.ONE * clampf(_zoom_start * d / _pinch_start, ZOOM_MIN, ZOOM_MAX)
	elif tool == "move":
		_cam.position -= (e.position - before) / _cam.zoom
	elif _painting:
		_drag(_cell_at(e.position), false)
	_overlay.queue_redraw()


func _zoom_at(f: float, screen: Vector2) -> void:
	var before := _world_at(screen)
	_cam.zoom = Vector2.ONE * clampf(_cam.zoom.x * f, ZOOM_MIN, ZOOM_MAX)
	_cam.position += before - _world_at(screen)
	_overlay.queue_redraw()


func _world_at(screen: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen


func _cell_at(screen: Vector2) -> Vector2i:
	var w := _world_at(screen) / CustomLevel.CELL
	return Vector2i(floori(w.x), floori(w.y))


# --- Using the tools --------------------------------------------------------------

func _begin(c: Vector2i, erasing: bool) -> void:
	_push_undo()
	_painting = true
	if tool == "rail" and not erasing:
		_rail_from = Vector2(c)
		_rail_to = Vector2(c)
		return
	if tool == "select" and not erasing:
		_undo.pop_back()   # just choosing, nothing changes yet
		_sel_a = c
		_sel_b = c
		_overlay.queue_redraw()
		return
	_apply(c, erasing)


func _drag(c: Vector2i, erasing: bool) -> void:
	if tool == "rail" and not erasing and _rail_from.x >= 0:
		_rail_to = Vector2(c)
		_overlay.queue_redraw()
		return
	if tool == "select" and not erasing and _sel_a.x >= 0:
		_sel_b = c
		_overlay.queue_redraw()
		return
	if erasing or tool in ["ground", "up", "down", "erase", "tile"]:
		_apply(c, erasing)


func _end(c: Vector2i) -> void:
	if not _painting:
		return
	_painting = false
	if tool == "rail" and _rail_from.x >= 0:
		_rail_to = Vector2(c)
		if _rail_from.distance_to(_rail_to) >= 1.0:
			var a := _rail_from if _rail_from.x <= _rail_to.x else _rail_to
			var b := _rail_to if _rail_from.x <= _rail_to.x else _rail_from
			data.objects.append({"t": "rail", "x": a.x, "y": a.y, "x2": b.x, "y2": b.y})
			_dirty_objects = true
		_rail_from = Vector2(-1, -1)
	if tool == "select" and _sel_a.x >= 0:
		_sel_b = c
		_open_selection()
	if _dirty_objects:
		_refresh_objects()
	_overlay.queue_redraw()


func _apply(c: Vector2i, erasing: bool) -> void:
	var inside := c.x >= 0 and c.y >= 0 and c.x < int(data.w) and c.y < int(data.h)
	if not inside:
		return
	if erasing or tool == "erase":
		if CustomLevel.cell(data, c.x, c.y) != CustomLevel.EMPTY:
			_put(c.x, c.y, CustomLevel.EMPTY)
		_erase_object_near(Vector2(c))
		return
	match tool:
		"ground":
			_put(c.x, c.y, CustomLevel.GROUND)
		"up":
			_put(c.x, c.y, CustomLevel.UP_LOW)
			_put(c.x + 1, c.y, CustomLevel.UP_HIGH)
		"down":
			_put(c.x, c.y, CustomLevel.DOWN_HIGH)
			_put(c.x + 1, c.y, CustomLevel.DOWN_LOW)
		"start":
			data.start = [c.x, c.y]
		"goal":
			data.goal = [c.x, c.y]
		"rings", "ring", "spring", "loop", "loop2", "pawn", "flapper":
			var o := {"t": tool, "x": float(c.x), "y": float(c.y)}
			if TURNS[_turn] != 0.0:
				o.r = deg_to_rad(TURNS[_turn])
			data.objects.append(o)
			_dirty_objects = true
		"pick":
			_pick_from(c)
			return
		"tile":
			CustomLevel.set_custom(data, c.x, c.y, _tile.duplicate())
			CustomLevel.paint_around(data, _map, c.x, c.y)
		"shape":
			if _piece.is_empty():
				_open_shapes()
				return
			CustomLevel.stamp(data, _piece, c)
			CustomLevel.paint_tiles(data, _map)
			_say(tr("Placed %s. Tap again for another, or Undo.") % _piece_name)
		"piece":
			if _piece.is_empty():
				_open_pieces()
				return
			CustomLevel.stamp(data, _piece, c)
			CustomLevel.paint_tiles(data, _map)
			_dirty_objects = true
			_say(tr("Placed %s. Tap again for another, or Undo.") % _piece_name)
	_overlay.queue_redraw()


func _put(x: int, y: int, what: String) -> void:
	CustomLevel.set_cell(data, x, y, what)
	CustomLevel.paint_around(data, _map, x, y)


func _erase_object_near(c: Vector2) -> void:
	for i in range(data.objects.size() - 1, -1, -1):
		var o: Dictionary = data.objects[i]
		var at := Vector2(float(o.x), float(o.y))
		var hit := at.distance_to(c) <= ERASE_REACH
		if o.t == "rail" and not hit:
			hit = _near_line(c, at, Vector2(float(o.x2), float(o.y2)))
		if hit:
			data.objects.remove_at(i)
			_dirty_objects = true
			return


func _near_line(p: Vector2, a: Vector2, b: Vector2) -> bool:
	return Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) <= ERASE_REACH


func _refresh_objects() -> void:
	_dirty_objects = false
	for part in ["Rings", "Enemies", "Rails", "Level"]:
		for n in _preview.get_node(part).get_children():
			if n != _map:
				n.free()
	CustomLevel.add_objects(data, _preview)


# --- Undo ------------------------------------------------------------------------

func _push_undo() -> void:
	_undo.append(data.duplicate(true))
	if _undo.size() > UNDO_STEPS:
		_undo.pop_front()


func _undo_once() -> void:
	if _undo.is_empty():
		return
	_load(_undo.pop_back(), false)


func _load(d: Dictionary, reset_view := true) -> void:
	data = d
	Test.maker_data = data
	CustomLevel.paint_tiles(data, _map)
	_refresh_objects()
	_show_look()
	if _name_edit:
		_name_edit.text = str(data.name)
	if reset_view:
		_cam.position = CustomLevel.to_world(Vector2(data.start[0] + 12, data.start[1] - 4))
	_overlay.queue_redraw()


# --- Drawing the grid, start and finish -----------------------------------------------

func _draw_overlay() -> void:
	var cell := CustomLevel.CELL
	var size := Vector2(int(data.w), int(data.h)) * cell
	if _cam.zoom.x > 0.22:
		var view := Rect2(_world_at(Vector2.ZERO), get_viewport_rect().size / _cam.zoom).intersection(Rect2(Vector2.ZERO, size))
		var x0 := floori(view.position.x / cell)
		var x1 := ceili(view.end.x / cell)
		var y0 := floori(view.position.y / cell)
		var y1 := ceili(view.end.y / cell)
		for x in range(x0, x1 + 1):
			_overlay.draw_line(Vector2(x * cell, y0 * cell), Vector2(x * cell, y1 * cell), GRID_COLOUR, 1.0 / _cam.zoom.x)
		for y in range(y0, y1 + 1):
			_overlay.draw_line(Vector2(x0 * cell, y * cell), Vector2(x1 * cell, y * cell), GRID_COLOUR, 1.0 / _cam.zoom.x)
	_overlay.draw_rect(Rect2(Vector2.ZERO, size), BOUNDS_COLOUR, false, 3.0 / _cam.zoom.x)
	_flag(Vector2(data.start[0], data.start[1]), Color(0.3, 0.9, 1.0), "START")
	_flag(Vector2(data.goal[0], data.goal[1]), Color(1.0, 0.85, 0.2), "FINISH")
	if _sel_a.x >= 0:
		var lo := Vector2(mini(_sel_a.x, _sel_b.x), mini(_sel_a.y, _sel_b.y))
		var hi := Vector2(maxi(_sel_a.x, _sel_b.x), maxi(_sel_a.y, _sel_b.y)) + Vector2.ONE
		_overlay.draw_rect(Rect2(lo * cell, (hi - lo) * cell), Color(0.4, 0.9, 1.0, 0.18))
		_overlay.draw_rect(Rect2(lo * cell, (hi - lo) * cell), Color(0.4, 0.9, 1.0, 0.9), false, 3.0 / _cam.zoom.x)
	if _rail_from.x >= 0:
		_overlay.draw_line((_rail_from + Vector2(0.5, 0.5)) * cell, (_rail_to + Vector2(0.5, 0.5)) * cell, Color(0.9, 0.9, 1.0), 6.0)
	# where the tool will go
	var c := _cell_at(_hover)
	if not Test.mobile:
		var w := 2 if tool in ["up", "down"] else 1
		_overlay.draw_rect(Rect2(Vector2(c) * cell, Vector2(w, 1) * cell), Color(1, 1, 1, 0.35), false, 2.0 / _cam.zoom.x)


func _flag(c: Vector2, col: Color, text: String) -> void:
	var cell := CustomLevel.CELL
	var base := (c + Vector2(0.5, 1.0)) * cell
	_overlay.draw_line(base, base - Vector2(0, cell * 3), col, 4.0)
	_overlay.draw_rect(Rect2(base - Vector2(0, cell * 3), Vector2(cell * 1.6, cell)), col)
	var font := ThemeDB.fallback_font
	if get_tree().root.theme and get_tree().root.theme.default_font:
		font = get_tree().root.theme.default_font
	_overlay.draw_string(font, base - Vector2(0, cell * 3.3), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, col)


# --- The buttons ------------------------------------------------------------------

func _fs() -> int:
	return MOBILE_FONT if Test.mobile else UI_FONT


func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 10
	add_child(_ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(root)
	# the tools: along the top on PC, along the bottom (where your thumbs are) on phones
	var bar := _panel(root)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE if Test.mobile else Control.PRESET_TOP_WIDE)
	if Test.mobile:
		bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_right = -(MOBILE_SIDE + 16) if Test.mobile else -240   # room for the side panel
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", 10 if Test.mobile else 6)
	tools.add_theme_constant_override("v_separation", 10 if Test.mobile else 6)
	if Test.mobile:
		var both := VBoxContainer.new()
		both.add_theme_constant_override("separation", 10)
		bar.add_child(both)
		var tabs := HBoxContainer.new()
		tabs.add_theme_constant_override("separation", 10)
		both.add_child(tabs)
		for g in GROUPS.size():
			var tb := _btn(tabs, GROUPS[g][0], _show_group.bind(g))
			tb.toggle_mode = true
			tb.add_theme_color_override("font_pressed_color", Color(0.4, 0.9, 1.0))
			_group_buttons.append(tb)
		both.add_child(tools)
		tabs.add_child(VSeparator.new())
	else:
		bar.add_child(tools)
	for t in TOOLS:
		var where: Control = tools
		if Test.mobile and t[0] == "move":
			where = tools.get_parent().get_child(0)   # phones: Move sits with the group tabs
		var b := _btn(where, t[1], _pick_tool.bind(t[0]))
		b.toggle_mode = true
		b.add_theme_color_override("font_pressed_color", Color(1.0, 0.85, 0.2))   # the tool you're on, in yellow
		b.add_theme_color_override("font_hover_pressed_color", Color(1.0, 0.85, 0.2))
		if Test.mobile:
			b.custom_minimum_size.x = MOBILE_TOOL_W
		_tool_buttons[t[0]] = b
	if Test.mobile:
		_show_group(0)
	# the rest down the right
	var side := _panel(root)
	side.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	side.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	side.custom_minimum_size = Vector2(MOBILE_SIDE if Test.mobile else 230, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10 if Test.mobile else 4)
	side.add_child(col)
	_name_edit = LineEdit.new()
	_name_edit.text = str(data.name)
	_name_edit.placeholder_text = "Level name"
	_name_edit.add_theme_font_size_override("font_size", _fs())
	_name_edit.custom_minimum_size.y = MOBILE_BTN_H if Test.mobile else 0
	_name_edit.text_changed.connect(func(t: String) -> void: data.name = t)
	var play := _btn(col, "PLAY", _play)
	play.add_theme_color_override("font_color", Color(0.4, 1.0, 0.5))
	_btn(col, "Undo", _undo_once)
	_turn_btn = _btn(col, "Turn: 0", _next_turn)
	if Test.mobile:
		# phones: zoom buttons, and the rest in a menu so the level has room
		var zoom := HBoxContainer.new()
		zoom.add_theme_constant_override("separation", 10)
		col.add_child(zoom)
		for z in [["-", 1.0 / 1.25], ["+", 1.25]]:
			var zb := _btn(zoom, z[0], _zoom_at.bind(z[1], get_viewport_rect().size * 0.5))
			zb.custom_minimum_size.x = 0
			zb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_btn(col, "Menu", _open_menu)
	else:
		col.add_child(_name_edit)
		col.move_child(_name_edit, 0)
		_menu_buttons(col)
	_status = Label.new()
	if Test.mobile:
		# phones: the hint goes top left, out of the way of the tool bar
		_status.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		_status.offset_left = 20
		_status.offset_top = 12
		_status.offset_right = -(MOBILE_SIDE + 30)
	else:
		_status.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		_status.offset_left = 20
		_status.offset_top = -50
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.add_theme_font_size_override("font_size", _fs())
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 8)
	root.add_child(_status)


# Save, share and the rest: down the side on PC, in the Menu on phones
func _menu_buttons(parent: Control) -> void:
	_btn(parent, "Save", _save)
	_btn(parent, "My levels", _open_levels)
	_btn(parent, "My runs", _open_runs)
	_btn(parent, "Level code", _open_code)
	_btn(parent, "Export file", _export_file)
	_btn(parent, "Import file", _import_file)
	_btn(parent, "Look", _open_look)
	_btn(parent, "Size", _open_size)
	_btn(parent, "New", _new)
	var runs := CheckBox.new()
	runs.text = "In runs"
	runs.tooltip_text = "Your saved levels show up as floors in normal runs"
	runs.button_pressed = CustomLevel.in_runs()
	runs.focus_mode = Control.FOCUS_NONE
	runs.custom_minimum_size.y = MOBILE_BTN_H if Test.mobile else 0
	runs.add_theme_font_size_override("font_size", _fs())
	runs.toggled.connect(func(on: bool) -> void:
		CustomLevel.set_in_runs(on)
		_say("Your saved levels will show up in runs." if on else "Your levels won't show up in runs."))
	parent.add_child(runs)
	_btn(parent, "Back", _back)


func _open_menu() -> void:
	var col := _popup("Menu")
	if _name_edit.get_parent():
		_name_edit.get_parent().remove_child(_name_edit)
	col.add_child(_name_edit)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	col.add_child(grid)
	_menu_buttons(grid)
	for c in grid.get_children():
		(c as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn(col, "Close", _close)


func _panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.set_content_margin_all(8)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


func _btn(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", _fs())
	b.custom_minimum_size = Vector2(MOBILE_BTN_W if Test.mobile else 0, MOBILE_BTN_H if Test.mobile else 40)
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _pick_tool(t: String) -> void:
	tool = t
	if t == "tile":
		_open_tiles()
	elif t == "shape":
		_open_shapes()
	elif t == "piece":
		_open_pieces()
	for k in _tool_buttons:
		_tool_buttons[k].button_pressed = k == t
	var tips := {"rail": "Drag from one end of the rail to the other.", "move": "Drag to look around.",
		"start": "Where you start. It needs ground under it.", "goal": "Where the finish (and the goal) is. It needs ground under it.",
		"up": "A slope going up to the right.", "down": "A slope going down to the right."}
	if tips.has(t):
		_say(tips[t])


func _say(text: String) -> void:
	if _status:
		_status.text = text


# PICK TILE: tap a square to paint with what's there (handy in a copy of one of the game's levels)
func _pick_from(c: Vector2i) -> void:
	var ch := CustomLevel.cell(data, c.x, c.y)
	match ch:
		CustomLevel.CUSTOM:
			_tile = CustomLevel.custom_at(data, c.x, c.y).duplicate()
			_use_tile()
			_pick_tool_quiet("tile")
			_say("Picked that tile. Paint with it, or Pick tile again.")
		CustomLevel.GROUND:
			_pick_tool_quiet("ground")
			_say("That's Ground.")
		CustomLevel.UP_LOW, CustomLevel.UP_HIGH:
			_pick_tool_quiet("up")
		CustomLevel.DOWN_HIGH, CustomLevel.DOWN_LOW:
			_pick_tool_quiet("down")
		_:
			_say("Nothing there to pick.")


# Change tool without opening its window
func _pick_tool_quiet(t: String) -> void:
	tool = t
	for k in _tool_buttons:
		_tool_buttons[k].button_pressed = k == t


func _use_tile() -> void:
	_recent.erase(_tile)
	_recent.push_front(_tile.duplicate())
	if _recent.size() > 12:
		_recent.pop_back()


# SELECT: what to do with the box
func _open_selection() -> void:
	var a := _sel_a
	var b := _sel_b
	var col := _popup(tr("Selected %d x %d squares") % [absi(b.x - a.x) + 1, absi(b.y - a.y) + 1])
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	col.add_child(grid)
	_btn(grid, "Copy", func() -> void:
		_clip = CustomLevel.cut(data, a, b)
		_ready_paste()
		_say("Copied. Tap where its top left should go (Pieces... to pick something else)."))
	_btn(grid, "Cut", func() -> void:
		_push_undo()
		_clip = CustomLevel.cut(data, a, b)
		CustomLevel.clear_box(data, a, b)
		_load(data, false)
		_ready_paste()
		_say("Cut. Tap where its top left should go."))
	_btn(grid, "Delete", func() -> void:
		_push_undo()
		CustomLevel.clear_box(data, a, b)
		_load(data, false)
		_end_select())
	_btn(grid, "Fill ground", func() -> void:
		_push_undo()
		CustomLevel.clear_box(data, a, b, CustomLevel.GROUND)
		_load(data, false)
		_end_select())
	_btn(grid, "Fill tile", func() -> void:
		_push_undo()
		var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
		var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				if x < int(data.w) and y < int(data.h) and x >= 0 and y >= 0:
					CustomLevel.set_custom(data, x, y, _tile.duplicate())
		_load(data, false)
		_end_select())
	_btn(grid, "Close", _end_select)


func _ready_paste() -> void:
	_piece = _clip
	_piece_name = "your copy"
	_close()
	_sel_a = Vector2i(-1, -1)
	_pick_tool_quiet("piece")
	_overlay.queue_redraw()


func _end_select() -> void:
	_close()
	_sel_a = Vector2i(-1, -1)
	_overlay.queue_redraw()


# Turn: the angle things are placed at
func _next_turn() -> void:
	_turn = (_turn + 1) % TURNS.size()
	_turn_btn.text = tr("Turn: %d") % int(TURNS[_turn])
	_say(tr("Springs and things you place now point %d degrees round.") % int(TURNS[_turn]))


# TILES: every tile in the game's tileset, the same ones its own levels are built from
func _open_tiles() -> void:
	var col := _popup("Tiles (the ones you used lately and the game's most used come first)")
	var flips := HBoxContainer.new()
	flips.add_theme_constant_override("separation", 10)
	col.add_child(flips)
	for f in [["Flip sideways", "h"], ["Flip upside down", "v"]]:
		var b := _btn(flips, f[0], func() -> void:
			if f[1] == "h":
				_flip_h = not _flip_h
			else:
				_flip_v = not _flip_v
			_tile[2] = _alt()
			_open_tiles())
		b.toggle_mode = true
		b.button_pressed = _flip_h if f[1] == "h" else _flip_v
		b.add_theme_color_override("font_pressed_color", Color(1.0, 0.85, 0.2))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 560 if Test.mobile else 460)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var grid := GridContainer.new()
	var size := 88 if Test.mobile else 56
	grid.columns = 10 if Test.mobile else 13
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	var src := _map.tile_set.get_source(0) as TileSetAtlasSource
	# the ones you used lately, then the game's levels' most used ones, then the rest
	var order: Array = []
	for t in _recent + CustomLevel.game_tiles():
		var at0 := Vector2i(int(t[0]), int(t[1]))
		if src.has_tile(at0) and not order.has(at0):
			order.append(at0)
	for i in src.get_tiles_count():
		if not order.has(src.get_tile_id(i)):
			order.append(src.get_tile_id(i))
	for at in order:
		var tex := AtlasTexture.new()
		tex.atlas = src.texture
		tex.region = src.get_tile_texture_region(at)
		var b := TextureButton.new()
		b.texture_normal = tex
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		b.custom_minimum_size = Vector2(size, size)
		b.flip_h = _flip_h
		b.flip_v = _flip_v
		b.focus_mode = Control.FOCUS_NONE
		if Vector2i(int(_tile[0]), int(_tile[1])) == at:
			b.modulate = Color(1.0, 0.9, 0.4)
		b.pressed.connect(func() -> void:
			_tile = [at.x, at.y, _alt(at)]
			_use_tile()
			_close()
			_say("Painting with that tile. Tiles... again to pick another."))
		var bg := ColorRect.new()   # so dark tiles show
		bg.color = Color(0.25, 0.25, 0.35)
		bg.custom_minimum_size = b.custom_minimum_size
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(bg)
		b.move_child(bg, 0)
		bg.show_behind_parent = true
		grid.add_child(b)
	_btn(col, "Close", _close)


# The tile's flipped version, if the tileset has it
func _alt(at := Vector2i(-1, -1)) -> int:
	if at.x < 0:
		at = Vector2i(int(_tile[0]), int(_tile[1]))
	var want := (1 if _flip_h else 0) + (2 if _flip_v else 0)   # the tileset's flips: 1 sideways, 2 upside down, 3 both
	var src := _map.tile_set.get_source(0) as TileSetAtlasSource
	return want if want > 0 and src.has_alternative_tile(at, want) else 0


# SLOPES & CURVES: the tileset's own shapes, whole
var _shape_flip := false
func _open_shapes() -> void:
	var col := _popup("Slopes & curves (tap one, then tap the level: its bottom left goes there)")
	var flip := _btn(col, "Mirrored", func() -> void:
		_shape_flip = not _shape_flip
		_open_shapes())
	flip.toggle_mode = true
	flip.button_pressed = _shape_flip
	flip.add_theme_color_override("font_pressed_color", Color(1.0, 0.85, 0.2))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 560 if Test.mobile else 460)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(grid)
	var src := _map.tile_set.get_source(0) as TileSetAtlasSource
	var pic := 180 if Test.mobile else 140
	for sh in CustomLevel.SHAPES:
		var r: Rect2i = sh[1]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(pic + 20, pic + 60)
		var box := VBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		b.add_child(box)
		var tex := AtlasTexture.new()
		tex.atlas = src.texture
		tex.region = Rect2(Vector2(r.position) * 16.0, Vector2(r.size) * 16.0)
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(pic, pic)
		tr.flip_h = _shape_flip
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(tr)
		var l := Label.new()
		l.text = sh[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", _fs() - 8)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(l)
		b.pressed.connect(func() -> void:
			_piece = CustomLevel.shape_piece(r, _shape_flip)
			_piece_name = sh[0]
			_pick_tool_quiet("shape")
			_close()
			_say(tr("Tap where the bottom left of %s goes.") % sh[0]))
		grid.add_child(b)
	_btn(col, "Close", _close)


# PIECES: the game's own levels (and sky routes) to stamp in, or to start from
func _open_pieces() -> void:
	var col := _popup("Pieces from the game's levels")
	var help := Label.new()
	help.text = "Place puts the piece in where you tap (its start on that square). Open starts a new level from it, to change however you like."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", _fs() - 4)
	col.add_child(help)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 520 if Test.mobile else 420)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 24)
	scroll.add_child(grid)
	for pc in CustomLevel.game_pieces():
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(row)
		var l := Label.new()
		l.text = pc[0]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", _fs() - 2)
		row.add_child(l)
		_small(_btn(row, "Place", func() -> void:
			var d := CustomLevel.from_chunk(pc[1])
			if d.is_empty():
				_say("That piece couldn't be read.")
				return
			_piece = d
			_piece_name = pc[0]
			tool = "piece"
			for k in _tool_buttons:
				_tool_buttons[k].button_pressed = k == "piece"
			_close()
			_say(tr("Tap where %s should start.") % pc[0])))
		_small(_btn(row, "Open", func() -> void:
			var d := CustomLevel.from_chunk(pc[1])
			if d.is_empty():
				return
			_push_undo()
			d.name = pc[0] + " copy"
			_load(d)
			_close()
			_say(tr("Opened a copy of %s. Change it however you like.") % pc[0])))
	_btn(col, "Close", _close)


# --- Play, save and share ------------------------------------------------------------

func _play() -> void:
	var p := CustomLevel.problem(data)
	if p != "":
		_say(p)
		return
	Test.maker_data = data
	Test.maker_play = data.duplicate(true)
	Test.maker_playing = true
	if Test.characterone == "":
		Test.characterone = "Sonic"
	Test.current_character_index = 0
	Test.level = 2
	Test.rings = 0
	get_tree().change_scene_to_file("res://Scenes/Level/test3.tscn")


func _save() -> void:
	if str(data.name).strip_edges() == "":
		data.name = "My Level"
	CustomLevel.save(data)
	_say(tr("Saved \"%s\".") % data.name)


func _new() -> void:
	_push_undo()
	_load(CustomLevel.blank())
	_say("A new level. (Undo brings the last one back.)")


func _back() -> void:
	Test.maker_data = data
	get_tree().change_scene_to_file("res://Scenes/Menu/character_select_screen.tscn")


func _export_file() -> void:
	FilePicker.save(self, CustomLevel.to_json(data).to_utf8_buffer(), CustomLevel.file_name(str(data.name)), func(err: String) -> void:
		_say(err if err != "" else tr("Exported \"%s\".") % data.name))


func _import_file() -> void:
	FilePicker.pick(self, [CustomLevel.FILE_EXT], "a level", func(paths: Array) -> void:
		if paths.is_empty():
			return
		var text := FileAccess.get_file_as_string(paths[0])
		var r := CustomLevel.run_from_json(text)
		if not r.is_empty():
			CustomLevel.save_run(r)
			_say(tr("Got the run \"%s\" (%d levels). It's in My runs.") % [r.name, r.levels.size()])
			return
		var d := CustomLevel.from_json(text)
		if d.is_empty():
			_say("That file isn't a level or a run.")
			return
		_push_undo()
		_load(d)
		_say(tr("Imported \"%s\". Save it to keep it.") % d.name))


# A window in the middle of the screen
func _popup(title: String) -> VBoxContainer:
	_close()
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.get_child(0).add_child(holder)
	var shade := ColorRect.new()   # clicks outside the window don't reach the level
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(center)
	var p := _panel(center)
	(p.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = Color(PANEL_BG, 1.0)
	p.custom_minimum_size = Vector2(1000 if Test.mobile else 800, 0)
	_window = holder
	var col := VBoxContainer.new()
	p.add_child(col)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", _fs() + 6)
	col.add_child(l)
	return col


func _close() -> void:
	if is_instance_valid(_window):
		if _name_edit and _window.is_ancestor_of(_name_edit):
			_name_edit.get_parent().remove_child(_name_edit)   # kept for next time
		_window.queue_free()
		_window = null


func _open_code() -> void:
	var col := _popup("Level code")
	var help := Label.new()
	help.text = "Copy this code to share your level, or paste someone's code and press Load."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", _fs() - 2)
	col.add_child(help)
	var box := TextEdit.new()
	box.text = CustomLevel.to_code(data)
	box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.custom_minimum_size = Vector2(0, 220)
	box.add_theme_font_size_override("font_size", 24 if Test.mobile else 16)
	col.add_child(box)
	var row := HBoxContainer.new()
	col.add_child(row)
	_btn(row, "Copy", func() -> void:
		DisplayServer.clipboard_set(CustomLevel.to_code(data))
		_say("Code copied."))
	_btn(row, "Paste", func() -> void: box.text = DisplayServer.clipboard_get())
	_btn(row, "Load", func() -> void:
		var r := CustomLevel.run_from_code(box.text)
		if not r.is_empty():
			CustomLevel.save_run(r)
			_say(tr("Got the run \"%s\" (%d levels). It's in My runs.") % [r.name, r.levels.size()])
			_open_runs()
			return
		var d := CustomLevel.from_code(box.text)
		if d.is_empty():
			_say("That code didn't work. Check it's all there.")
			return
		_push_undo()
		_load(d)
		_close()
		_say(tr("Loaded \"%s\". Save it to keep it.") % d.name))
	_btn(row, "Close", _close)


# --- Your own runs: your levels in order, as the normal floors of a whole run -------------

var _run: Dictionary = {}

func _open_runs() -> void:
	var col := _popup("My runs")
	var help := Label.new()
	help.text = tr("A run is your levels in order, played as the floors of a whole run (the bosses, rest areas and Salvage stay). It needs at least %d levels, one for each floor of the story.") % CustomLevel.run_min()
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", _fs() - 4)
	col.add_child(help)
	var runs := CustomLevel.saved_runs()
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, mini(runs.size(), 4) * ((MOBILE_BTN_H + 12) if Test.mobile else 58))
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for r in runs:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		list.add_child(row)
		var l := Label.new()
		l.text = "%s (%d)" % [r.name, r.levels.size()]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		l.add_theme_font_size_override("font_size", _fs())
		row.add_child(l)
		_small(_btn(row, "Play", _play_run.bind(r)))
		_small(_btn(row, "Edit", func() -> void: _edit_run(r)))
		_small(_btn(row, "Code", func() -> void: _show_run_code(r)))
		_small(_btn(row, "File", func() -> void:
			FilePicker.save(self, CustomLevel.run_to_json(r).to_utf8_buffer(), CustomLevel.file_name(str(r.name) + " run"), func(err: String) -> void:
				_say(err if err != "" else tr("Exported the run \"%s\".") % r.name))))
		_small(_btn(row, "Delete", func() -> void:
			CustomLevel.delete_run(str(r.name))
			_open_runs()))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 10)
	col.add_child(bottom)
	_btn(bottom, "New run", func() -> void: _edit_run(CustomLevel.blank_run()))
	_btn(bottom, "Close", _close)


func _small(b: Button) -> void:
	if Test.mobile:
		b.custom_minimum_size.x = 130


func _edit_run(r: Dictionary) -> void:
	_run = r.duplicate(true)
	_run_editor()


func _run_editor() -> void:
	var col := _popup("Run")
	var name_edit := LineEdit.new()
	name_edit.text = str(_run.name)
	name_edit.placeholder_text = "Run name"
	name_edit.add_theme_font_size_override("font_size", _fs())
	name_edit.custom_minimum_size.y = MOBILE_BTN_H if Test.mobile else 0
	name_edit.text_changed.connect(func(t: String) -> void: _run.name = t)
	col.add_child(name_edit)
	var count := Label.new()
	var n: int = _run.levels.size()
	count.text = "%d levels, needs at least %d%s" % [n, CustomLevel.run_min(), "  (ready)" if n >= CustomLevel.run_min() else ""]
	count.add_theme_color_override("font_color", Color(0.4, 1.0, 0.5) if n >= CustomLevel.run_min() else Color(1.0, 0.7, 0.3))
	count.add_theme_font_size_override("font_size", _fs())
	col.add_child(count)
	var lists := HBoxContainer.new()
	lists.add_theme_constant_override("separation", 16)
	col.add_child(lists)
	# in the run, in order (the floor each one is)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lists.add_child(left)
	_head(left, "In the run")
	var ls := ScrollContainer.new()
	ls.custom_minimum_size = Vector2(0, 5 * ((MOBILE_BTN_H + 10) if Test.mobile else 50))
	left.add_child(ls)
	var lcol := VBoxContainer.new()
	lcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ls.add_child(lcol)
	for i in _run.levels.size():
		var row := HBoxContainer.new()
		lcol.add_child(row)
		var fl: int = CustomLevel.RUN_FLOORS[i % CustomLevel.RUN_FLOORS.size()]
		var l := Label.new()
		l.text = tr("Floor %d: %s") % [fl, _run.levels[i].name]
		l.clip_text = true
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", _fs() - 4)
		row.add_child(l)
		_small(_btn(row, "Up", func() -> void:
			if i > 0:
				var t = _run.levels[i - 1]
				_run.levels[i - 1] = _run.levels[i]
				_run.levels[i] = t
			_run_editor()))
		_small(_btn(row, "Out", func() -> void:
			_run.levels.remove_at(i)
			_run_editor()))
	# your saved levels, to add
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lists.add_child(right)
	_head(right, "Your levels")
	var rs := ScrollContainer.new()
	rs.custom_minimum_size = ls.custom_minimum_size
	right.add_child(rs)
	var rcol := VBoxContainer.new()
	rcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.add_child(rcol)
	var mine := CustomLevel.saved()
	if mine.is_empty():
		var l := Label.new()
		l.text = "Save some levels first."
		l.add_theme_font_size_override("font_size", _fs() - 4)
		rcol.add_child(l)
	for d in mine:
		var row := HBoxContainer.new()
		rcol.add_child(row)
		var l := Label.new()
		l.text = str(d.name)
		l.clip_text = true
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", _fs() - 4)
		row.add_child(l)
		_small(_btn(row, "Add", func() -> void:
			_run.levels.append(d)
			_run_editor()))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 10)
	col.add_child(bottom)
	_btn(bottom, "Save run", func() -> void:
		if str(_run.name).strip_edges() == "":
			_run.name = "My Run"
		CustomLevel.save_run(_run)
		_say(tr("Saved the run \"%s\".") % _run.name)
		_open_runs())
	_btn(bottom, "Play", func() -> void: _play_run(_run))
	_btn(bottom, "Back", _open_runs)


func _head(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", _fs())
	parent.add_child(l)


func _show_run_code(r: Dictionary) -> void:
	var col := _popup("Run code: " + str(r.name))
	var box := TextEdit.new()
	box.text = CustomLevel.run_to_code(r)
	box.editable = false
	box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.custom_minimum_size = Vector2(0, 240)
	box.add_theme_font_size_override("font_size", 24 if Test.mobile else 16)
	col.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	_btn(row, "Copy", func() -> void:
		DisplayServer.clipboard_set(box.text)
		_say("Run code copied. Paste it in Level code to load it."))
	_btn(row, "Back", _open_runs)


func _play_run(r: Dictionary) -> void:
	var p := CustomLevel.run_problem(r)
	if p != "":
		_say(p)
		return
	Test.maker_data = data
	Test.custom_run = r.levels.duplicate(true)
	Test.maker_playing = false
	Test.maker_play = {}
	Test.boss_rush = false
	if Test.characterone == "":
		Test.characterone = "Sonic"
	Test.current_character_index = 0
	Test.level = 0
	Test.rings = 0
	Test.meter = 100
	get_tree().change_scene_to_file("res://Scenes/Level/test3.tscn")


func _open_levels() -> void:
	var col := _popup("My levels")
	var levels := CustomLevel.saved()
	if levels.is_empty():
		var l := Label.new()
		l.text = "No saved levels yet. Press Save to keep the one you're making."
		l.add_theme_font_size_override("font_size", _fs() - 2)
		col.add_child(l)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, mini(levels.size(), 5) * ((MOBILE_BTN_H + 12) if Test.mobile else 58))
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for d in levels:
		var row := HBoxContainer.new()
		list.add_child(row)
		var l := Label.new()
		l.text = str(d.name)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", _fs())
		row.add_child(l)
		_btn(row, "Open", func() -> void:
			_push_undo()
			_load(d)
			_close()
			_say(tr("Opened \"%s\".") % d.name))
		_btn(row, "Delete", func() -> void:
			CustomLevel.delete(str(d.name))
			_open_levels())
	_btn(col, "Close", _close)


# The background and the ground's look
func _open_look() -> void:
	var col := _popup("Look")
	var bl := Label.new()
	bl.text = "Background"
	bl.add_theme_font_size_override("font_size", _fs())
	col.add_child(bl)
	var bgs := HFlowContainer.new()
	bgs.add_theme_constant_override("h_separation", 10)
	bgs.add_theme_constant_override("v_separation", 10)
	col.add_child(bgs)
	var names := ["The floor's own"] + CustomLevel.background_names()
	for i in names.size():
		var b := _btn(bgs, names[i], func() -> void:
			data.bg = i - 1
			_show_look()
			_open_look())
		b.toggle_mode = true
		b.button_pressed = int(data.get("bg", -1)) == i - 1
		b.add_theme_color_override("font_pressed_color", Color(1.0, 0.85, 0.2))
	var tl := Label.new()
	tl.text = "Ground"
	tl.add_theme_font_size_override("font_size", _fs())
	col.add_child(tl)
	var tiles := HFlowContainer.new()
	tiles.add_theme_constant_override("h_separation", 10)
	tiles.add_theme_constant_override("v_separation", 10)
	col.add_child(tiles)
	for t in CustomLevel.TILE_CHOICES:
		var b := _btn(tiles, t[1], func() -> void:
			data.tiles = t[0]
			_show_look()
			_open_look())
		b.toggle_mode = true
		b.button_pressed = int(data.get("tiles", 0)) == t[0]
		b.add_theme_color_override("font_pressed_color", Color(1.0, 0.85, 0.2))
	var note := Label.new()
	note.text = "You see the background, and the stage looks on the ground, when you play. Classic ground looks the same here as in the game."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", _fs() - 6)
	col.add_child(note)
	_btn(col, "Close", _close)


# The classic ground colours show while you build (the backgrounds and stage looks show when you play)
func _show_look() -> void:
	var ts: TileSet = CustomLevel.TILESET.duplicate()
	var src := ts.get_source(0) as TileSetAtlasSource
	var classic: Dictionary = CustomLevel.MAP_SCRIPT.CLASSIC
	src.texture = classic.get(int(data.get("tiles", 0)), classic[-1])
	_map.tile_set = ts


func _open_size() -> void:
	var col := _popup("Level size (squares)")
	var sizes := {"w": int(data.w), "h": int(data.h)}
	for k in [["w", "Wide", 30, CustomLevel.MAX_W], ["h", "Tall", 16, CustomLevel.MAX_H]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		col.add_child(row)
		var name_l := Label.new()
		name_l.text = k[1]
		name_l.custom_minimum_size.x = 160
		name_l.add_theme_font_size_override("font_size", _fs())
		row.add_child(name_l)
		var val := Label.new()
		val.text = str(sizes[k[0]])
		val.custom_minimum_size.x = 120
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		val.add_theme_font_size_override("font_size", _fs())
		for step in [-10, -1, 1, 10]:
			var b := _btn(row, ("+" if step > 0 else "") + str(step), func() -> void:
				sizes[k[0]] = clampi(sizes[k[0]] + step, k[2], k[3])
				val.text = str(sizes[k[0]]))
			b.custom_minimum_size.x = 110 if Test.mobile else 70
			if step == -1:
				row.add_child(val)
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 12)
	col.add_child(r2)
	_btn(r2, "Apply", func() -> void:
		_push_undo()
		_resize(sizes.w, sizes.h)
		_close())
	_btn(r2, "Close", _close)


# Wider or narrower keeps the left; taller or shorter keeps the bottom (where the ground is)
func _resize(nw: int, nh: int) -> void:
	var rows := []
	var dy := nh - int(data.h)
	for y in nh:
		var old_y := y - dy
		var row := ""
		if old_y >= int(data.h):
			row = CustomLevel.GROUND.repeat(nw)   # new rows at the bottom are ground
		elif old_y < 0:
			row = CustomLevel.EMPTY.repeat(nw)    # new rows at the top are air
		else:
			row = str(data.rows[old_y])
			var last := row[row.length() - 1]
			var more := CustomLevel.EMPTY if last == CustomLevel.EMPTY else CustomLevel.GROUND
			row = (row + more.repeat(maxi(nw - row.length(), 0))).substr(0, nw)
		rows.append(row)
	data.w = nw
	data.h = nh
	data.rows = rows
	data.start = [mini(int(data.start[0]), nw - 1), clampi(int(data.start[1]) + dy, 0, nh - 1)]
	data.goal = [mini(int(data.goal[0]), nw - 1), clampi(int(data.goal[1]) + dy, 0, nh - 1)]
	for o in data.objects:
		o.y = float(o.y) + dy
		if o.has("y2"):
			o.y2 = float(o.y2) + dy
	data.objects = data.objects.filter(func(o): return float(o.x) < nw and float(o.y) >= 0 and float(o.y) < nh)
	_load(data, false)
