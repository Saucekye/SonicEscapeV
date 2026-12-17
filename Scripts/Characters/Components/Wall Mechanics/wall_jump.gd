extends Components_Action

@export var roll_down_speed := 3000.0   ## top speed rolling down a wall holding down
@export var roll_down_accel := 6000.0   ## how quickly it builds up
@export var roll_start_speed := 250.0   ## starts this slow, then picks up speed like a real ball
@export var roll_out := 0.85   ## how much of that speed you keep rolling along the floor when you land

var _roll_speed := 0.0

func action() -> void:
	# Wall-slide and wall-jump logic — only fires when pressing against a wall in the air
	if (not player.wall_cast.is_colliding() and not player.wall_cast_2.is_colliding()) or (player.raycast.is_colliding() or player.grounded) or not player.rot == 0:
		return
		
	if player.is_player == true:
		player.tricknumber()
		GlobalCanvasLayer.tricks = 0
		
	player.falling = false
	player.dashed = false
	player.flying = false             # Blaze's glide ends when hitting a wall
	var away := 1 if player.wall_cast.is_colliding() else -1   # the side away from the wall
	if player.inp_pressed("ui_down"):
		# Down rolls you down the wall, picking up speed, and out along the floor when you land
		if player.wall_roll_out == 0.0:   # just started rolling
			_roll_speed = clampf(player.motion.y, 0.0, roll_start_speed)
		player.ball = true
		player.crouch = true
		_roll_speed = move_toward(_roll_speed, roll_down_speed, roll_down_accel * get_physics_process_delta_time())
		player.motion.y = _roll_speed   # our own speed, so gravity doesn't rush it
		player.wall_roll_out = away * roll_out
		player.ap.play("ball")
		player.ap.speed_scale = 1.0 + player.motion.y / 600.0
	else:
		player.wall_roll_out = 0.0
		player.hanging_on_wall = true
		player.ball = false
		player.crouch = false
		player.motion.y = (player.motion.y)/1.3  # Slow the fall while on the wall
		player.ap.play("onwallair")
	
	# Flip sprite to face away from the wall (rolling down, the ball spins the other way)
	var rolling: bool = player.inp_pressed("ui_down")
	if player.wall_cast.is_colliding():
		player.sprite.flip_h = not rolling
	else:
		player.sprite.flip_h = rolling
	
	var wall_normal = player.get_wall_normal()
	var push_dir = 1 if wall_normal.x > 0 else -1  # Direction away from the wall
	
	if (player.inp_just_pressed("ui_accept")):
		# Wall jump: push away from wall and launch upward
		player.position += Vector2(push_dir * 25, 0).rotated(player.rot)
		player.motion.x = 2500 * push_dir
		player.motion.y = (player.jump_velocity) / 1.5
		player.just_wall_jumped = true
