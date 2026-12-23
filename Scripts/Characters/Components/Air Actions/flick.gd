extends Components_Action

@export var launch_y: float = 450
@export var min_launch_x : float = 1050
@export var sparkle := true    ## little stars behind you
@export var sparkle_time := 0.5 ## how long they keep coming
const SPARKLES := preload("res://Scripts/Effects/ability_sparkles.gd")

func action() -> void:
	if not (player.inp_just_pressed("ui_accept") and player.can_dash == true and not player.wall_cast.is_colliding() and not player.wall_cast_2.is_colliding() and not player.is_coyote_time_active()):
		return
	
	# Prevent from doing action while on wall
	if player.wall_cast.is_colliding() or player.wall_cast_2.is_colliding():
		return
	
	do_flick(player, launch_y, min_launch_x, sparkle, sparkle_time)
	shake_a_little()


# The flick itself (Amy's third jump uses it too, after her double jump)
static func do_flick(player, launch_y: float, min_launch_x: float, sparkle := true, sparkle_time := 0.5) -> void:
	player.can_dash = false
	player.can_stomp = true
	player.ap.play("flick")
	
	# Air dash: brief horizontal burst with a pop upward and no gravity
	player.falling = true
	player.dashed = true
	player.ball = false
	player.crouch = false
	player.can_dash = false
	player.ap.play("flick")
	player.motion.y = -launch_y 
	player.fall_gravity = 0           # Disable gravity briefly for the dash hang-time
	player.smokeemit()
	if sparkle:
		SPARKLES.start(player, true, sparkle_time)
	player.sfx.pitch_scale = 2
	player.sfx.stream = load("res://Sounds/SonicSFX/SA_113.wav")
	player.sfx.play()

	# Only override speed if below dash threshold — respects existing momentum
	if abs(player.motion.x) <= min_launch_x:
		player.time_elapsed = 60
		player.max_speed = 1000
		player.acc = 5000
		player.motion.x = min_launch_x * sign(player.direction) if player.direction != 0 else min_launch_x * (1 if player.sprite.flip_h == false else -1)
	
	await player.get_tree().create_timer(0.13).timeout
	if not is_instance_valid(player):
		return
	player.fall_gravity = player.default   # Restore gravity after dash hang
	player.dashx = true
	player.can_dash = false
