extends Node2D

@export var chance: float = 0.5  # 50% chance

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if Net.online:
		Net.back_to_lobby()   # online: everyone goes back to the room together
		return
	if randf() <= 0.5:
		if Test.complete == true:
			get_tree().change_scene_to_file("res://GameOver/screen2.tscn")
		else:
			get_tree().change_scene_to_file("res://GameOver/screen1.tscn")
	else:
		Test.quit = true
	
