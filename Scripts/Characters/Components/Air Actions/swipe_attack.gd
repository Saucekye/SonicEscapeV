extends Components_Action

## Cream: with enough meter the swipe sends Cheese after the nearest enemy
@export var cheese := false
@export var cheese_cost := 50.0
## Amy: in the air, holding a direction, the swipe also launches you forward like the other characters' airspin
@export var push_forward := false
@export var push_cost := 50.0          ## meter it costs (0 = free)
@export var push_x_speed := 1200.0
@export var push_y_speed := 650.0      ## upward pop
@export var push_hang := 0.13          ## seconds with no gravity
@export var push_max_speed := 1100
## The swipe reaches further than a normal hit: its hitbox, times this, while swiping (and it hits bosses
## twice as hard, Test.SWIPE_BOSS_HITS)
@export var reach := 1.7

func action() -> void:
	if not (player.inp_just_pressed("airspin") and not player.inp_pressed("ui_down") and not player.dashed and not player.swipe):
		return
	
	# Swipe attack — short animation window that damages enemies on contact.
	# Sets swipe = true so the attackbox and animations know an attack is active.
	player.swipe = true
	player.dashed = true
	player.flying = false   # Cancel flight during the attack
	player.ball = false
	player.crouch = false
	player.ap.play("swipe")
	shake_a_little()
	if cheese and player.is_player and player.my_meter >= cheese_cost:
		player.my_meter -= cheese_cost
		var c := preload("res://Scripts/Characters/Components/cheese.gd").new()
		c.heading = Vector2(-1 if player.sprite.flip_h else 1, 0)
		player.get_parent().add_child(c)
		c.global_position = player.global_position + Vector2(c.heading.x * 30, -20)
	var pushed := _push()
	var box := player.get_node_or_null("Attackbox/CollisionShape2D") as CollisionShape2D
	var was: Shape2D = box.shape if box else null
	if box and was:
		var big := was.duplicate() as Shape2D   # a bigger copy for the swipe (the animations move and scale the box, not its shape)
		if big is RectangleShape2D:
			big.size *= reach
		elif big is CircleShape2D:
			big.radius *= reach
		elif big is CapsuleShape2D:
			big.radius *= reach
			big.height *= reach
		box.shape = big
	await get_tree().create_timer(0.25).timeout  # Attack active window
	if box and was and is_instance_valid(box):
		box.shape = was
	player.dashed = false
	player.falling = false
	player.swipe = false
	if not pushed:
		player.fall_gravity = player.default


# The forward launch, same as the airspin's. Returns true if it happened
func _push() -> bool:
	if not push_forward or player.is_on_floor() or player.direction == 0 or player.inp_pressed("ui_up"):
		return false
	if player.wall_cast.is_colliding() or player.wall_cast_2.is_colliding():
		return false
	if player.is_player and player.my_meter < Test.meter_cost(push_cost, player):
		return false
	if player.is_player:
		player.my_meter -= Test.meter_cost(push_cost, player)
	player.finished_in_air = false   # lets you trick, and finish, again
	player.can_stomp = true
	player.bounce = 0
	player.falling = true
	player.motion.y = -absf(push_y_speed)
	player.fall_gravity = 0
	player.max_speed = push_max_speed
	player.acc = 5000
	player.time_elapsed = 200
	player.motion.x = push_x_speed * sign(player.direction)
	player.spinaudio()
	player.smokeemit()
	_end_hang()
	return true

func _end_hang() -> void:
	await get_tree().create_timer(push_hang).timeout
	player.fall_gravity = player.default
