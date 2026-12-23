extends Components_Action

@export var flymeter : TextureProgressBar
@export var fly_meter_drain : float = 0.85		## Number of units drained while flying
@export var fly_passive_meter_drain : float = 33.333	
## Flying straight after an airspin keeps the airspin animation
@export var keep_airspin : bool = false
@export var sparkle := true    ## little stars while you use it
@export var meter_drain := 8.0   ## meter a second while flying (the meter holds 100)

const SPARKLES := preload("res://Scripts/Effects/ability_sparkles.gd")
const X_SPEED_MAX : int = 1000

var was_flying : bool = false
var x_speed_flight_drain : float = 0

func _process(delta):
	# Sync the fly meter UI bar every frame
	flymeter.value = player.flymeter_current_amount  
	if player.flying and abs(player.motion.x) > 200:
		x_speed_flight_drain = fly_passive_meter_drain if abs(player.motion.x) >= X_SPEED_MAX else abs(player.motion.x) / 1000
		player.flymeter_current_amount -= x_speed_flight_drain * Test.fly_drain_scale(player) * delta
	# flying uses your meter too
	if player.flying and player.is_player and not player.is_on_floor() and player.my_meter > 0.0:
		player.my_meter = maxf(player.my_meter - Test.meter_cost(meter_drain * delta, player), 0.0)
		

func action() -> void:
	# Fly Two separate conditions
	if player.can_dash and player.flying and player.flymeter_amount >= 1 and player.inp_pressed("ui_accept") and (not player.inp_pressed("ui_down") or player.inp_pressed("ui_down")):
		_flight()
		was_flying = true
		player.flymeter.visible = true  # Show meter only while actively flying

	if player.inp_just_pressed("ui_accept") and (not player.inp_pressed("ui_down") or player.inp_pressed("ui_down")) and player.can_dash and not player.is_coyote_time_active():
		var started: bool = not player.flying   # not every flap
		_flight()
		player.can_stomp = true
		_fly_anim()
		if sparkle and started:
			SPARKLES.start(player)
		
	if !player.flying:
		player.fall_gravity = player.default

func _flight() -> void:
	# For this character, "dash" is actually the fly flutter —
	# each call flaps once, drains flymeter by 1, and applies a gentle upward push.
	# It's called repeatedly each frame while ui_accept is held.
	player.falling = true
	player.ball = false
	player.crouch = false
	player.flying = true
	player.flymeter_current_amount -= fly_meter_drain * Test.fly_drain_scale(player)	# Drain fly energy per flutter call
	# Also drain flight meter based on x motion
	player.flymeter_current_amount -= fly_meter_drain * Test.fly_drain_scale(player) 
	_fly_anim()
	player.motion.y = -450            # Small upward push per flutter
	player.sfx.pitch_scale = 2
	player.fall_gravity = 700         # Reduced gravity while hovering (vs default ~1700+)
	player.is_boosting = false
	player.boost_sprite.visible = false
	GlobalCanvasLayer.boost = false
	# Disable further dashing if meter is depleted
	if player.flymeter_current_amount >= 1:
		player.can_dash = true
	else:
		player.can_dash = false


func _fly_anim() -> void:
	if keep_airspin and player.ap.current_animation == "airspin":
		return
	player.ap.play("fly")
