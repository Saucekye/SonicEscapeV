extends Components_Action

## Cream: with enough meter the swipe sends Cheese after the nearest enemy
@export var cheese := false
@export var cheese_cost := 50.0

func action() -> void:
	if not (player.inp_just_pressed("airspin") and not player.inp_pressed("ui_down") and not player.dashed and not player.swipe):
		return
	
	# Swipe attack — short animation window that damages enemies on contact.
	# Sets swipe = true so the attackbox and animations know an attack is active.
	player.swipe = true
	player.dashed = true
	player.flying = false   # Cancel flight during the attack
	player.ball = false
	player.crouch = false
	player.ap.play("swipe")
	shake_a_little()
	if cheese and player.is_player and player.my_meter >= cheese_cost:
		player.my_meter -= cheese_cost
		var c := preload("res://Scripts/Characters/Components/cheese.gd").new()
		c.heading = Vector2(-1 if player.sprite.flip_h else 1, 0)
		player.get_parent().add_child(c)
		c.global_position = player.global_position + Vector2(c.heading.x * 30, -20)
	await get_tree().create_timer(0.25).timeout  # Attack active window
	player.dashed = false
	player.falling = false
	player.swipe = false
	player.fall_gravity = player.default
