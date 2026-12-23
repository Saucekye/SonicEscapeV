extends Components_Action

@export var meter_cost : int = 50
@export var launch_speed : int = 1100	## The y velocity the player is launched up, the value is automatically made neative.

func action() -> void:
	if not (player.is_player == true and player.my_meter >= Test.meter_cost(meter_cost, player) and ((player.inp_just_pressed("airspin") and player.inp_pressed("ui_up")) or player.inp_just_pressed("airup")) and not player.flying):
		return
	
	# Prevent character from doing action while on wall
	if player.wall_cast.is_colliding() or player.wall_cast_2.is_colliding():
		return
		
	player.count_airspin()   # airspin moves count as tricks: 2, then 4, 8... in one go
	player.can_dash = true
	player.can_dash = true
	player.can_stomp = true
	player.bounce = 0
	
	# Air vertical boost — costs meter, launches straight up
	player.dashed = true
	player.ball = false
	if player.is_player == true:
		player.my_meter -= Test.meter_cost(meter_cost, player)
	player.finished_in_air = false   # an airspin move lets you trick, and finish, again
	player.ap.play("airup")
	player.motion.y = -abs(launch_speed)
	player.spinaudio()
	player.smokeemit()
	shake_a_little()
	await get_tree().create_timer(0.13).timeout
	player.fall_gravity = player.default
	await (Engine.get_main_loop() as SceneTree).create_timer(0.3).timeout  # Small delay before entering "falling" state
	player.falling = true
	# The awaits can interrupt the death animation,
	# Only enter falling animation if last animation was airup
	if player.last_animation == "airup":
		player.ap.play("falling")
	
