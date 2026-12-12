extends Components_Action
# Amy's double jump: press jump again in the air for a second jump. Back when she lands.

@export var strength := 0.9   ## how high the second jump goes, compared to a normal jump
@export var sparkle := true    ## little stars while you use it
@export var sparkle_time := 0.7 ## how long they keep coming
const SPARKLES := preload("res://Scripts/Effects/ability_sparkles.gd")

func action() -> void:
	if not (player.inp_just_pressed("ui_accept") and player.can_dash and not player.wall_cast.is_colliding() and not player.wall_cast_2.is_colliding() and not player.is_coyote_time_active()):
		return
	player.can_dash = false   # one per jump (comes back on landing)
	player.can_stomp = true
	player.falling = false
	player.dashed = false
	player.crouch = false
	player.ball = true        # curled up, so it hits enemies like a normal jump
	player.fall_gravity = player.default
	player.motion.y = player.jump_velocity * strength * Test.jump_scale(player)   # keeps her speed sideways
	player.has_jumped = true
	player.is_jumping = true
	player.jump_pressed = true
	player.ap.play("jump")
	player.sfx.pitch_scale = 1.3
	player.sfx.stream = load("res://Sounds/SonicSFX/SA_113.wav")
	player.sfx.play()
	player.smokeemit()
	if sparkle:
		SPARKLES.start(player, true, sparkle_time)
