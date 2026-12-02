extends Components_Action

@export var roll_down_speed := 1100.0   ## top speed rolling down a wall holding down
@export var roll_down_accel := 2400.0   ## how quickly you get up to it
@export var roll_out := 0.85   ## how much of that speed you keep rolling along the floor when you land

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
		player.ball = true
		player.crouch = true
		player.motion.y = move_toward(maxf(player.motion.y, 0.0), roll_down_speed, roll_down_accel * get_physics_process_delta_time())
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
	
	# Flip sprite to face away from the wall
	if player.wall_cast.is_colliding():
		player.sprite.flip_h = true
	else:
		player.sprite.flip_h = false
	
	var wall_normal = player.get_wall_normal()
	var push_dir = 1 if wall_normal.x > 0 else -1  # Direction away from the wall
	
	if (player.inp_just_pressed("ui_accept")):
		# Wall jump: push away from wall and launch upward
		player.position += Vector2(push_dir * 25, 0).rotated(player.rot)
		player.motion.x = 2500 * push_dir
		player.motion.y = (player.jump_velocity) / 1.5
		player.just_wall_jumped = true
