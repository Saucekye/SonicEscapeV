extends Node2D
# One of Chainsaw Man's attacks in the box: a saw blade, a chainsaw bar, or him dashing.
# Hurts like any boss attack (enemyattack), so a hit drops rings.

var vel := Vector2.ZERO
var gravity := 0.0
var spin := 0.0
var life := 8.0
var box := Rect2()          # the battle box, in the fight's space
var mode := ""             # "fall" (drops, then rolls along the floor), "bounce", or "" (straight on)
var radius := 30.0         # for bouncing and landing
var _rolled := false
var _fading := false


# shape: Vector2 = a box that size, float = a circle that big
func setup(tex: Texture2D, shape, scale_by: float = 1.0) -> void:
	var s := Sprite2D.new()
	s.texture = tex
	s.scale = Vector2.ONE * scale_by
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(s)
	var a := Area2D.new()
	a.add_to_group("enemyattack")
	a.monitoring = false
	var c := CollisionShape2D.new()
	if shape is Vector2:
		var r := RectangleShape2D.new()
		r.size = shape
		c.shape = r
	else:
		var ci := CircleShape2D.new()
		ci.radius = float(shape)
		c.shape = ci
	a.add_child(c)
	add_child(a)


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0 and not _fading:
		fade()
	vel.y += gravity * delta
	position += vel * delta
	rotation += spin * delta
	if mode == "fall" and not _rolled and position.y + radius >= box.end.y:
		# Lands, then rolls off along the floor
		_rolled = true
		position.y = box.end.y - radius
		gravity = 0.0
		vel = Vector2(signf(vel.x) if vel.x != 0.0 else (1.0 if position.x < box.get_center().x else -1.0), 0.0) * 420.0
		spin = signf(vel.x) * 10.0
	elif mode == "bounce":
		if position.x - radius < box.position.x and vel.x < 0.0 or position.x + radius > box.end.x and vel.x > 0.0:
			vel.x = -vel.x
		if position.y - radius < box.position.y and vel.y < 0.0 or position.y + radius > box.end.y and vel.y > 0.0:
			vel.y = -vel.y
	# Gone off past the box
	if not box.grow(400.0).has_point(position):
		queue_free()


func fade() -> void:
	_fading = true
	for a in find_children("*", "Area2D", false, false):
		a.set_deferred("monitorable", false)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.25)
	tw.tween_callback(queue_free)
