extends Sprite2D
var base_position = Vector2.ZERO
var mobile_var = "Good"
var rng = RandomNumberGenerator.new()
var music_bus_index = AudioServer.get_bus_index("Music")
var textures = []
var texture_change = false
var follower_spawned = false
var follower_scene = preload("res://Scenes/Obstacles/2011X/exe.tscn")
var follower_instance = null

# The rating pop-up (Miku sliding up from the bottom) was laid out for a 1600x900 screen.
# Phones are wider, so the screen is only 720 tall: everything moves up to sit on the real bottom
const DESIGN_HEIGHT := 900.0
var _good_keys := []   # the pop-up's own positions

func _fit_popup() -> void:
	var lib: AnimationLibrary = $AnimationPlayer.get_animation_library(&"")
	if lib == null or not lib.has_animation(&"Good"):
		return
	if _good_keys.is_empty():
		# our own copy, so the shared scene isn't changed
		var own := AnimationLibrary.new()
		for n in lib.get_animation_list():
			own.add_animation(n, lib.get_animation(n).duplicate() if n == &"Good" else lib.get_animation(n))
		$AnimationPlayer.remove_animation_library(&"")
		$AnimationPlayer.add_animation_library(&"", own)
		lib = own
		var a: Animation = lib.get_animation(&"Good")
		var t := a.find_track(^".:position", Animation.TYPE_VALUE)
		if t < 0:
			return
		for k in a.track_get_key_count(t):
			_good_keys.append(a.track_get_key_value(t, k))
	var a: Animation = lib.get_animation(&"Good")
	var t := a.find_track(^".:position", Animation.TYPE_VALUE)
	var up := get_viewport().get_visible_rect().size.y - DESIGN_HEIGHT
	for k in _good_keys.size():
		a.track_set_key_value(t, k, _good_keys[k] + Vector2(0, up))


# Called when the node enters the scene tree for the first time
func _ready() -> void:
	Net.exe_summoned.connect(spawn_follower)   # someone else summoned it
	$CanvasLayer/Label2.anchor_left = 0.5
	$CanvasLayer/Label2.anchor_top = 0.5
	$CanvasLayer/Label2.anchor_right = 0.5
	$CanvasLayer/Label2.anchor_bottom = 0.5
	base_position = Vector2(536,280)
	$CanvasLayer/Label2.position = base_position
	$CanvasLayer/Label2.pivot_offset = $CanvasLayer/Label2.size / 2
	
	textures = [
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Obstacles/2011X/Sprite-00062.png"),
		preload("res://Sprites/Background/Eggman/Sprite-0006.png"),
		preload("res://Sprites/Background/Eggman/Sprite-0006.png"),
		preload("res://Sprites/Background/Eggman/Sprite-0006.png"),
	]

func update_position_based_on_orientation():
	var screen_size = get_viewport().size
	var is_mobile_res = abs(screen_size.x - 1600) < 10 and abs(screen_size.y - 720) < 10
	mobile_var = "Good"

func spawn_follower():
	if follower_spawned or not Test.exe_allowed():
		return   # never in the rest areas
	# Option 1: If you created a scene file
	follower_instance = follower_scene.instantiate()
	get_parent().get_parent().add_child(follower_instance)
	follower_spawned = true
	Net.call_exe()   # online: it comes for everyone

# Called every frame. 'delta' is the elapsed time since the previous frame.
const EXE_PICTURE := "res://Sprites/Obstacles/2011X/Sprite-00062.png"

func _process(delta: float) -> void:
	$CanvasLayer/Label2.text = str(GlobalCanvasLayer.tricks)
	$CanvasLayer/Label2.scale = Vector2(10+GlobalCanvasLayer.tricks, 10+GlobalCanvasLayer.tricks)
	var shake_intensity = min(GlobalCanvasLayer.tricks, 50)
	var shake_offset = Vector2(rng.randf_range(-shake_intensity/4, shake_intensity/4), rng.randf_range(-shake_intensity, shake_intensity))
	$CanvasLayer/Label2.position = base_position + shake_offset
	
	if GlobalCanvasLayer.tricks < 3:
		$CanvasLayer/Label2.visible = false
		$CanvasLayer/TextureRect.modulate.a = 0
		$CanvasLayer/TextureRect2.modulate.a = 0
		AudioServer.set_bus_volume_db(music_bus_index, (Pause.music_db + Pause.mix_music_db))   # the Music slider
		texture_change = false
	else:
		$CanvasLayer/Label2.visible = true
		
	var exe_ok := Test.exe_allowed()   # not in rest areas or boss fights
	if not exe_ok:
		AudioServer.set_bus_volume_db(music_bus_index, (Pause.music_db + Pause.mix_music_db))   # the Music slider
		$CanvasLayer/TextureRect.modulate.a = 0
		$CanvasLayer/TextureRect2.modulate.a = 0
	if GlobalCanvasLayer.tricks > 20 and exe_ok:
		$CanvasLayer/Label2.modulate = Color(1, 0, 0)
		$CanvasLayer/TextureRect.modulate.a = min(GlobalCanvasLayer.tricks / 22.0, 1.0)
		
		# 21 or more always summons 2011X
		var new_texture = textures[0]
		for t in textures:
			if t.resource_path == EXE_PICTURE:
				new_texture = t
		var summon: bool = new_texture.resource_path == EXE_PICTURE
		if not Test.jumpscares:
			new_texture = textures[-1]   # Eggman, not Sonic.exe (he still comes)
		if texture_change == false:  
			$CanvasLayer/TextureRect.texture = new_texture
			texture_change = true
			if summon and not follower_spawned:
				spawn_follower()
			
	elif GlobalCanvasLayer.tricks > 15 and exe_ok:
		$CanvasLayer/TextureRect2.modulate.a = min(GlobalCanvasLayer.tricks / 22.0, 1.0)
		var new_volume = max(-GlobalCanvasLayer.tricks * 1.25, -80)
		AudioServer.set_bus_volume_db(music_bus_index, (Pause.music_db + Pause.mix_music_db) + new_volume)
		
	elif GlobalCanvasLayer.tricks > 9:
		$CanvasLayer/Label2.modulate = Color(1, 1, 0) 
	else:
		$CanvasLayer/Label2.modulate = Color(1, 1, 1)
	
	match Test.trick:
		"good":
			_fit_popup()
			$AnimationPlayer.play(mobile_var)
			$Label.text = "GOOD!"
			$Label.modulate = Color(1, 1, 1)
			
	
		"great":
			_fit_popup()
			$AnimationPlayer.play(mobile_var)
			$Label.text = "GREAT!!"
			$Label.modulate = Color(1, 1, 1)
		
		"awesome":
			_fit_popup()
			$AnimationPlayer.play(mobile_var)
			$Label.text = "AWESOME!!!"
			$Label.modulate = Color(1, 1, 0)
		
		"amazing":
			_fit_popup()
			$AnimationPlayer.play(mobile_var)
			$Label.text = "AMAZING!!!!!!"
			$Label.modulate = Color(1, 0, 0)
			
		"outstanding":
			_fit_popup()
			$AnimationPlayer.play(mobile_var)
			$Label.text = "OUTSTANDING!!!"
			$Label.modulate = Color(1, 1, 0)
			
	Test.trick = ""
		
