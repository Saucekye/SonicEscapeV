extends Components_Action

@onready var boost_startaudio: AudioStreamPlayer = $BoostStartaudio

@export var max_speed_startup : int = 1500
@export var x_speed_increase : int = 15
@export var meter_cost_inital : float = 5
@export var meter_cost : float = 0.3

func air_handler() -> void:
	if !player.inp_pressed("airspin"):
		player.boost_sprite.visible = false
		GlobalCanvasLayer.boost = false
		player.is_boosting = false
	elif player.is_player and player.is_boosting:
		player.my_meter -= Test.meter_cost(meter_cost, player)
		if player.my_meter <= 0:
			player.my_meter = 0
			
func action() -> void:
	if player.grinding:
		return   # boosting on a rail is handled by the rail
	if player.my_meter < Test.meter_cost(meter_cost, player) or player.ball or player.grinding or (player.inp_pressed("ui_up") or player.inp_pressed("ui_down")) or (!player.inp_pressed("airspin") or player.direction == 0):
		player.boost_sprite.visible = false
		GlobalCanvasLayer.boost = false
		player.is_boosting = player.inp_pressed("airspin") and player.is_boosting
		return
	
	# Prevent from doing action while on wall
	if player.wall_cast.is_colliding() or player.wall_cast_2.is_colliding():
		player.is_boosting = false
		player.boost_sprite.visible = false
		GlobalCanvasLayer.boost = false
		return
		
	# Functionality if boost is pressed after all the conditions are met
	if player.inp_just_pressed("airspin"):
		# Starting the dash comes at a greater cost
		if player.my_meter < Test.meter_cost(meter_cost_inital, player):
			player.is_boosting = false
			return
		if player.is_player:
			player.my_meter -= Test.meter_cost(meter_cost_inital, player)
			boost_startaudio.play()
			player.boost_sprite.play("shockwave")
			GlobalSignals.emit_signal("camerashake")
		player.motion.x = max_speed_startup * Test.boost_scale(player) * player.direction
		player.is_boosting = true
	elif player.is_boosting:
		if player.is_player:
			player.boost_sprite.visible = true
			GlobalCanvasLayer.boost = true
		player.motion.x += x_speed_increase * Test.boost_scale(player) * player.direction
	else:
		player.boost_sprite.visible = false
		GlobalCanvasLayer.boost = false
		
	#  Allow teammates to boost too, but do not consume meter for them
	if player.is_player and player.is_boosting:
		player.my_meter -= Test.meter_cost(meter_cost, player)
		
	if player.my_meter <= 0:
		player.my_meter = 0
