extends Control

@export var next_scene_path: String = "res://Scenes/Menu/character_select_screen.tscn"  # Replace with your scene path
var fade_rect: ColorRect

func _ready() -> void:
	if Net.room_code != "":
		Net.leave()   # back from an online game
	$Title3/AnimationPlayer.play("fade")
	Pause.current_scene = ""
	Test.elapsed_sesion_time = 0

	# Create the black fade overlay
	fade_rect = ColorRect.new()
	fade_rect.color = Color.BLACK
	fade_rect.size = get_viewport_rect().size
	fade_rect.modulate.a = 0.0  # Start fully transparent
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade_rect)  # Add on top
	
	# SETTINGS, bottom left (also Esc / the controller's Select button)
	_settings_btn = Button.new()
	_settings_btn.text = "SETTINGS"
	_settings_btn.theme = preload("res://Scripts/UI/rush_theme.gd").build()
	_settings_btn.focus_mode = Control.FOCUS_NONE
	_settings_btn.add_theme_font_size_override("font_size", 28)
	_settings_btn.position = Vector2(30, get_viewport_rect().size.y - 90)
	_settings_btn.pressed.connect(func(): Pause.open_from_menu())
	add_child(_settings_btn)

	if Test.complete == true:
		await get_tree().create_timer(2.25).timeout
		$AudioStreamPlayer2D.play()

var has_started := false
var _settings_btn: Button

func _input(event):
	if has_started or Pause.visible:
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK):
		get_viewport().set_input_as_handled()
		Pause.open_from_menu()
		return
	if event is InputEventMouseButton and _settings_btn and _settings_btn.get_global_rect().has_point(event.position):
		return   # the button, not "press to start"

	if (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventKey and event.pressed and event.keycode == KEY_ENTER) \
		or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A):
			has_started = true
			$start/AudioStreamPlayer2D.play()
			fade_and_change_scene()


func fade_and_change_scene():
	var tween = create_tween()

	# Fade out the screen
	tween.tween_property(fade_rect, "modulate:a", 1.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# Fade out the audio
	tween.parallel().tween_property($AudioStreamPlayer2D, "volume_db", -80.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# Then change the scene
	tween.tween_callback(change_scene)


func change_scene():
	get_tree().change_scene_to_file(next_scene_path)


func _on_animation_player_animation_finished(anim_name: StringName) -> void:
		$Title3/AnimationPlayer.play("start")
		$start/AnimationPlayer.play("start")

	
