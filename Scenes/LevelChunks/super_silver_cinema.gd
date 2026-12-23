extends Node
# The Super Silver fight, shot like a film: black bars and the camera closing in on him for every big moment.
# - the intro: bars in, the camera slowly closes in on him; when it ends his name comes up
# - phase 1 ending (his fall): bars, the camera follows him down
# - phase 2 coming (the talking): bars stay till the fight's back on
# - phase 3: bars and a push in as his power erupts, then they snap away as the run starts
# - the end: the last hit freezes for a moment, bars, the camera on him
# Watches SuperSilverFight.gd (added by it), doesn't change how it plays.

@export var bars := 0.1                 ## black bars, part of the screen height each
@export var push := 1.25                ## how far the camera closes in (rounded to whole pixels)
@export var lean := 0.35               ## how far it leans toward him (only if camera_moves)
@export var camera_moves := false      ## the camera closing in on him for big moments (off: it could leave you off screen)
@export var name_text := "SUPER SILVER" ## the card when the fight starts
@export var show_name := false          ## show that card (off: no title card)
@export var name_time := 1.8            ## how long it stays up
@export var freeze := 0.22              ## the last hit holds this long (real seconds)

const FONT := preload("res://Fonts/diest64.ttf")

var fight: Node2D
var _layer: CanvasLayer
var _top: ColorRect
var _bottom: ColorRect
var _bars_on := false
var _cam: Camera2D
var _cam_zoom := Vector2.ONE
var _cam_offset := Vector2.ZERO
var _cam_on := false
var _was := {}            # last seen: begin, state, phase, dying


func _ready() -> void:
	fight = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 85        # under the dialogue box (100)
	add_child(_layer)
	_top = _bar()
	_bottom = _bar()


func _bar() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color.BLACK
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(r)
	return r


func _process(delta: float) -> void:
	if not is_instance_valid(fight):
		return
	var now := {
		"start": bool(fight.get("start")), "begin": bool(fight.get("begin")),
		"state": int(fight.get("state")), "phase": int(fight.get("phase")), "dying": bool(fight.get("dying")),
	}
	var S: Dictionary = fight.BossState
	if now != _was:
		var was := _was
		_was = now
		# the intro
		if now.start and not now.begin and not was.get("start", false):
			_set_bars(true)
			_close_in(true, 3.0)
		if now.begin and not was.get("begin", false):
			_set_bars(false)
			_close_in(false, 0.5)
			if show_name:
				_name_card()
		# phase 1 ends: he falls
		if now.state == S.FALLING and was.get("state") != S.FALLING:
			_set_bars(true)
			_close_in(true, 0.6)
		# the fight's back on after the talking
		if now.state == S.FLY and was.get("state") in [S.FALLING, S.PHASE2TRANSITION] and now.phase == 2:
			_set_bars(false)
			_close_in(false, 0.5)
		# phase 3: his power erupts, then the run
		# (no bars for phase 3: the screen flashes white and the run's straight on, super_silver_power.gd)
		if now.state == S.RUN and was.get("state") != S.RUN:
			_set_bars(false, 0.12)
			_close_in(false, 0.25)
		# the end
		if now.dying and not was.get("dying", false):
			_last_hit()
	# while you're actually fighting him, never any bars (or camera) in the way
	if now.begin and not now.dying and now.state in [S.FLY, S.ATTACK1, S.ATTACK2, S.ATTACK3, S.ATTACK4, S.RUN]:
		if _bars_on:
			_set_bars(false, 0.15)
		if _cam_on:
			_close_in(false, 0.2)
	_place_bars(delta)
	if _cam_on and is_instance_valid(_cam):
		_lean_on_him(delta)


# --- Black bars ---

var _bar_k := 0.0
var _bar_speed := 4.0

func _set_bars(on: bool, time := 0.3) -> void:
	_bars_on = on
	_bar_speed = 1.0 / maxf(time, 0.01)


func _place_bars(delta: float) -> void:
	_bar_k = move_toward(_bar_k, 1.0 if _bars_on else 0.0, delta * _bar_speed)
	var vp := _layer.get_viewport().get_visible_rect().size
	var e := 1.0 - pow(1.0 - _bar_k, 2.0)
	var h := roundf(vp.y * bars * e)
	_top.position = Vector2.ZERO
	_top.size = Vector2(vp.x, h)
	_bottom.position = Vector2(0, vp.y - h)
	_bottom.size = Vector2(vp.x, h)
	_layer.visible = h > 0.0


# --- The camera closing in on him ---

func _close_in(on: bool, time: float) -> void:
	if not camera_moves and not _cam_on:
		return   # the camera stays on you
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	if on and not _cam_on:
		_cam = cam
		_cam_zoom = cam.zoom
		_cam_offset = cam.offset
		_cam_on = true
		var tw := cam.create_tween().set_ignore_time_scale(true)
		tw.tween_property(cam, "zoom", _pixel_zoom(cam, push), time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	elif not on and _cam_on:
		_cam_on = false
		if is_instance_valid(_cam):
			var tw := _cam.create_tween().set_ignore_time_scale(true).set_parallel(true)
			tw.tween_property(_cam, "zoom", _cam_zoom, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.tween_property(_cam, "offset", _cam_offset, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _lean_on_him(delta: float) -> void:
	var spr := fight.get("sprite") as Node2D
	if spr == null:
		return
	var want := _cam_offset + (spr.global_position - _cam.get_screen_center_position() + _cam.offset - _cam_offset) * lean
	var step := minf(delta / maxf(Engine.time_scale, 0.05) * 3.0, 1.0)   # same pace in slow motion
	_cam.offset = _cam.offset.lerp(want, step).round()


# Closer by about "by", landing on whole screen pixels per art pixel
func _pixel_zoom(cam: Camera2D, by: float) -> Vector2:
	var apws: float = cam.get("art_pixel_world_size") if cam.get("art_pixel_world_size") else 1.125
	var stretch: float = cam.call("_screen_stretch") if cam.has_method("_screen_stretch") else 1.0
	var n: float = maxf(1.0, roundf(cam.zoom.x * apws * stretch))
	var n2: float = maxf(n + 1.0, roundf(n * by))
	return Vector2.ONE * n2 / (apws * stretch)


# --- His name when the fight starts ---

func _name_card() -> void:
	var card := Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(card)
	var vp := _layer.get_viewport().get_visible_rect().size
	var band := ColorRect.new()
	band.color = Color(0, 0, 0, 0.75)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(band)
	var l := Label.new()
	l.text = name_text
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", 48)
	l.add_theme_color_override("font_color", Color(0.85, 1.0, 0.97))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(l)
	l.reset_size()
	var line := ColorRect.new()
	line.color = Color(0.55, 1.0, 0.95)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(line)
	var y := roundf(vp.y * 0.62)
	band.position = Vector2(0, y - 12)
	band.size = Vector2(vp.x, l.size.y + 24)
	line.size = Vector2(l.size.x, 4)
	var x := roundf(vp.x * 0.08)
	# in from the left in a few hard steps, hold, out the same way
	for k in [0.0, 0.55, 0.85, 1.0]:
		l.position = Vector2(roundf(lerpf(-l.size.x, x, k)), y)
		line.position = Vector2(l.position.x, y + l.size.y + 2)
		band.modulate.a = k
		await (Engine.get_main_loop() as SceneTree).create_timer(0.04, true, false, true).timeout
	await (Engine.get_main_loop() as SceneTree).create_timer(name_time, true, false, true).timeout
	for k in [0.85, 0.55, 0.0]:
		if not is_instance_valid(card):
			return
		l.position.x = roundf(lerpf(vp.x, x, k))
		line.position.x = l.position.x
		band.modulate.a = k
		await (Engine.get_main_loop() as SceneTree).create_timer(0.04, true, false, true).timeout
	if is_instance_valid(card):   # (may be gone already)
		card.queue_free()


# --- The last hit ---

func _last_hit() -> void:
	var before := Engine.time_scale
	Engine.time_scale = 0.001
	await (Engine.get_main_loop() as SceneTree).create_timer(freeze, true, false, true).timeout
	if Engine.time_scale < 0.01:
		Engine.time_scale = before if before > 0.01 else 1.0
	_set_bars(true, 0.2)
	_close_in(true, 0.5)
