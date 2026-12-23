extends Node2D

var balloon
var new_dialogue: DialogueResource = load("res://dialogue/2.dialogue")

signal next
signal skip

var wait = 6
var fade_rect: ColorRect

func _ready():
	fade_rect = ColorRect.new()
	fade_rect.color = Color.BLACK
	fade_rect.size = get_viewport_rect().size
	fade_rect.modulate.a = 0.0  # Start fully transparent
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade_rect)  # Add on top
	
	balloon = $ExampleBalloon
	# this scene moves the lines on itself (advance()): the box taking clicks too moved it on twice, a line got skipped
	balloon.balloon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	balloon.dialogue_resource = new_dialogue
	balloon.start(new_dialogue, "start")

	# Automatic dialogue
	for i in range(13):
		await get_tree().create_timer(wait).timeout
		emit_signal("next")

		if i == 2:
			$AudioStreamPlayer.play()

		if i == 4:
			wait = 6

		if i == 5:
			wait = 14.75

	# Wait 5 seconds before the final dialogue
	$AnimationPlayer.play("play1")
	await (Engine.get_main_loop() as SceneTree).create_timer(4).timeout
	
	# Show the next dialogue
	emit_signal("next")
	$AnimationPlayer.play("play")
# Player controls the next 7 dialogue advances
	for i in range(73):
		await advance()
		if i == 21:
			$AnimationPlayer.play("play2")
		if i == 35:
			$AudioStreamPlayer.stream = load("res://FinalCutscene/Making Peace.MP3")
			$AudioStreamPlayer.volume_db = -80.0
			$AudioStreamPlayer.play()

			var tween = create_tween()
			tween.tween_property($AudioStreamPlayer, "volume_db", -5.0, 10.0)
			
	$AnimationPlayer.play("play3")		
	await get_tree().create_timer(5).timeout
	
	var new_dialogue: DialogueResource = load("res://dialogue/3.dialogue")
	balloon.dialogue_resource = new_dialogue
	balloon.start(new_dialogue, "start") 
	
	for i in range(4):
		await get_tree().create_timer(3.5).timeout
		emit_signal("next")
		
	for i in range(21):
		$AudioStreamPlayer.stop()
		await advance()
		
	new_dialogue = load("res://dialogue/4.dialogue")
	balloon.dialogue_resource = new_dialogue
	balloon.start(new_dialogue, "start")
	$AudioStreamPlayer.stream = load("res://FinalCutscene/Hug.MP3")
	$AudioStreamPlayer.play()
	$AnimationPlayer.play("play4")
	
		
	for i in range(20):
		if balloon.dialogue_line == null:
			break
		if balloon.dialogue_line.responses.size() > 0:
			await wait_for_promise()   # "I PROMISE": you have to actually press it
		else:
			await advance()
		if i == 1:
			$AnimationPlayer.play("play5")
		if i == 8:
			$AnimationPlayer.play("play6")
		
	var tween = create_tween()
	tween.tween_property($AudioStreamPlayer, "volume_db", -80.0, 12)
	await get_tree().create_timer(3).timeout
	
	get_tree().change_scene_to_file("res://Scenes/Results/Results.tscn")
	
	
			
# An answer on screen: it waits till you press it (click it, or A / Enter on it), it doesn't move on by itself
func wait_for_promise() -> void:
	var line = balloon.dialogue_line
	var menu = balloon.responses_menu
	await get_tree().process_frame
	var items: Array = menu.get_menu_items()
	if not items.is_empty():
		items[0].grab_focus()   # so a controller or keyboard can press it
	while is_inside_tree() and balloon.dialogue_line == line:
		await (Engine.get_main_loop() as SceneTree).process_frame
	# let go of the button first, so the same press doesn't move the next line on too
	while Input.is_action_pressed("ui_accept") or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await (Engine.get_main_loop() as SceneTree).process_frame


# A press: finishes the line if it's still being typed out, otherwise on to the next line
func advance() -> void:
	while is_inside_tree():
		await wait_for_input()
		var label = balloon.dialogue_label
		if label and label.is_typing:
			label.skip_typing()
			continue
		emit_signal("next")
		return


func wait_for_input():
		while true:
			if Input.is_action_just_pressed("ui_accept"):
				# Wait until the key is released
				await get_tree().process_frame
				while Input.is_action_pressed("ui_accept"):
					await (Engine.get_main_loop() as SceneTree).process_frame
				return

			if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				# Wait until the mouse button is released
				await (Engine.get_main_loop() as SceneTree).process_frame
				while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
					await (Engine.get_main_loop() as SceneTree).process_frame
				return

			await (Engine.get_main_loop() as SceneTree).process_frame
			
func fade_and_change_scene():
	var tween = create_tween()

	# Fade out the screen
	tween.tween_property(fade_rect, "modulate:a", 1.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# Fade out the audio
	tween.parallel().tween_property($AudioStreamPlayer, "volume_db", -80.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# Then change the scene
	tween.tween_callback(change_scene)


func change_scene():
	get_tree().change_scene_to_file("res://Scenes/Results/Results.tscn")


func _on_button_pressed() -> void:
	emit_signal("skip")
	fade_and_change_scene()
	
