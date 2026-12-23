extends Control

@onready var start: Sprite2D = $Start
@onready var tutorial_cover: ColorRect = $TutorialElements/TutorialCover
@onready var game_logo: TextureRect = $TutorialElements/GameLogo
@onready var characters_texture: TextureRect = $TutorialElements/Characters
@onready var example_balloon: DialogueManagerExampleBalloon = $ExampleBalloon
@onready var bosses: Control = $TutorialElements/Bosses
@onready var video: Control = $TutorialElements/Video
@onready var video_stream_player: VideoStreamPlayer = $TutorialElements/Video/VideoStreamPlayer
@onready var salvage_video_stream_player: VideoStreamPlayer = $TutorialElements/Video/SalvageVideoStreamPlayer2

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
	Test.super_start = false   # the code has to be put in again each time
	# Make sure to reset the floor count after strating a boss rush
	if Test.boss_rush:
		Test.level = 0
	Test.boss_rush = false     # START is a normal run; BOSS RUSH turns it on
	Test.salvage_mode = false
	Test.custom_run = []       # and not one of your own (those start from the Level Maker)
	Test.super_kept = {}       # nobody starts Super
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
		# LEVEL MAKER: make your own levels, play them, share them
		var maker_btn := $Tutorial.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Label
		maker_btn.name = "LevelMaker"
		maker_btn.text = "LEVEL MAKER"
		maker_btn.offset_top += 280
		maker_btn.offset_bottom += 280
		add_child(maker_btn)
		maker_btn.connect("tutorial", _open_maker)
		# BOSS RUSH: every boss back to back
		var rush_btn := $Tutorial.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Label
		rush_btn.name = "BossRush"
		rush_btn.text = "BOSS RUSH"
		rush_btn.offset_top += 350
		rush_btn.offset_bottom += 350
		add_child(rush_btn)
		rush_btn.connect("tutorial", _start_rush)
		# SALVAGE: just Salvage, each escape a harder one
		var salv_btn := $Tutorial.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Label
		salv_btn.name = "SalvageMode"
		salv_btn.text = "SALVAGE"
		salv_btn.offset_top += 420
		salv_btn.offset_bottom += 420
		add_child(salv_btn)
		salv_btn.connect("tutorial", _start_salvage)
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
	
# SALVAGE MODE: as whoever you've picked (Sonic if nobody)
func _start_salvage() -> void:
	if Test.characterone == "":
		_pick_sonic()
		if Test.characterone == "":
			Test.characterone = "Sonic"
	Test.current_character_index = 0
	Test.start_salvage_mode()
	preload("res://Scenes/Salvage/salvage_transition.gd").go(get_tree())


# BOSS RUSH: as whoever you've picked (Sonic if nobody)
func _start_rush() -> void:
	if Test.characterone == "":
		_pick_sonic()
		if Test.characterone == "":
			Test.characterone = "Sonic"
	Test.current_character_index = 0
	Test.start_boss_rush()
	await fade_and_change_scene("res://Scenes/Level/test3.tscn")


# LEVEL MAKER: plays as whoever you've picked (Sonic if nobody)
func _open_maker() -> void:
	get_tree().change_scene_to_file(Test.MAKER_SCENE)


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
	(Engine.get_main_loop() as SceneTree).change_scene_to_file(scene)

# FIXED: Make the click handler properly await the fade
func _on_start_sprite_clicked(sprite: Sprite2D) -> void:
	# Set current character counter index to 0
	Test.current_character_index = 0
	# Prevent multiple clicks during transition
	#set_process_input(false)
	#$Start/AudioStreamPlayer2.play()
	# Reset floor count if player was previously in a boss rush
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
	



# SECRET: Super Sonic for the whole run.
# Keyboard / controller: up, up, down, down, left, right, left, right.
# Touch / mouse: tap Sonic 7 times quickly.
const SUPER_CODE := ["ui_up", "ui_up", "ui_down", "ui_down", "ui_left", "ui_right", "ui_left", "ui_right"]
const SUPER_TAPS := 7
const SUPER_TAP_WINDOW := 3.0   # seconds for the taps
const SUPER_LABEL_TIME := 1.6   # how long "Super Sonic" shows
const SUPER_LABEL_SIZE := 28    # its text size
const SUPER_LABEL_Y := 0.12      # how far down the screen it shows (0 top, 1 bottom)
var _code_at := 0
var _taps: Array[float] = []
var _sonic_hooked := false

func _input(event: InputEvent) -> void:
	if not _sonic_hooked:
		_hook_sonic_taps()
	if Test.super_start or event.is_echo():
		return
	for a in ["ui_up", "ui_down", "ui_left", "ui_right"]:
		if event.is_action_pressed(a):
			if a == SUPER_CODE[_code_at]:
				_code_at += 1
				if _code_at >= SUPER_CODE.size():
					_code_at = 0
					_super_unlocked()
			else:
				_code_at = 1 if a == SUPER_CODE[0] else 0
			return


func _sonic_slot() -> Node:
	for n in find_children("Sonic", "", true, false):
		if n.has_signal("sprite_selected"):
			return n
	return null


func _hook_sonic_taps() -> void:
	_sonic_hooked = true
	var slot := _sonic_slot()
	if slot == null:
		return
	slot.sprite_selected.connect(func(_s): _sonic_tapped())
	slot.sprite_deselected.connect(func(_s): _sonic_tapped())


func _sonic_tapped() -> void:
	if Test.super_start:
		return
	var now := Time.get_ticks_msec() / 1000.0
	_taps.append(now)
	while _taps.size() > 0 and now - _taps[0] > SUPER_TAP_WINDOW:
		_taps.pop_front()
	if _taps.size() >= SUPER_TAPS:
		_taps.clear()
		_super_unlocked()


func _pick_sonic() -> void:
	var slot := _sonic_slot()
	if slot:
		if not slot.is_selected:
			slot.select_sprite()   # Sonic picked for you


func _super_unlocked() -> void:
	Test.super_start = true
	_pick_sonic.call_deferred()
	var sfx := AudioStreamPlayer.new()
	sfx.stream = load("res://Sounds/SonicSFX/sparklesfx.MP3")
	sfx.bus = &"SFX"
	add_child(sfx)
	sfx.play()
	sfx.finished.connect(sfx.queue_free)
	# just the words, small and white
	var label := Label.new()
	label.text = "Super Sonic"
	label.add_theme_font_size_override("font_size", SUPER_LABEL_SIZE)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position = Vector2(get_viewport_rect().size.x * 0.5 - 300.0, get_viewport_rect().size.y * SUPER_LABEL_Y)
	label.size = Vector2(600, 40)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	var tw := label.create_tween()
	tw.tween_interval(SUPER_LABEL_TIME)
	tw.tween_property(label, "modulate:a", 0.0, 0.6)
	tw.tween_callback(label.queue_free)
