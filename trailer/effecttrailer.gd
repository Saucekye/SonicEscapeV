extends Node2D

var player: CharacterBody2D
@export var offset: Vector2 = Vector2(-100, -150)
@export var rotation_speed := 5.0
@export var base_speed := 1.5
@export var max_speed := 4
@export var acceleration := 1
@export var direction_change_threshold := 0.3
var current_speed := base_speed
var _took_item := false   # he takes one item when he catches you (once)

# The higher your trick counter once he's out, the faster and angrier he gets
@export var anger_from := 21          ## tricks he's summoned at (no anger yet)
@export var anger_per_trick := 0.06   ## each trick past that: this much faster
@export var max_anger := 2.5          ## at most this many times as fast
@export var anger_shake := 2.0        ## at his angriest he shakes this many pixels
var _anim_speed := -1.0

var _peak := 0   # the highest the counter's been since he came (landing resets the counter; he stays mad)

func anger() -> float:
	_peak = maxi(_peak, int(GlobalCanvasLayer.tricks))
	return clampf(1.0 + maxf(_peak - anger_from, 0) * anger_per_trick, 1.0, max_anger)
const SCARE_WHILE_WATCHING := 2.5   # online, caught with others still going
var last_direction := Vector2.ZERO

func _ready() -> void:
	# Wait multiple frames to ensure all character scripts are initialized
	await get_tree().process_frame
	await (Engine.get_main_loop() as SceneTree).process_frame
	
	# Find initial player using group system
	player = _find_active_player()
	
	if player:
		global_position = player.global_position + offset
		
	$AudioStreamPlayer2D.play()

func _find_active_player() -> CharacterBody2D:
	# Use the group system - much more reliable!
	var players = get_tree().get_nodes_in_group("active_player")
	if players.size() > 0 and is_instance_valid(players[0]):
		return players[0]
	
	# Fallback: Check all CharacterBody2D nodes for is_player property
	var all_characters = get_tree().get_nodes_in_group("all_characters")
	for body in all_characters:
		if is_instance_valid(body) and "is_player" in body and body.is_player == true:
			return body
	
	return null

func _process(delta: float) -> void:
	if Test.ridenemies == true:
		queue_free()
		return
	
	# Check every frame for the active player
	var active_player = _find_active_player()
	
	# Switch to new player if it changed
	if active_player != player:
		player = active_player
		# Reset speed when switching targets
		current_speed = base_speed
		last_direction = Vector2.ZERO
	
	if not player or not is_instance_valid(player):
		return
	
	var direction = player.global_position - global_position
	
	if last_direction != Vector2.ZERO:
		var direction_normalized = direction.normalized()
		var angle_difference = abs(direction_normalized.angle_to(last_direction.normalized()))
		
		if angle_difference > direction_change_threshold:
			current_speed = base_speed
		else:
			current_speed = min(current_speed + acceleration * delta, max_speed)
	
	last_direction = direction
	
	var mad := anger()
	global_position = global_position.lerp(player.global_position, minf(current_speed * mad * delta, 1.0))
	# angrier: his animation runs faster and he shakes
	var ap := get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap:
		if _anim_speed < 0.0:
			_anim_speed = ap.speed_scale
		ap.speed_scale = _anim_speed * mad
	var spr := get_node_or_null("Sprite2D") as Node2D
	if spr:
		var k := (mad - 1.0) / maxf(max_anger - 1.0, 0.01) * anger_shake
		spr.position = Vector2(randi_range(-1, 1), randi_range(-1, 1)) * roundf(k) if k >= 0.5 else Vector2.ZERO
	
	var target_rotation = direction.angle()
	rotation = lerp_angle(rotation, target_rotation, rotation_speed * delta)
	
	if direction.x < 0:
		scale.y = -abs(scale.y)
	else:
		scale.y = abs(scale.y)

func _on_area_2d_body_entered(body: Node2D) -> void:
	# Check if the body is in the active_player group OR has is_player = true
	if body.is_in_group("Player") == true:
		if body.is_player == true:
			# he takes one of your items
			if not _took_item:
				_took_item = true
				Test.as_player(body, Test.lose_random_item)
			var instance: Node = null
			if Test.jumpscares:
				var scene = load("res://Scenes/Obstacles/2011X/exescreen.tscn")
				instance = scene.instantiate()
				get_parent().get_node("CanvasLayer").add_child(instance)
			else:
				Test.rings = 0   # caught all the same, just no jumpscare
			# Online it only starts the floor over once it has caught everyone
			if Net.exe_caught(body):
				get_tree().create_timer(SCARE_WHILE_WATCHING).timeout.connect(func():
					if is_instance_valid(instance):
						instance.queue_free())
				queue_free()
				return
			Test.fail = true
			Test.end = true
