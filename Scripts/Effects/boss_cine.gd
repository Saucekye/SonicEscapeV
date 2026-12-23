extends Node
# Film touches for a boss fight's big moments: black bars, the camera closing in on someone (whole pixels),
# a name card, a frozen beat. The boss calls these when it wants them (Super Metal Sonic does).

@export var bars_size := 0.1             ## black bars, part of the screen height each
@export var push := 1.25                 ## how far the camera closes in (rounded to whole pixels)
@export var lean := 0.35               ## how far it leans toward him (only if camera_moves)
@export var camera_moves := false      ## the camera closing in on him for big moments (off: it could leave you off screen)

const FONT := preload("res://Fonts/diest64.ttf")

var _layer: CanvasLayer
var _top: ColorRect
var _bottom: ColorRect
var _bar_k := 0.0
var _bar_on := false
var _bar_speed := 4.0
var _cam: Camera2D
var _cam_zoom := Vector2.ONE
var _cam_offset := Vector2.ZERO
var _cam_on := false
var _on: Node2D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 85        # under dialogue boxes (100)
	add_child(_layer)
	for i in 2:
		var r := ColorRect.new()
		r.color = Color.BLACK
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer.add_child(r)
	_top = _layer.get_child(0)
	_bottom = _layer.get_child(1)


func _exit_tree() -> void:
	close_in(false, 0.0)


func bars(on: bool, time := 0.3) -> void:
	_bar_on = on
	_bar_speed = 1.0 / maxf(time, 0.01)


func _process(delta: float) -> void:
	var real := delta / maxf(Engine.time_scale, 0.001)   # same pace in slow motion
	_bar_k = move_toward(_bar_k, 1.0 if _bar_on else 0.0, real * _bar_speed)
	var vp := _layer.get_viewport().get_visible_rect().size
	var h := roundf(vp.y * bars_size * (1.0 - pow(1.0 - _bar_k, 2.0)))
	_top.position = Vector2.ZERO
	_top.size = Vector2(vp.x, h)
	_bottom.position = Vector2(0, vp.y - h)
	_bottom.size = Vector2(vp.x, h)
	_layer.visible = h > 0.0
	if _cam_on and is_instance_valid(_cam) and is_instance_valid(_on):
		var want := _cam_offset + (_on.global_position - _cam.get_screen_center_position() + _cam.offset - _cam_offset) * lean
		_cam.offset = _cam.offset.lerp(want, minf(real * 3.0, 1.0)).round()


# The camera closes in on "who" (or lets go)
func close_in(on: bool, time: float, who: Node2D = null) -> void:
	if not camera_moves and not _cam_on:
		return   # the camera stays on you
	if who:
		_on = who
	var cam := get_viewport().get_camera_2d() if is_inside_tree() else null
	if on and not _cam_on and cam:
		_cam = cam
		_cam_zoom = cam.zoom
		_cam_offset = cam.offset
		_cam_on = true
		var tw := cam.create_tween().set_ignore_time_scale(true)
		tw.tween_property(cam, "zoom", _pixel_zoom(cam, push), maxf(time, 0.01)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	elif not on and _cam_on:
		_cam_on = false
		if is_instance_valid(_cam):
			if time <= 0.0:
				_cam.zoom = _cam_zoom
				_cam.offset = _cam_offset
				return
			var tw := _cam.create_tween().set_ignore_time_scale(true).set_parallel(true)
			tw.tween_property(_cam, "zoom", _cam_zoom, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.tween_property(_cam, "offset", _cam_offset, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _pixel_zoom(cam: Camera2D, by: float) -> Vector2:
	var apws: float = cam.get("art_pixel_world_size") if cam.get("art_pixel_world_size") else 1.125
	var stretch: float = cam.call("_screen_stretch") if cam.has_method("_screen_stretch") else 1.0
	var n: float = maxf(1.0, roundf(cam.zoom.x * apws * stretch))
	var n2: float = maxf(n + 1.0, roundf(n * by))
	return Vector2.ONE * n2 / (apws * stretch)


# A name across the lower screen, in from the side in hard steps, held, then out
func name_card(text: String, colour := Color(1.0, 0.86, 0.3), hold := 1.8) -> void:
	var card := Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(card)
	var vp := _layer.get_viewport().get_visible_rect().size
	var band := ColorRect.new()
	band.color = Color(0, 0, 0, 0.75)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(band)
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", 48)
	l.add_theme_color_override("font_color", colour)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(l)
	l.reset_size()
	var line := ColorRect.new()
	line.color = colour
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(line)
	var y := roundf(vp.y * 0.62)
	band.position = Vector2(0, y - 12)
	band.size = Vector2(vp.x, l.size.y + 24)
	line.size = Vector2(l.size.x, 4)
	var x := roundf(vp.x * 0.08)
	for k in [0.0, 0.55, 0.85, 1.0]:
		l.position = Vector2(roundf(lerpf(-l.size.x, x, k)), y)
		line.position = Vector2(l.position.x, y + l.size.y + 2)
		band.modulate.a = k
		await (Engine.get_main_loop() as SceneTree).create_timer(0.04, true, false, true).timeout
	await (Engine.get_main_loop() as SceneTree).create_timer(hold, true, false, true).timeout
	for k in [0.85, 0.55, 0.0]:
		if not is_instance_valid(card):
			return
		l.position.x = roundf(lerpf(vp.x, x, k))
		line.position.x = l.position.x
		band.modulate.a = k
		await (Engine.get_main_loop() as SceneTree).create_timer(0.04, true, false, true).timeout
	if is_instance_valid(card):   # (may be gone already)
		card.queue_free()


# The game stops for a beat (a big hit)
func freeze(time: float) -> void:
	var before := Engine.time_scale
	Engine.time_scale = 0.001
	await (Engine.get_main_loop() as SceneTree).create_timer(time, true, false, true).timeout
	if Engine.time_scale < 0.01:
		Engine.time_scale = before if before > 0.01 else 1.0
