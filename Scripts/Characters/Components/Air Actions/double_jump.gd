extends Components_Action
# Amy's double jump: press jump again in the air for a second jump, and a third time for her flick.
# Both back when she lands.

@export var strength := 0.9   ## how high the second jump goes, compared to a normal jump
@export var sparkle := true    ## little stars while you use it
@export var sparkle_time := 0.7 ## how long they keep coming
@export var flick_after := true   ## a third jump: her flick, after the double jump
@export var flick_launch_y := 450.0
@export var flick_min_x := 1050.0
const SPARKLES := preload("res://Scripts/Effects/ability_sparkles.gd")
const FLICK := preload("res://Scripts/Characters/Components/Air Actions/flick.gd")

var _flick_ready := false

func action() -> void:
	if player.is_on_floor():
		_flick_ready = false
	var pressed: bool = player.inp_just_pressed("ui_accept") and not player.wall_cast.is_colliding() and not player.wall_cast_2.is_colliding() and not player.is_coyote_time_active()
	if not pressed:
		return
	if _flick_ready and not player.can_dash and not player.is_on_floor():
		_flick_ready = false   # the third jump: her flick
		FLICK.do_flick(player, flick_launch_y, flick_min_x)
		shake_a_little()
		return
	if not player.can_dash:
		return
	_flick_ready = flick_after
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
