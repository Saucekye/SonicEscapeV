extends Node2D

func _ready() -> void:
	if randf() < 0.5:
		$Label2.text = "Your Actions have Consequences"
	else:
		$Label2.text = "There are no Second Chances"


func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	Test.quit = true
	# then back to character select (nothing picked up Test.quit: it sat on a black screen forever)
	await get_tree().create_timer(0.6).timeout
	(Engine.get_main_loop() as SceneTree).change_scene_to_file("res://Scenes/Menu/character_select_screen.tscn")
