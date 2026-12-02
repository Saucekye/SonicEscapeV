extends Area2D

@export var position_reset_marker : Marker2D

func _on_body_entered(body: Node2D) -> void:
	if !body.is_in_group("active_player"):
		return
	await get_tree().create_timer(0.3).timeout
	body.global_position = position_reset_marker.global_position
	body.global_position.y -= 20
