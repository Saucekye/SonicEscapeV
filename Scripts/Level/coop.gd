extends Node
# Local co-op

const DIVIDER := 4.0               # px between the two halves
const LOOK_AHEAD := 112.0          # world units, like the main camera
const LOOK_SMOOTH := 1.0
const CITY_DEPTH := "res://Scripts/Level/city_depth.gd"   # from the visual pass, if it's in

var controller: Node               # player_controller.gd
var p1: Player
var p2: Player
var split := false

var _layer: CanvasLayer
var _container: SubViewportContainer
var _sub: SubViewport
var _cam2: Camera2D
var _bg2: Node   # Player 2's copy of the background
var _cam2_off := Vector2.ZERO
var _shake := 0.0
var _shake_size := 3.0
var _far_time := 0.0


# Returns true if co-op can run
func setup(player_controller: Node) -> bool:
	controller = player_controller
	var chars: Array = controller.characters
	if chars.size() < 2:
		return false   # (on phones Player 1 plays on the screen, Player 2 on a controller)
	var pads: Array = Test.setup_coop_actions()
	if pads[1] < 0:
		return false   # no controller for Player 2
	p1 = chars[0]
	p2 = chars[1]
	p1.input_prefix = "p1_"
	p1.joy_device = pads[0]
	p2.input_prefix = "p2_"
	p2.joy_device = pads[1]
	# Player 2 is a real player, not a follower
	p2.is_player = true
	p2.player_path = NodePath()
	p2.add_to_group("coop_player")
	# Both players: one going down only ends the game when the other is down too
	p1.add_to_group("coop_players")
	p2.add_to_group("coop_players")
	p2.z_index = 10
	p2.global_position = p1.global_position + Vector2(-60, 0)
	split = Test.level % 4 != 0 and not Test.mobile   # phones: one shared screen (the touch buttons would cover Player 2's half)
	assign_followers(true)
	return true


# More picks than the two players
func assign_followers(place := false) -> void:
	if p1 == null or p2 == null:
		return
	var chars: Array = controller.characters
	for i in range(2, chars.size()):
		var f: Player = chars[i]
		var lead: Player = p1 if i == 2 else p2
		f.is_player = false
		f.player_path = lead.get_path()
		f.input_prefix = lead.input_prefix
		f.joy_device = lead.joy_device
		f.follow_offset = Test.FORMATION_OFFSETS[0]
		if place:
			f.global_position = lead.global_position + Vector2(-50, 0)


func _ready() -> void:
	var team := preload("res://Scripts/Level/coop_team.gd").new()   # team throw, revive, race, ring steal...
	team.name = "CoopTeam"
	team.setup(self)
	(controller if controller else get_parent()).add_child.call_deferred(team)
	if split:
		_build_split()
	else:
		_build_tags()
	_build_hud.call_deferred()   # after the HUD scene is ready
	GlobalSignals.connect("camerashake", func(): _shake = 0.4; _shake_size = 3.0)


func _build_split() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 6          # over the world and its haze, under the HUD
	add_child(_layer)
	_container = SubViewportContainer.new()
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container.stretch = false
	_layer.add_child(_container)
	# The floor title goes over both halves
	for n in get_tree().current_scene.get_children():
		if n is CanvasLayer and n.get_script() and n.get_script().resource_path.ends_with("levelintro.gd"):
			n.layer = maxi(n.layer, _layer.layer + 1)
	_sub = SubViewport.new()
	_sub.world_2d = get_viewport().world_2d       # the same level, seen from Player 2
	_sub.transparent_bg = false
	_sub.gui_disable_input = true
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sub.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_container.add_child(_sub)
	_cam2 = Camera2D.new()
	_sub.add_child(_cam2)
	_cam2.make_current()
	_cam2.global_position = p2.global_position
	var low: bool = Test.display != null and Test.display.low()   # Low graphics: no extras
	# The stage background is a CanvasLayer of the main view
	var bg_node := get_tree().current_scene.find_child("Background", true, false)
	if bg_node and bg_node.has_method("make_copy"):
		var bg = bg_node.make_copy()
		if bg:
			_sub.add_child(bg)
			_bg2 = bg
			# Its own rain, haze, colour grade and particles
			if not low:
				var fx = preload("res://Scripts/Level/atmosphere.gd").new()
				_sub.add_child(fx)
				fx.setup_view(bg, Test.current_background)
	# ...and its own city layers, when the visual pass is in
	if ResourceLoader.exists(CITY_DEPTH):
		var city = load(CITY_DEPTH)
		if city.applies_to(Test.current_background):
			var cd = city.new()
			cd.lite = low
			cd.setup(Test.current_background)
			_sub.add_child(cd)
	# A dark line between the halves
	var line := ColorRect.new()
	line.name = "Divider"
	line.color = Color(0, 0, 0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(line)
	_layout()


func _stretch() -> float:
	var w := get_window()
	if w == null or w.content_scale_size.x <= 0:
		return 1.0
	return max(0.01, min(float(w.size.x) / w.content_scale_size.x, float(w.size.y) / w.content_scale_size.y) * w.content_scale_factor)


func _layout() -> void:
	# Player 2's half is rendered at the screen's real pixel size
	var canvas := get_viewport().get_visible_rect().size
	var s := _stretch()
	var half := Vector2(canvas.x, canvas.y * 0.5)
	var px := Vector2i(roundi(half.x * s), roundi(half.y * s))
	if _sub.size != px:
		_sub.size = px
	_container.size = Vector2(px)
	_container.scale = Vector2(1.0 / s, 1.0 / s)
	_container.position = Vector2(0, half.y)
	var line := _layer.get_node("Divider") as ColorRect
	line.position = Vector2(0, half.y - DIVIDER * 0.5)
	line.size = Vector2(canvas.x, DIVIDER)


func _process(delta: float) -> void:
	if p1 == null or not is_instance_valid(p1) or not is_instance_valid(p2):
		return
	_follow_downed()
	if split:
		_update_split(delta)
	else:
		_keep_together(delta)
		_update_tags()
	_update_hud()


# A player who is down rides along with the other one
var _down_label: Label
func _follow_downed() -> void:
	for pair in [[p1, p2, "1P"], [p2, p1, "2P"]]:
		var who: Node2D = pair[0]
		var other: Node2D = pair[1]
		if who.has_meta("downed") and not other.has_meta("downed"):
			who.global_position = other.global_position
			if _down_label == null:
				var layer := CanvasLayer.new()
				layer.layer = 20
				add_child(layer)
				_down_label = Label.new()
				_down_label.add_theme_font_size_override("font_size", 30)
				_down_label.add_theme_color_override("font_outline_color", Color.BLACK)
				_down_label.add_theme_constant_override("outline_size", 10)
				_down_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				_down_label.size = Vector2(1600, 50)
				_down_label.position = Vector2(0, 820)
				layer.add_child(_down_label)
			_down_label.text = ""


# P2 HUD - copies of P1's icon panel and ring counter that mirror it every frame

const HUD_PARTS := ["Sprite2D", "Sprite2Dicon", "Label"]
const SHARED_HUD_GAP := 200.0   # canvas px between Player 1's and Player 2's icons on a shared screen
var _hud_layer: CanvasLayer
var _hud_clip: Control
var _hud_pairs := []   # [original, copy]
var _hud_bg: Sprite2D
var _hud_icon: Sprite2D
var _hud_rings: Label
var _hud_meter: TextureProgressBar
var _hud_score: Control   # Player 2's own score and upgrades, under their icon like Player 1's
var _hud_lives: Label

func _build_hud() -> void:
	var hud := get_tree().current_scene.get_node_or_null("CanvasLayer") as CanvasLayer
	if hud == null or not hud.has_node("Sprite2D"):
		return
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "P2Hud"
	_hud_layer.layer = hud.layer
	add_child(_hud_layer)
	# Split: Player 2's HUD lives in the bottom half and can't poke out of it (it slides in from the top like Player 1's)
	_hud_clip = Control.new()
	_hud_clip.clip_contents = split
	_hud_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_hud_clip)
	for part in HUD_PARTS:
		var orig := hud.get_node_or_null(part) as CanvasItem
		if orig == null:
			continue
		var copy := orig.duplicate(Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS) as CanvasItem
		_hud_clip.add_child(copy)
		_hud_pairs.append([orig, copy])
	_hud_bg = _hud_clip.get_node_or_null("Sprite2D")
	_hud_icon = _hud_clip.get_node_or_null("Sprite2Dicon")
	_hud_rings = _hud_clip.get_node_or_null("Label")
	if _hud_bg:
		# Player 2 only needs the panel and its meter bar
		for child in _hud_bg.get_children():
			if child.name != "TextureProgressBar" and child.name != "Lives":
				child.free()
		_hud_meter = _hud_bg.get_node_or_null("TextureProgressBar")
		_hud_lives = _hud_bg.get_node_or_null("Lives") as Label
		if p2.get("icon_background"):
			_hud_bg.texture = p2.icon_background
	# Player 2's score and upgrades, in the same spot and style as Player 1's
	_hud_score = preload("res://Scripts/UI/upgrades_hud.gd").new()
	_hud_score.who = 2
	_hud_clip.add_child(_hud_score)
	if _hud_icon and p2.get("icon_character"):
		_hud_icon.texture = p2.icon_character
	# Sharing the screen
	if not split:
		var p1_panel := hud.get_node_or_null("Sprite2D") as Node2D
		for label in ["Timer", "BestTime"]:
			var c := hud.get_node_or_null("Sprite2D/" + label) as Control
			if c and p1_panel:
				c.position.x += SHARED_HUD_GAP / max(0.01, p1_panel.scale.x)


func _update_hud() -> void:
	if _hud_layer == null:
		return
	var canvas := get_viewport().get_visible_rect().size
	# Split: the top-left of Player 2's half
	var shift := Vector2.ZERO if split else Vector2(SHARED_HUD_GAP, 0)
	_hud_clip.position = Vector2(0, canvas.y * 0.5) if split else Vector2.ZERO
	_hud_clip.size = Vector2(canvas.x, canvas.y * 0.5) if split else canvas
	for pair in _hud_pairs:
		var orig: CanvasItem = pair[0]
		var copy: CanvasItem = pair[1]
		if not is_instance_valid(orig):
			continue
		copy.visible = orig.visible
		copy.modulate = orig.modulate
		if orig is Node2D:
			(copy as Node2D).position = (orig as Node2D).position + shift
		elif orig is Control:
			(copy as Control).position = (orig as Control).position + shift
	if _hud_bg:
		var obg := _hud_pairs[0][0] as Sprite2D
		_hud_bg.frame = obg.frame
	if _hud_rings:
		_hud_rings.text = str(Test.p2_rings).pad_zeros(3)
		var ap := _hud_rings.get_node_or_null("AnimationPlayer") as AnimationPlayer
		if ap:
			var want := "Low" if Test.p2_rings <= 0 else "RESET"
			if ap.current_animation != want and ap.has_animation(want):
				ap.play(want)
	if _hud_meter:
		_hud_meter.max_value = Test.max_meter_p2()
		_hud_meter.value = Test.p2_meter
	if _hud_score:
		_hud_score.score_only = not split
		_hud_score.position = preload("res://Scripts/UI/upgrades_hud.gd").AT + shift
	if _hud_lives:
		_hud_lives.text = str(Test.p2_up.extra_lives)   # Player 2's own lives
	_p2_idle_fade()


# Player 2's HUD fades out on its own when they stand still, like Player 1's
var _p2_idle := 0.0
var _p2_alpha := 1.0

func _p2_idle_fade() -> void:
	var hud := get_tree().current_scene.get_node_or_null("CanvasLayer")
	var delta := get_process_delta_time()
	var still: bool = not pressing("p2_") and absf(p2.motion.x) < 5.0 and p2.is_on_floor() \
			and not get_tree().paused and not Pause.visible
	_p2_idle = _p2_idle + delta if still else 0.0
	var after: float = hud.IDLE_FADE_AFTER if hud and "IDLE_FADE_AFTER" in hud else 10.0
	var target := 0.0 if _p2_idle >= after else 1.0
	_p2_alpha = move_toward(_p2_alpha, target, delta / (1.5 if target < _p2_alpha else 0.2))
	if _hud_bg:
		_hud_bg.self_modulate.a = _p2_alpha
		for c in _hud_bg.get_children():
			if c is CanvasItem:
				c.modulate.a = _p2_alpha
	if _hud_icon:
		_hud_icon.modulate.a = _p2_alpha
	if _hud_rings:
		_hud_rings.self_modulate.a = _p2_alpha
	if _hud_score:
		_hud_score.modulate.a = _p2_alpha


# Any of this player's buttons held
static func pressing(prefix: String) -> bool:
	for a in InputMap.get_actions():
		if String(a).begins_with(prefix) and Input.is_action_pressed(a):
			return true
	return false


# 1P / 2P ABOVE THEIR HEADS

const TAG_COLORS := [Color(0.25, 0.55, 1.0), Color(1.0, 0.18, 0.18)]
const TAG_GAP := 6.0   # world units between the sprite's top and the tag
var _tags := []
static var _tops := {}  # sprite sheet + frame -> top solid row

func _build_tags() -> void:
	for i in 2:
		var tag := Label.new()
		tag.text = "%dP" % (i + 1)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		tag.add_theme_font_size_override("font_size", 40)
		tag.add_theme_color_override("font_color", TAG_COLORS[i])
		tag.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		tag.add_theme_constant_override("outline_size", 12)
		tag.size = Vector2(120, 56)
		tag.z_index = 110
		tag.z_as_relative = false
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tag)
		_tags.append(tag)


func _update_tags() -> void:
	for i in _tags.size():
		var who: Node2D = p1 if i == 0 else p2
		var tag: Label = _tags[i]
		tag.visible = who.visible
		var top := _sprite_top(who)
		tag.global_position = Vector2(who.global_position.x - tag.size.x * 0.5, top - TAG_GAP - tag.size.y)


# World y of the top of the character's visible pixels in its current frame
func _sprite_top(who: Node2D) -> float:
	var sp := who.get_node_or_null("Sprite2D") as Sprite2D
	if sp == null or sp.texture == null:
		return who.global_position.y - 120.0
	var key := "%s|%d|%d|%d" % [sp.texture.get_rid(), sp.hframes, sp.vframes, sp.frame]
	var row = _tops.get(key)
	if row == null:
		row = 0
		var img := sp.texture.get_image()
		if img:
			if img.is_compressed():
				img.decompress()
			var fw := img.get_width() / sp.hframes
			var fh := img.get_height() / sp.vframes
			var used := img.get_region(Rect2i((sp.frame % sp.hframes) * fw, (sp.frame / sp.hframes) * fh, fw, fh)).get_used_rect()
			row = used.position.y if used.size.y > 0 else 0
		_tops[key] = row
	var r := sp.get_rect()
	return (sp.global_transform * Vector2(0, r.position.y + float(row))).y


func _update_split(delta: float) -> void:
	_layout()
	var main_cam: Camera2D = controller.camera_instance
	if main_cam == null:
		return
	# Top half: centre Player 1 in the top half instead of the whole screen
	var canvas := get_viewport().get_visible_rect().size
	if main_cam.zoom.y > 0.0:
		main_cam.default_offset = Vector2(0, canvas.y * 0.25 / main_cam.zoom.y)
	# Bottom half: Player 2's camera, same zoom
	_cam2.zoom = main_cam.zoom * _stretch()
	# Background filled the same way as the top (Background.gd does it for the main one)
	if _bg2 is ParallaxBackground:
		var wide := Test.zoom_level == 0
		_bg2.scroll_ignore_camera_zoom = wide
		_bg2.scale = Vector2.ONE * (_stretch() if wide else 1.0)
	var vel: Vector2 = p2.get_velocity()
	var want := Vector2.ZERO
	if vel.length() >= 300.0:
		want.x = signf(vel.x) * LOOK_AHEAD
	want.y = -50.0 if p2.is_on_floor() else 56.0
	_cam2_off = _cam2_off.lerp(want, LOOK_SMOOTH * delta)
	var shake := Vector2.ZERO
	if _shake > 0.0:
		_shake -= delta
		var sz: float = _shake_size * (Test.display.screen_shake if Test.display else 1.0)
		shake = Vector2(randf_range(-sz, sz), randf_range(-sz, sz)) / max(0.01, _cam2.zoom.x)
	_cam2.global_position = p2.global_position + _cam2_off + shake
	# Player 2's half hears what's round Player 2
	_sub.audio_listener_enable_2d = p1.global_position.distance_to(p2.global_position) > SHARED_EARS


const SHARED_EARS := 700.0   # closer than this


func _keep_together(delta: float) -> void:
	# Boss and rest areas share one screen
	if p2.global_position.distance_to(p1.global_position) > 1500.0:
		_far_time += delta
		if _far_time > 1.0:
			p2.global_position = p1.global_position + Vector2(-60, -60)
			p2.velocity = Vector2.ZERO
			_far_time = 0.0
	else:
		_far_time = 0.0


# A quick little shake on Player 2's half only
func kick_p2(amount: float, time: float) -> void:
	if _shake > 0.0 and _shake_size > amount:
		return
	_shake = maxf(_shake, time)
	_shake_size = amount
