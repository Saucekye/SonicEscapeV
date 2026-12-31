extends CanvasLayer
# What a character can do: on character select (whoever you point at, until you pick them)
# and in the pause menu (whoever you're playing as)

const ROOM := Rect2(0.38, 0.12, 0.38, 0.62)   # character select: where it may go (share of the screen)
const FONT_SIZE := 30

# Ability scene -> [name, how, where]. Grouped under "On the ground" / "In the air" so the
# how can stay short. {jump} {dash} {trick} {up} {down} become the button with your key
const MOVES := {
	"spin_dash": ["Spin Dash", "Hold {down}, tap {jump}", "ground"],
	"peelout": ["Peel Out", "Hold {up}, tap {jump}", "ground"],
	"meter_charge": ["Charge Meter", "Hold {up}, hold {jump}", "ground"],
	"ground_boost": ["Boost", "Hold {dash} while running", "ground"],
	"homing_attack": ["Homing Attack", "{jump} near an enemy", "air"],
	"flick": ["Air Dash", "{jump}", "air"],
	"double_jump": ["Double Jump", "{jump}", "air"],
	"fly": ["Fly", "{jump}, hold to keep flying", "air"],
	"glide": ["Glide", "Hold {jump}", "air"],
	"hover": ["Hover", "Hold {jump}", "air"],
	"drop_dash": ["Drop Dash", "Hold {jump} as you land", "air"],
	"airspin": ["Air Boost", "{dash}", "air"],
	"airup": ["Up Boost", "{up} + {dash}", "air"],
	"airspinup": ["Up Boost", "{up} + {dash}", "air"],
	"swipe_attack": ["Swipe", "{dash}", "air"],
	"stomp": ["Stomp", "{down} + {dash}", "air"],
	"trick": ["Tricks", "{trick}", "air"],
	"wall_jump": ["Wall Jump", "{jump} off a wall", "other"],
	"wall_climb": ["Wall Climb", "Glide into a wall", "other"],
	"psychokinesis": ["Psychokinesis", "{dash} to grab, again to throw", "air"],
	"third_jump": ["Third Jump", "{jump} after the double jump", "air"],
	"tornado": ["Tornado", "{up} + {dash}", "air"],
	"drill": ["Drill", "Hold {dash} into the ground", "other"],
	"flight": ["Flight", "{up} + {dash}", "air"],
	"super_flight": ["Super Flight", "{dash} in the air", "super"],
}
const GROUPS := [["ground", "ON THE GROUND"], ["air", "IN THE AIR"], ["other", "ALSO"], ["super", "WHEN SUPER"]]

# Moves that aren't their own part of the character's scene, and ones a character's scene has but they don't use
const EXTRA := {
	"Amy": ["third_jump"],
	"Tails": ["tornado"],
	"Knuckles": ["drill"],
	"Silver": ["flight", "super_flight"],
	"Sonic": ["super_flight"],
	"Blaze": ["super_flight"],
	"MetalSonic": ["super_flight"],
}
const SKIP := {"Surge": ["drop_dash"]}
# Order they're listed in (spin_dash: everyone has it)
const ORDER := ["spin_dash", "peelout", "meter_charge", "ground_boost", "homing_attack", "flick", "double_jump", "fly", "glide", "hover",
	"drop_dash", "airspin", "airup", "airspinup", "swipe_attack", "third_jump", "tornado", "flight", "psychokinesis", "stomp", "trick",
	"wall_jump", "wall_climb", "drill", "super_flight"]

const GAME_FONT := preload("res://Fonts/diest64.ttf")   # the game's font,
const TIGHTER := -3          # with the letters a little closer so it reads easier
const SPACE_WIDER := -2

var _panel: PanelContainer
var _title: Label
var _list: GridContainer
var _hovered: Node = null
var _picked: Node = null
var _plain: FontVariation
var _bold: FontVariation
static var _cache := {}          # scene path -> [ability keys]


# Character select: follows the portraits
func setup(screen: Node) -> void:
	layer = 5
	_build()
	for c in screen.find_children("*", "SelectableCharacter", true, false):
		c.sprite_hovered.connect(func(s): _hovered = s; _refresh())
		c.sprite_unhovered.connect(func(s):
			if _hovered == s:
				_hovered = null
				_picked = null   # point at them again to see it again
			_refresh())
		# Picked: it goes away (you've chosen, it'd only be in the way)
		c.sprite_selected.connect(func(s): _picked = s; _refresh())
	_refresh()


# Pause menu: the character you're playing as, beside the menu
func setup_pause() -> void:
	layer = 129
	_build()
	_panel.visible = false


# Fits it into whichever room lets it be biggest (shrinking if it has to)
func show_player(p: Node, rooms: Array) -> void:
	if p == null or not is_instance_valid(p):
		_panel.visible = false
		return
	var id := _id_for(p)
	_fill(Content.display_name(id) if id != "" else str(p.name), _adjust(id, _abilities_in_node(p)), rooms[0].position)
	_fit_into.call_deferred(rooms)


func _fit_into(rooms: Array) -> void:
	_panel.reset_size()
	var sz := _panel.size
	var best := -1.0
	var room: Rect2
	for r: Rect2 in rooms:
		var k := minf(1.0, minf(r.size.x / maxf(sz.x, 1.0), r.size.y / maxf(sz.y, 1.0)))
		if k > best:
			best = k
			room = r
	_panel.scale = Vector2(best, best)
	_panel.position = room.position + (room.size - sz * best) * 0.5


func hide_card() -> void:
	if _panel:
		_panel.visible = false


func _id_for(p: Node) -> String:
	for e in Content.characters():
		if e.scene and e.scene.resource_path == p.scene_file_path:
			return e.id
	return ""


func _build() -> void:
	_plain = FontVariation.new()
	_plain.base_font = GAME_FONT
	_plain.spacing_glyph = TIGHTER
	_plain.spacing_space = SPACE_WIDER
	_bold = FontVariation.new()
	_bold.base_font = GAME_FONT
	_bold.spacing_glyph = TIGHTER
	_bold.spacing_space = SPACE_WIDER
	_bold.variation_embolden = 0.6
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0, 0, 0, 0.7)
	st.set_corner_radius_all(10)
	st.set_content_margin_all(18)
	_panel.add_theme_stylebox_override("panel", st)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", FONT_SIZE + 4)
	_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_title)
	_list = GridContainer.new()   # move | how
	_list.columns = 2
	_list.add_theme_constant_override("h_separation", 18)
	_list.add_theme_constant_override("v_separation", 6)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_list)


func _text(size: int, color: Color, bold: bool) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", _bold if bold else _plain)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _rich() -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.add_theme_font_override("normal_font", _plain)
	r.add_theme_font_override("bold_font", _bold)
	r.add_theme_font_size_override("normal_font_size", FONT_SIZE)
	r.add_theme_font_size_override("bold_font_size", FONT_SIZE)
	r.add_theme_color_override("default_color", Color.WHITE)
	r.add_theme_color_override("font_outline_color", Color.BLACK)
	r.add_theme_constant_override("outline_size", 6)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _refresh() -> void:
	var who: Node = _hovered if is_instance_valid(_hovered) and _hovered != _picked else null
	if who == null:
		_panel.visible = false
		return
	var id := str(who.name)
	var scene := Content.character_scene(id)
	var vp := get_viewport().get_visible_rect().size
	var room := Rect2(vp * ROOM.position, vp * ROOM.size)
	_fill(Content.display_name(id), _adjust(id, _abilities_in_scene(scene)), room.position)
	_fit_into.call_deferred([room])


func _fill(title: String, keys: Array, at: Vector2) -> void:
	_title.text = title.to_upper()
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	keys = ["spin_dash"] + keys
	for g in GROUPS:
		var first := true
		for key in keys:
			if MOVES[key][2] != g[0]:
				continue
			if first:
				first = false
				var head := _text(FONT_SIZE - 10, Color(1, 1, 1, 0.5), false)
				head.text = g[1]
				_list.add_child(head)
				_list.add_child(Control.new())
			var name := _text(FONT_SIZE, Color(0.6, 0.9, 1.0), true)
			name.text = MOVES[key][0]
			_list.add_child(name)
			var how := _rich()
			how.text = _keys(tr(MOVES[key][1]))
			_list.add_child(how)
	_panel.visible = true
	_panel.position = at
	_panel.scale = Vector2.ONE
	_panel.size = Vector2.ZERO
	_panel.reset_size.call_deferred()


func _process(_delta: float) -> void:
	if layer == 5 and _panel.visible and Pause.visible:
		_panel.visible = false   # character select: the settings page is open
	elif layer == 5 and not _panel.visible and not Pause.visible and is_instance_valid(_hovered) and _hovered != _picked:
		_refresh()


# What's in a character's scene, read without making one
static func _abilities_in_scene(scene: PackedScene) -> Array:
	if scene == null:
		return []
	if _cache.has(scene.resource_path):
		return _cache[scene.resource_path]
	var found := {}
	var state := scene.get_state()
	for i in state.get_node_count():
		var inst := state.get_node_instance(i)
		if inst:
			found[inst.resource_path.get_file().get_basename()] = true
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == "script":
				var sc = state.get_node_property_value(i, p)
				if sc is Script:
					found[sc.resource_path.get_file().get_basename()] = true
	var out := _ordered(found)
	_cache[scene.resource_path] = out
	return out


# What the character you're playing as has right now
static func _abilities_in_node(p: Node) -> Array:
	var found := {}
	for c in p.get_children():
		if c.scene_file_path != "":
			found[c.scene_file_path.get_file().get_basename()] = true
		if c.get_script():
			found[c.get_script().resource_path.get_file().get_basename()] = true
	return _ordered(found)


static func _adjust(id: String, keys: Array) -> Array:
	var found := {}
	for k in keys:
		found[k] = true
	for k in EXTRA.get(id, []):
		found[k] = true
	for k in SKIP.get(id, []):
		found.erase(k)
	return _ordered(found)


static func _ordered(found: Dictionary) -> Array:
	var out: Array = []
	for key in ORDER:
		if found.has(key):
			out.append(key)
	return out


# "{jump}" -> "Jump" with your key next to it in a little box
func _keys(text: String) -> String:
	for pair in [["{jump}", "ui_accept", "Jump"], ["{dash}", "airspin", "Dash"], ["{trick}", "trick", "Trick"],
			["{up}", "ui_up", "Up"], ["{down}", "ui_down", "Down"]]:
		if text.contains(pair[0]):
			var key := _key_name(pair[1])
			var chip := "[b]%s[/b]" % tr(pair[2])
			if key != "" and key.to_lower() != pair[2].to_lower():
				chip += " [bgcolor=#ffffff2a][color=#ffe066] %s [/color][/bgcolor]" % key
			text = text.replace(pair[0], chip)
	return text


func _key_name(action: String) -> String:
	if Test.mobile or not InputMap.has_action(action):
		return ""
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			var code: int = e.keycode if e.keycode != 0 else (e.physical_keycode if OS.has_feature("web") else DisplayServer.keyboard_get_keycode_from_physical(e.physical_keycode))
			return OS.get_keycode_string(code)
	return ""
