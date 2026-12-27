extends Components_Action

@export var carry_x_speed :  bool = false
@export var drag_x_speed : float = 0	## Slow down player if they're bouncing and carrying x speed
@export var speed_y : int = 1000
@export var fall_gravity : int = 10500
@export var bounce_one : float = 750
@export var bounce_two : float = 1150   # 2nd and 3rd bounces raised
@export var bounce_three : float = 1400

const MAX_CARRY_X_SPEED : int = 750

func _physics_process(delta: float) -> void:
	# ── Bounce Logic (from airdown / stomp) ────────────────────────────
	if player.next_bounce and abs(player.motion.x) > MAX_CARRY_X_SPEED:
		#player.motion.x /= 1.005
		player.motion.x -= lerp(player.motion.x, sign(player.motion.x) * MAX_CARRY_X_SPEED, delta)/100
		print(player.motion.x)
		print("bounce")
		
	# Prevent player from doing action while on wall
	if player.wall_cast.is_colliding() or player.wall_cast_2.is_colliding():
		return
	
	if player.is_on_floor():
		if player.falling == false and player.next_bounce == false:
			player.bounce = 0  # Reset bounce counter when landing normally
			
		if player.inp_pressed("airspin"):
			# Holding airspin cancels the next bounce
			player.next_bounce = false
			player.can_stomp = true
			
		# Trigger the bounce height for consecutive stomps
		if player.next_bounce == true and player.falling == true:
			match player.bounce:
				1:
					player.motion.y = -bounce_one
				2:
					player.motion.y = -bounce_two
				_ when player.bounce >= 3: 
					player.motion.y = -bounce_three
			player.can_stomp = true

func action() -> void:
	if not (player.inp_just_pressed("airspin") and player.inp_pressed("ui_down") and player.can_stomp == true and not player.hanging_on_wall):
		return
	
	player.can_dash = true
	player.can_stomp = false
	
	# Stomp: slam straight down at high speed, set up for a bounce on landing
	player.bounce += 1
	player.next_bounce = true
	player.falling = true
	player.dashed = true
	player.can_dash = true
	player.flying = false
	player.time_elapsed = 0
	player.motion.y = speed_y
	player.ap.play("stomp")
	if player.get("trail"):
		player.trail.visible = true   # the trail streaks behind the slam
	player.fall_gravity = fall_gravity     # Very high fall gravity for a fast, snappy slam
	player.sfx.pitch_scale = 2
	player.sfx.stream = load("res://Sounds/SonicSFX/Spiked.wav")
	player.sfx.play()
	shake_a_little(1.4)
	if !carry_x_speed:
		player.motion.x = 0             # Cancel all horizontal momentum for a clean vertical drop
	await get_tree().create_timer(0.13).timeout
	player.fall_gravity = player.default
	player.dashx = true
	player.dashed = false
