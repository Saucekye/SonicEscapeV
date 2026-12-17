extends Control

@onready var start: Sprite2D = $Start
@onready var tutorial_cover: ColorRect = $TutorialElements/TutorialCover
@onready var game_logo: TextureRect = $TutorialElements/GameLogo
@onready var characters_texture: TextureRect = $TutorialElements/Characters
@onready var example_balloon: DialogueManagerExampleBalloon = $ExampleBalloon
@onready var bosses: Control = $TutorialElements/Bosses
@onready var video: Control = $TutorialElements/Video
@onready var video_stream_player: VideoStreamPlayer = $TutorialElements/Video/VideoStreamPlayer
@onready var character_types: Control = $TutorialElements/CharacterTypes

const CUSTOM_WINDOW := preload("res://Scripts/Menu/custom_window.gd")

var wipe_rect: ColorRect
var fade_rect: ColorRect
var has_said_start : bool = false

func _enter_tree() -> void:
	Content.reload_custom()


func _ready():
	Test.add_version_label(self)
	Test.characterone = ""
	Test.charactertwo = ""
	Test.characterthree = ""
	Test.characterfour = ""
	Test.rings = 0
	Test.p2_rings = 0
	Test.p2_meter = 100
	Test.mikus_saved = 0   # new run
	Test.tricks_done = 0
	Test.p2_tricks_done = 0
	Test.p2_mikus_saved = 0
	Test.died_this_run = false
	Test.elapsed_sesion_time = 0.0
	Test.meter = 100
	Pause.current_scene = "Character_Select_Screen"
	tutorial_cover.visible = false
	create_flashy_intro()
	$Openingsfx.play()
	# Controller / keyboard navigation
	if Net.room_code != "":
		Net.leave()   # back from an online lobby or game
	# ONLINE: a copy of the TUTORIALS label, under it, that opens the online lobby
	if has_node("Tutorial"):
		var online_btn := $Tutorial.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Label
		online_btn.name = "Online"
		online_btn.text = "ONLINE"
		online_btn.offset_top += 70
		online_btn.offset_bottom += 70
		add_child(online_btn)
		online_btn.connect("tutorial", func(): get_tree().change_scene_to_file("res://Scenes/Menu/online_lobby.tscn"))
		# CUSTOM: your custom characters (the web version picks files with the browser)
		var custom_btn := $Tutorial.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Label
		custom_btn.name = "Custom"
		custom_btn.text = "CUSTOM"
		custom_btn.offset_top += 140
		custom_btn.offset_bottom += 140
		add_child(custom_btn)
		custom_btn.connect("tutorial", _open_custom)
		# SETTINGS: volume, window size and the rest, same as the pause menu
		var settings_btn := $Tutorial.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Label
		settings_btn.name = "Settings"
		settings_btn.text = "SETTINGS"
		settings_btn.offset_top += 210
		settings_btn.offset_bottom += 210
		add_child(settings_btn)
		settings_btn.connect("tutorial", func(): Pause.open_from_menu())
		var layer := CanvasLayer.new()   # on top of everything, in screen space
		layer.name = "CustomLayer"
		layer.layer = 20
		add_child(layer)
		var window := CUSTOM_WINDOW.new()
		layer.add_child(window)
		window.setup(self)
	# What the character you're on can do
	var card = preload("res://Scripts/Menu/ability_card.gd").new()
	card.name = "AbilityCard"
	add_child(card)
	card.setup(self)
	var nav = preload("res://Scripts/Menu/controller_select.gd").new()
	nav.name = "ControllerSelect"
	add_child(nav)
	nav.setup(self)
	
# CUSTOM: the window with your custom characters
func _open_custom() -> void:
	var window := get_node_or_null("CustomLayer/CustomWindow")
	if window:
		window.open()


# Back in the game window after changing the folder
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_inside_tree() and CustomCharacters.changed():
		var window := get_node_or_null("CustomLayer/CustomWindow")
		if window and window.visible:
			CUSTOM_WINDOW.reopen = true
		get_tree().reload_current_scene.call_deferred()


func create_flashy_intro():
	# Create wipe overlay
	wipe_rect = ColorRect.new()
	wipe_rect.size = get_viewport().get_visible_rect().size
	wipe_rect.color = Color.WHITE  # Start with bright flash
	wipe_rect.z_index = 100
	add_child(wipe_rect)
	
	var tween = create_tween()
	
	# Flash sequence: White -> Black -> Wipe out
	tween.tween_property(wipe_rect, "color", Color.BLACK, 0.1)
	
	# Lightning-fast wipe with bounce
#	tween.tween_method(update_wipe, 0.0, 1.2, 0.4).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	
	# Screen shake effect
	tween.parallel().tween_method(shake_screen, 0.0, 1.0, 0.4).set_delay(0.05)
	
	# Clean up
	tween.tween_callback(func():
		wipe_rect.queue_free()
		position = Vector2.ZERO)   # settle exactly back in place after the shake

func update_wipe(progress: float):
	if wipe_rect:
		var viewport_size = get_viewport().get_visible_rect().size
		wipe_rect.size.x = viewport_size.x * (1.0 - progress)

func shake_screen(progress: float):
	# Shake intensity decreases over time
	var intensity = (1.0 - progress) * 8.0
	position = Vector2(
		randf_range(-intensity, intensity),
		randf_range(-intensity, intensity)
	)

# FIXED: Make this function async and properly handle the scene change
func fade_and_change_scene(scene) -> void:
	var overlay = ColorRect.new()
	overlay.color = Color.BLACK
	overlay.modulate.a = 0.0  # Start transparent
	
	# Set size and position to cover entire viewport
	var viewport_size = get_viewport().get_visible_rect().size
	overlay.size = viewport_size
	overlay.position = Vector2.ZERO
	overlay.z_index = 1000 
	
	add_child(overlay)
	var tween = create_tween()
	
	# Fade out the screen
	tween.tween_property(overlay, "modulate:a", 1.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	
	# FIXED: Check if AudioStreamPlayer2D exists before trying to fade it
	tween.parallel().tween_property(MusicManager, "volume_db", -80.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	
	await tween.finished
	
	
	MusicManager.stop()
	# FIXED: Call the scene change function directly
	get_tree().change_scene_to_file(scene)

# FIXED: Make the click handler properly await the fade
func _on_start_sprite_clicked(sprite: Sprite2D) -> void:
	# Set current character counter index to 0
	Test.current_character_index = 0
	# Prevent multiple clicks during transition
	#set_process_input(false)
	#$Start/AudioStreamPlayer2.play()
	# FIXED: Await the fade and scene change
	await fade_and_change_scene("res://Scenes/Level/test3.tscn")

func _on_tutorial_tutorial() -> void:
	var resource = preload("res://dialogue/tutorial-1.dialogue")
	# Modify and set the dialogue system
	DialogueManager.show_example_dialogue_balloon(resource)
		
	tutorial_cover.visible = true
	start.visible = false
	has_said_start = false
	
func _end_tutorial() -> void:
	tutorial_cover.visible = false
	start.visible = true
	
