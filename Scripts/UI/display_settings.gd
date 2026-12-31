extends Node
# Display and look settings

const SECTION := "display"
const SIZES := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3200, 1800), Vector2i(3840, 2160)]
const MODES := ["Windowed", "Fullscreen", "Exclusive Fullscreen"]
const FPS := [0, 30, 60, 120, 144, 165, 240]   # 0 = no cap
const GRAPHICS := ["High", "Medium", "Low"]
const LANGUAGES = ["en", "es", "pt_BR", "fr", "ja"]
const LANGUAGE_NAMES = ["English", "Español", "Português (Brasil)", "Français", "日本語"]

var window_mode := 1                  # MODES
var window_size := Vector2i(1600, 900)
var vsync := true
var max_fps := 0
var graphics := -1                    # GRAPHICS; -1 = not picked yet (Low on phones, High elsewhere)
var auto_drop := 0                    # not picked, and it stepped itself down for running slowly (1 Medium, 2 Low)
const SLOW_FPS := 40.0                # below this...
const SLOW_FOR := 6.0                 # ...for this many seconds in a level, it goes down a step by itself
var _slow := 0.0
var _scene: Node
var _settle := 0.0
var _dropped_in: Node                  # the level it last stepped down in (judged again from the next one)
var _scale_later := false
var _scene_at_apply: Node
var brightness := 1.0                 # 1 = as made; higher lifts the dark parts
var screen_shake := 1.0               # 0 = none
var stick_look := 1.0                 # controller look speed
var invert_look := false
var fov := 80.0                       # Salvage's first-person view, side to side
var salvage_ps1 := true              # Salvage's PS1 filter
var move_prompts := true              # the moves you can do right now, down the right side
var language = "en"
var lively_chats := true              # standing around chatting, the team moves about and acts it out (off: they stay idle)

var _bright_layer: CanvasLayer
var _bright: ColorRect

const BRIGHT_SHADER := """
shader_type canvas_item;
uniform sampler2D screen: hint_screen_texture, filter_nearest;
uniform float brightness = 1.0;
void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	COLOR = vec4(pow(max(c, vec3(0.0)), vec3(1.0 / brightness)), 1.0);
}
"""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_saved()
	apply()


# Desktop only: window size and mode mean nothing in a browser or on a phone
static func has_window() -> bool:
	return OS.has_feature("pc") and not OS.has_feature("web")


func load_saved() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(Test.SETTINGS_PATH) != OK:
		return
	window_mode = clampi(int(cfg.get_value(SECTION, "window_mode", window_mode)), 0, MODES.size() - 1)
	window_size = cfg.get_value(SECTION, "window_size", window_size)
	vsync = bool(cfg.get_value(SECTION, "vsync", vsync))
	max_fps = int(cfg.get_value(SECTION, "max_fps", max_fps))
	brightness = clampf(float(cfg.get_value(SECTION, "brightness", brightness)), 0.5, 2.0)
	screen_shake = clampf(float(cfg.get_value(SECTION, "screen_shake", screen_shake)), 0.0, 1.5)
	stick_look = clampf(float(cfg.get_value(SECTION, "stick_look", stick_look)), 0.2, 3.0)
	invert_look = bool(cfg.get_value(SECTION, "invert_look", invert_look))
	fov = clampf(float(cfg.get_value(SECTION, "fov", fov)), 60.0, 110.0)
	move_prompts = bool(cfg.get_value(SECTION, "move_prompts", move_prompts))
	lively_chats = bool(cfg.get_value(SECTION, "lively_chats", lively_chats))
	language = str(cfg.get_value(SECTION, "language", language))
	if not LANGUAGES.has(language):
		language = "en"
	salvage_ps1 = bool(cfg.get_value(SECTION, "salvage_ps1", salvage_ps1))
	graphics = clampi(int(cfg.get_value(SECTION, "graphics", graphics)), -1, GRAPHICS.size() - 1)
	auto_drop = clampi(int(cfg.get_value(SECTION, "auto_drop", 2 if cfg.get_value(SECTION, "auto_low", false) else 0)), 0, 2)


func save(key: String, value: Variant) -> void:
	set(key, value)
	var cfg := ConfigFile.new()
	cfg.load(Test.SETTINGS_PATH)
	cfg.set_value(SECTION, key, value)
	cfg.save(Test.SETTINGS_PATH)
	apply()


func apply() -> void:
	if has_window():
		_apply_window()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	var lo := low()
	# Medium: no bloom, floor reflections or blur, fewer particles, 60 fps at most
	# Low: no stage effects, drawn at the game's own size and scaled up, 60 fps at most
	Test.effects_enabled = not lo
	_scale_mode()
	Engine.max_fps = max_fps if (max_fps > 0 or level() == 0) else 60
	_apply_brightness()
	TranslationServer.set_locale(language)


# 0 High, 1 Medium, 2 Low
func level() -> int:
	if graphics >= 0:
		return graphics
	return 2 if bool(Test.mobile) else auto_drop


# Low graphics, for phones and weak computers
func low() -> bool:
	return level() == 2


# Medium: the stage's look, without the heavy parts
func medium() -> bool:
	return level() == 1


# Drawn at the game's size on Low; switched between levels, not in the middle of one
func _scale_mode() -> void:
	var want := Window.CONTENT_SCALE_MODE_VIEWPORT if low() else Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	if get_tree().root.content_scale_mode == want:
		return
	var scene := get_tree().current_scene
	if scene and scene.scene_file_path.ends_with("test3.tscn") and scene == _scene_at_apply:
		_scale_later = true
		return
	get_tree().root.content_scale_mode = want
	_scale_later = false


# Not picked yet and running slowly in a level: go down a step by itself
func _process(delta: float) -> void:
	if _scale_later and get_tree().current_scene != _scene_at_apply:
		_scene_at_apply = null
		_scale_mode()   # the next level is up
	if graphics != -1 or low() or get_tree().paused:
		return
	var scene := get_tree().current_scene
	if scene == null or not scene.scene_file_path.ends_with("test3.tscn"):
		_slow = 0.0
		return
	if scene == _dropped_in:
		return
	if scene != _scene:
		_scene = scene
		_settle = 4.0   # loading hitches don't count
	if _settle > 0.0:
		_settle -= delta
		return
	var want := SLOW_FPS if max_fps <= 0 else minf(SLOW_FPS, max_fps * 0.8)
	if Engine.get_frames_per_second() < want:
		_slow += delta
	else:
		_slow = maxf(_slow - delta * 2.0, 0.0)
	if _slow > SLOW_FOR:
		_scene_at_apply = scene   # keeps the screen as it is until the next level
		_slow = 0.0
		_dropped_in = scene
		save("auto_drop", level() + 1)
		_tell(tr("Graphics set to %s so the game runs smoother. Change it in Display & Controls.") % tr(GRAPHICS[level()]))


# A short note at the bottom of the screen
func _tell(text: String) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 126
	add_child(layer)
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	l.position.y -= 70
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	layer.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(4.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(layer.queue_free)


func _apply_window() -> void:
	var want: int = [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN,
		DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN][window_mode]
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)
	if want == DisplayServer.WINDOW_MODE_WINDOWED:
		var screen := DisplayServer.window_get_current_screen()
		var room := DisplayServer.screen_get_usable_rect(screen)
		var s := Vector2i(mini(window_size.x, room.size.x), mini(window_size.y, room.size.y))
		if DisplayServer.window_get_size() != s:
			DisplayServer.window_set_size(s)
			DisplayServer.window_set_position(room.position + (room.size - s) / 2)


# Window sizes that fit this screen
func sizes() -> Array:
	var room := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	var out: Array = []
	for s in SIZES:
		if s.x <= room.x and s.y <= room.y:
			out.append(s)
	if out.is_empty():
		out.append(SIZES[0])
	if not window_size in out:
		out.append(window_size)
	return out


# Brightness: a layer over everything that lifts
func _apply_brightness() -> void:
	var on := absf(brightness - 1.0) > 0.01
	if on and _bright_layer == null:
		_bright_layer = CanvasLayer.new()
		_bright_layer.layer = 127
		add_child(_bright_layer)
		_bright = ColorRect.new()
		_bright.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bright.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var sh := Shader.new()
		sh.code = BRIGHT_SHADER
		var mat := ShaderMaterial.new()
		mat.shader = sh
		_bright.material = mat
		_bright_layer.add_child(_bright)
	if _bright_layer:
		_bright_layer.visible = on
		(_bright.material as ShaderMaterial).set_shader_parameter("brightness", brightness)
