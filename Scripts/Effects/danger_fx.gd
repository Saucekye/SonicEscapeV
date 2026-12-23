extends RefCounted
# Making something thrown at you read clearly: a blinking dotted line from it to where it's going while
# it's held (the warning), a red / white flicker so you know it's bad, and a trail of copies behind it in
# flight so you see which way it's going. Flat pixel squares, no glow.

const LINE_COLS := [Color(1.0, 0.18, 0.22, 0.9), Color(1.0, 1.0, 1.0, 0.9)]   # red and white, alternating dots
const DOT_EVERY := 20.0   # world px between dots
const BAD := Color(1.0, 0.3, 0.3)   # the flicker: this, then white


# The warning: dots from "from" to wherever target_of.call() says, for "time" seconds (it follows its aim)
static func aim_line(parent: Node, from: Node2D, target_of: Callable, time: float, px: float) -> void:
	var w := Node2D.new()
	w.z_as_relative = false
	w.z_index = 7
	w.top_level = true
	parent.add_child(w)
	var dots: Array = []
	var t := 0.0
	var tree := Engine.get_main_loop() as SceneTree
	while t < time and is_instance_valid(w) and is_instance_valid(from) and not from.has_meta("psychic"):
		var a := from.global_position
		var b: Vector2 = target_of.call()
		var n := clampi(int(a.distance_to(b) / DOT_EVERY), 1, 60)
		while dots.size() < n:
			var r := ColorRect.new()
			r.size = Vector2.ONE * px * 4.0
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			w.add_child(r)
			dots.append(r)
		var march := int(t * 14.0)   # the dots march toward the target
		for i in dots.size():
			var d: ColorRect = dots[i]
			d.visible = i < n and i > 0
			if i < n:
				var at := a.lerp(b, float(i) / float(n))
				d.global_position = ((at - d.size * 0.5) / px).round() * px
				d.color = LINE_COLS[(i - march) % 2 if (i - march) >= 0 else 1]
		w.visible = int(t * 10.0) % 4 != 3   # blinks
		t += tree.root.get_process_delta_time()
		await tree.process_frame
	if is_instance_valid(w):
		w.queue_free()


# In flight: flicker red / white, and drop a fading copy behind it now and then. Call every frame
static func in_flight(holder: Node2D, spr: Sprite2D, t: float, px: float) -> void:
	if not is_instance_valid(spr):
		return
	spr.modulate = BAD if int(t * 16.0) % 2 == 0 else Color.WHITE
	var n: int = spr.get_meta("trail_n", 0) + 1
	spr.set_meta("trail_n", n)
	if n % 3 == 0:   # a copy every few frames
		var g := Sprite2D.new()
		g.texture = spr.texture
		g.hframes = spr.hframes
		g.vframes = spr.vframes
		g.frame = spr.frame
		g.material = spr.material
		g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		g.top_level = true
		g.z_as_relative = false
		g.z_index = 5
		g.modulate = Color(1.0, 0.4, 0.45, 0.55)
		holder.get_parent().add_child(g)
		g.global_transform = spr.global_transform
		var tw := g.create_tween()
		for a in [0.35, 0.15]:
			tw.tween_interval(0.05)
			tw.tween_callback(g.set.bind("modulate", Color(1.0, 0.4, 0.45, a)))   # fades in steps
		tw.tween_interval(0.05)
		tw.tween_callback(g.queue_free)
