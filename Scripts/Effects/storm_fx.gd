extends RefCounted
# Surge's storm: lightning out of the sky (from above the screen), screen shake and flashes.
# Uses the game's own lightning (misc/Effect 6.png, Neo Metal's).

const BOLT_TEX := preload("res://misc/Effect 6.png")   # 9 frames, 128 x 300, the hit at the bottom
const SKY := 1600.0                                    # bolts start this far up (well off screen)
const STRIKE := [1, 2, 3, 4, 5, 6, 7, 8]


const PX := 1.125         # one character pixel in the world (sprite scale 0.009 x 125): bolts are drawn 1:1
const CELL := Vector2(128, 300)
const UPPER := 250        # the part of a frame above its hit, stacked to make long bolts


# A bolt out of the sky that hits "ground" (global) and plays once
static func sky_bolt(parent: Node, ground: Vector2, _thick := 0.9, time := 0.4, length := SKY) -> Node2D:
	var b := pixel_bolt(parent, ground, length, 0, STRIKE[0])
	b.z_index = 5
	play_once(b, STRIKE, time)
	return b


# The game's lightning at the characters' pixel size: its hit at "at" (global), "length" long,
# pointing up turned "quarter" quarter turns. Long ones are the frame stacked, never stretched.
static func pixel_bolt(parent: Node, at: Vector2, length: float, quarter := 0, frame := 2, flip := false) -> Node2D:
	var b := Node2D.new()
	parent.add_child(b)
	b.global_position = at
	b.rotation = quarter * PI / 2.0
	var left := length / PX
	var y := 0.0
	var first := true
	while left > 0.5:
		var h: float = minf(left, CELL.y if first else UPPER)
		var s := Sprite2D.new()
		s.texture = BOLT_TEX
		s.region_enabled = true
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.centered = false
		s.flip_h = flip if first else (flip != (((int(y) - int(CELL.y)) / UPPER) % 2 == 0))   # every other piece mirrored
		s.scale = Vector2.ONE * PX
		s.set_meta("top", CELL.y - h if first else 0.0)
		s.set_meta("h", h)
		s.position = Vector2(-CELL.x * 0.5, -y - h) * PX
		b.add_child(s)
		y += h
		left -= h
		first = false
	set_frame(b, frame)
	return b


static func set_frame(b: Node2D, frame: int) -> void:
	for s in b.get_children():
		if s is Sprite2D and s.has_meta("h"):
			s.region_rect = Rect2(frame * CELL.x, s.get_meta("top"), CELL.x, s.get_meta("h"))


static func play_once(b: Node2D, frames: Array, time: float) -> void:
	var t := 0.0
	var tree := b.get_tree()
	while is_instance_valid(b):
		var i := int(t / maxf(time, 0.01) * frames.size())
		if i >= frames.size():
			b.queue_free()
			return
		set_frame(b, frames[i])
		t += b.get_process_delta_time()
		await tree.process_frame


# Shakes whichever camera is showing (follows the Screen Shake setting)
static func shake(node: Node, amount: float, time: float) -> void:
	if node == null or not node.is_inside_tree():
		return
	var cam := node.get_viewport().get_camera_2d()
	if cam == null:
		return
	if cam.has_method("kick"):
		cam.kick(amount, time)
		return
	var k: float = amount * (Test.display.screen_shake if Test.display else 1.0)
	if k <= 0.0:
		return
	var home := cam.offset
	var tree := node.get_tree()
	var t := 0.0
	while t < time and is_instance_valid(cam):
		cam.offset = home + Vector2(randf_range(-k, k), randf_range(-k, k)) * (1.0 - t / time)
		t += cam.get_process_delta_time()   # (the camera: the node that asked can be gone by now)
		await tree.process_frame
	if is_instance_valid(cam):
		cam.offset = home


# A quick flash over the whole screen
static func flash(node: Node, strength := 0.3, time := 0.15, color := Color(0.85, 0.93, 1.0)) -> void:
	if node == null or not node.is_inside_tree():
		return
	var layer := CanvasLayer.new()
	layer.layer = 40
	var r := ColorRect.new()
	r.color = Color(color, strength)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(r)
	node.get_tree().current_scene.add_child(layer)
	var tw := r.create_tween()
	tw.tween_property(r, "color:a", 0.0, time)
	tw.tween_callback(layer.queue_free)


# Lightning all white, no blue outline (Surge's)
static var _white_mat: ShaderMaterial
static func whiten(n: Node) -> void:
	if n == null:
		return
	if _white_mat == null:
		_white_mat = ShaderMaterial.new()
		_white_mat.shader = preload("res://Shaders/bolt_white.gdshader")
	if n is CanvasItem:
		(n as CanvasItem).material = _white_mat
	for c in n.find_children("*", "CanvasItem", true, false):
		(c as CanvasItem).material = _white_mat
