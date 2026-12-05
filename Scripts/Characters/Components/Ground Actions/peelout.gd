extends Components_Action

const MAX_PEELOUT_SPEED : int = 1800

const STOPPED := 30.0   # slower than this counts as standing still, so a little leftover speed doesn't stop it

func action() -> void:	
	# Guard: don't process peelout if spindash is active
	if player.is_spinningdash or player.inp_pressed("ui_down"):
		return
	if not player.is_ready and absf(player.motion.x) > STOPPED:
		return
	var up: bool = player.inp_pressed("ui_up")
	if player.is_ready and not up:
		if player.is_on_floor():
			_launch()   # let go of up: go (even holding left/right)
		else:
			player.is_ready = false
			player.is_spinning = false
			player.control_lock = false
			player.crouch = false
		return
	if up and player.is_on_floor():
		player.motion.x = 0

	# Holding left/right doesn't cancel it any more
	if player.is_on_floor() and up and player.ball == false and player.next_bounce == false and player.motion.x == 0:
		player.control_lock = true
		player.crouch = true
		if player.is_spinningdash == false and player.is_ready == false:
			player.ap.play("ready")
		
		if player.inp_pressed("ui_accept") and not player.is_spinning and not player.is_ready:
			revpeelout()

	elif not player.is_spinningdash and not player.is_ready:
		# Not in any special state — ensure flags are clean
		player.is_spinning = false


# Launch forward at full peel-out speed (let go before the rev finished, it still goes)
func _launch() -> void:
	if not player.is_spinning:
		player.spin_charge = maxi(player.spin_charge, 2)
	player.control_lock = false
	player.crouch = false
	player.sfx.pitch_scale = 1.5
	player.sfx.stream = load("res://Sounds/SonicSFX/spindash.MP3")
	player.sfx.play()
	player.time_elapsed = 300
	player.is_spinning = false
	player.is_ready = false
	player.spin_dash_speed = clamp(player.spin_charge * player.spin_dash_acc, 0, MAX_PEELOUT_SPEED)
	player.motion.x = player.spin_dash_speed * (1 if player.sprite.flip_h == false else -1)
	player.max_speed = 1800
	player.acc = 5000
	player.ap.play("Dash max")
	player.smokeemit()

func revpeelout():
	# Start the rev peel-out animation
	player.inp_pressed("ui_up")  # Note: this line has no effect - likely a leftover check
	player.ap.play("Revpeelout")
	player.is_ready = true
