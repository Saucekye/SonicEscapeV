extends Node2D
# Flowery, phase 2. Same node tree as phase 1; attacks go in the ATTACKS section.

signal health_changed(current: int, maximum: int)
signal update_health_bar(boss_health: int, boss_max_health: int)
signal defeated
signal end # the chunk's level script listens to this
signal video_ready # the phase 2 video is on screen (the level generator holds its white screen until then)

enum State { INACTIVE, INTRO, IDLE, ATTACKING, DYING }

@export_group("Fight Flow")
@export var auto_start: bool = true # the level generator also calls begin_fight(); only the first call counts

@export_group("Health")
@export var max_health: int = 15 # only used when testing phase 2 directly
@export var idle_time: float = 2.0

@export_group("Music")
@export var lyrics: FloweryLyrics

@export_group("Background")
@export var background_texture: Texture2D
@export var background_layer: int = -10

@export_group("Video Intro")
@export var intro_video: VideoStream # .ogv only; empty = skip straight to the intro
@export var video_pause_time: float = 5.0 # the video freezes here
@export var video_fade_time: float = 1.0 # how long the level takes to fade in
@export var video_volume_db: float = 0.0
@export var level_fade_nodes: Array[NodePath] = [] # the flowers and the top wall

@export_group("Intro")
@export var intro_delay: float = 1.0
@export var intro_anim: StringName = &"Floweridle"
@export var intro_voice: AudioStream
@export var intro_player_ball_anim: StringName = &"ball"
@export var intro_player_run_anim: StringName = &"Dash max"
@export var intro_start_height: float = 350.0
@export var intro_jump_time: float = 0.8
@export var intro_jump_height: float = 150.0
@export var intro_run_time: float = 0.8
@export var intro_run_distance: float = 200.0

@export_group("Camera")
@export var arena_camera: Camera2D
@export var hide_side_walls_on_wide_screens: bool = true

@export_group("Chase")
@export var chase_push_speed: float = 100.0 # 0 = no push

@export_group("Trail")
@export var trail_enabled: bool = true
@export var trail_interval: float = 0.04
@export var trail_life: float = 0.4
@export var trail_drift: float = 160.0
@export var trail_color: Color = Color(1.0, 1.0, 1.0, 0.4)
@export var trail_rainbow: bool = true
@export var trail_rainbow_speed: float = 1.0
@export_range(0.0, 1.0, 0.05) var trail_rainbow_saturation: float = 0.7

@export_group("Audio")
@export var sfx_bus: StringName = &"SFX"

var state: State = State.INACTIVE
var health: int
var active_player: CharacterBody2D

var _fight_requested := false
var _trail_timer := 0.0
var _sync: Node = null
var _start_position := Vector2.ZERO
var _trail_hue := 0.0
var _background: CanvasLayer
var _video: VideoStreamPlayer # stays paused as the background; "_video.paused = false" resumes it

# Add the names of your attack functions here, e.g. [&"attack_example"]
var attacks: Array[StringName] = []

@onready var sprite: Sprite2D = $Sprite2D
@onready var anim: AnimationPlayer = $Sprite2D/AnimationPlayer
@onready var hit_box: Area2D = $Sprite2D/HitBox
@onready var attack_box: Area2D = $Sprite2D/AttackBox
@onready var timer: Timer = $Timer
@onready var voice_player: AudioStreamPlayer = $AudioStreamPlayer
@onready var hit_sfx: Array[AudioStreamPlayer] = [$hitsfx, $hitsfx2]
@onready var idle_point: Marker2D = get_node_or_null("IdlePoint")


# ---------------- SETUP ----------------
func _ready() -> void:
	max_health = Test.boss_health(max_health)
	health = max_health
	timer.one_shot = true
	for s in hit_sfx:
		s.bus = sfx_bus
	if not timer.timeout.is_connected(_on_timer_timeout):
		timer.timeout.connect(_on_timer_timeout)
	if not hit_box.area_entered.is_connected(_on_hit_box_area_entered):
		hit_box.area_entered.connect(_on_hit_box_area_entered)
	attack_box.monitoring = false
	_setup_camera()
	_setup_background()
	var level := get_parent()
	if level and level.has_method("_on_node_2d_end"):
		var handler := Callable(level, "_on_node_2d_end")
		if not end.is_connected(handler):
			end.connect(handler)
	if auto_start:
		begin_fight.call_deferred()


# Called by the level generator: the HP phase 1 had left becomes a full bar
func setup_from_phase1(hp: int) -> void:
	max_health = maxi(hp, 1)
	health = max_health


func begin_fight() -> void:
	if _fight_requested:
		return
	_fight_requested = true
	# Give the new ground two physics frames to exist before the intro looks for it
	await get_tree().physics_frame
	await get_tree().physics_frame
	_resync_player()
	while active_player == null:
		await get_tree().process_frame
		_resync_player()

	_start_position = sprite.global_position
	sprite.global_position = _home()
	state = State.INTRO # no chase push and no damage during the video
	await _play_video_intro()
	GlobalSignals.disable_boss_ui.emit(false)
	_emit_health()
	await play_intro()
	if state == State.INTRO:
		_enter_idle()


func _setup_background() -> void:
	var layer := CanvasLayer.new()
	layer.layer = background_layer
	add_child(layer)
	_background = layer
	if background_texture == null:
		return
	var image := TextureRect.new()
	image.texture = background_texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(image)
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _setup_camera() -> void:
	var cam := arena_camera
	if cam == null and get_parent():
		var found := get_parent().find_children("*", "Camera2D", true, false)
		if not found.is_empty():
			cam = found[0] as Camera2D
	if cam == null:
		push_warning("Flowery P2: no arena camera found")
		return
	cam.make_current()
	cam.set_meta("touch_fitted", true)
	if not hide_side_walls_on_wide_screens:
		return
	var view := get_viewport().get_visible_rect().size
	var base_aspect := float(ProjectSettings.get_setting("display/window/size/viewport_width")) \
			/ float(ProjectSettings.get_setting("display/window/size/viewport_height"))
	var wider := (view.x / view.y) / base_aspect
	if wider <= 1.001:
		return
	var bottom := cam.offset.y + view.y * 0.5 / cam.zoom.y
	cam.zoom *= wider
	cam.offset.y = bottom - view.y * 0.5 / cam.zoom.y


# ---------------- VIDEO INTRO ----------------
# The video plays behind the (invisible) level, on top of the static background.
# At video_pause_time it freezes and stays as the background while the level fades in.
func _play_video_intro() -> void:
	if intro_video == null:
		video_ready.emit()
		if lyrics:
			lyrics.start()
		return

	# Hide the level, Flowery and the players, remembering how they looked
	var level_items: Array[CanvasItem] = []
	for path in level_fade_nodes:
		var item := get_node_or_null(path) as CanvasItem
		if item:
			level_items.append(item)
		else:
			push_warning("Flowery P2: can't fade '%s'" % path)
	level_items.append(sprite)
	var alphas: Array[float] = []
	for item in level_items:
		alphas.append(item.modulate.a)
		item.modulate.a = 0.0
	_trail_timer = INF # no trail copies while he is invisible

	var players: Array = []
	for p in _my_players():
		if p is Node2D and is_instance_valid(p):
			players.append([p, p.visible, p.is_physics_processing(), p.is_processing_input()])
			p.visible = false
			p.set_physics_process(false)
			p.set_process_input(false)

	var video := VideoStreamPlayer.new()
	video.stream = intro_video
	video.expand = true
	video.volume_db = video_volume_db
	video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background.add_child(video) # added after the image, so it is drawn over it
	video.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	video.play()
	_video = video

	# Wait for the first frame so the white screen never lifts onto an empty background
	var guard := 0
	while video.is_playing() and video.stream_position <= 0.0 and guard < 120:
		guard += 1
		await get_tree().process_frame
	video_ready.emit()

	# is_playing() turns false if the video ends before the pause time
	while video.is_playing() and video.stream_position < video_pause_time:
		await get_tree().process_frame
	video.paused = true

	if lyrics:
		lyrics.start()
	var fade := create_tween().set_parallel(true)
	for i in level_items.size():
		fade.tween_property(level_items[i], "modulate:a", alphas[i], video_fade_time)
	await fade.finished
	_trail_timer = 0.0

	# Give the players back; play_intro() moves them off screen right after this
	for entry in players:
		var p: Node2D = entry[0]
		if is_instance_valid(p):
			p.visible = entry[1]
			p.set_physics_process(entry[2])
			p.set_process_input(entry[3])


# ---------------- LOOP ----------------
func _process(delta: float) -> void:
	_resync_player()
	_update_trail(delta)


func _physics_process(delta: float) -> void:
	if state != State.IDLE and state != State.ATTACKING:
		return
	for p in (_my_players() if _online() else BossTargets.ours(get_tree())):
		if p is CharacterBody2D:
			p.move_and_collide(Vector2.LEFT * chase_push_speed * delta)


func _resync_player() -> void:
	if _online():
		active_player = _sync.net._local_player() as CharacterBody2D
		return
	var p := BossTargets.pick(self)
	if p:
		active_player = p as CharacterBody2D


func _home() -> Vector2:
	return idle_point.global_position if idle_point else _start_position


func _enter_idle() -> void:
	if state == State.DYING:
		return
	state = State.IDLE
	_play_anim(&"Floweridle")
	timer.start(idle_time)


func _on_timer_timeout() -> void:
	if state != State.IDLE:
		return
	if attacks.is_empty():
		_enter_idle()
		return
	state = State.ATTACKING
	call(attacks.pick_random())


# ---------------- ATTACKS ----------------
# Each attack is a function that ends by calling _enter_idle().
# After every "await", stop if state != State.ATTACKING (he may have died).


# ---------------- INTRO ----------------
func play_intro() -> void:
	state = State.INTRO
	timer.stop()
	for p in _my_players():
		if p is Node2D and is_instance_valid(p):
			_player_entrance(p)
	if intro_delay > 0.0:
		await get_tree().create_timer(intro_delay).timeout
	_play_anim(intro_anim)
	var length := intro_jump_time + intro_run_time
	if anim.has_animation(intro_anim):
		length = maxf(length, anim.get_animation(intro_anim).length)
	if intro_voice:
		voice_player.stream = intro_voice
		voice_player.play()
		length = maxf(length, intro_voice.get_length())
	await get_tree().create_timer(length).timeout


func _player_entrance(p: Node2D) -> void:
	var goal := p.global_position
	if _online():
		goal.x -= 60.0 * (_sync.net.my_id - 1)
	var was_physics := p.is_physics_processing()
	var was_process := p.is_processing()
	p.set_physics_process(false)
	p.set_process(false)
	var trees: Array = []
	for tree in p.find_children("*", "AnimationTree", true, false):
		if tree.active:
			tree.active = false
			trees.append(tree)

	if p is CharacterBody2D:
		var from: Transform2D = p.global_transform
		from.origin = goal
		var hit := KinematicCollision2D.new()
		if p.test_move(from, Vector2.DOWN * 3000.0, hit):
			goal.y += hit.get_travel().y

	var view: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	var start := Vector2(view.position.x - 120.0, goal.y - intro_start_height)
	var land := Vector2(maxf(goal.x - intro_run_distance, start.x), goal.y)
	var sprite_node := p.get_node_or_null("Sprite2D") as Sprite2D
	if sprite_node:
		sprite_node.flip_h = false

	p.global_position = start
	var jump := p.create_tween()
	if intro_delay > 0.0:
		jump.tween_interval(intro_delay)
	jump.tween_method(_intro_arc.bind(p, start, land), 0.0, 1.0, maxf(intro_jump_time, 0.01))
	await jump.finished
	if not is_instance_valid(p):
		return

	var run := p.create_tween()
	run.tween_method(_intro_run.bind(p, land, goal), 0.0, 1.0, maxf(intro_run_time, 0.01))
	await run.finished
	if not is_instance_valid(p):
		return

	if p is CharacterBody2D:
		p.velocity = Vector2.ZERO
	for tree in trees:
		if is_instance_valid(tree):
			tree.active = true
	p.set_physics_process(was_physics)
	p.set_process(was_process)


func _intro_arc(t: float, p: Node2D, start: Vector2, land: Vector2) -> void:
	var x := lerpf(start.x, land.x, t)
	var y := lerpf(start.y, land.y, t * t) - sin(t * PI) * intro_jump_height
	p.global_position = Vector2(x, y)
	_keep_player_anim(p, [intro_player_ball_anim, &"spindash", &"jump"])


func _intro_run(t: float, p: Node2D, land: Vector2, goal: Vector2) -> void:
	p.global_position = land.lerp(goal, t)
	_keep_player_anim(p, [intro_player_run_anim, &"running", &"sprint"])


func _keep_player_anim(p: Node, names: Array) -> void:
	var players := p.find_children("*", "AnimationPlayer", true, false)
	for wanted in names:
		for ap in players:
			for full_name in ap.get_animation_list():
				if String(full_name).get_file().to_lower() == String(wanted).to_lower():
					if ap.current_animation != full_name or not ap.is_playing():
						ap.play(full_name)
					return


# ---------------- TRAIL ----------------
func _update_trail(delta: float) -> void:
	if not trail_enabled or state == State.INACTIVE or state == State.DYING:
		return
	if not sprite.visible or sprite.texture == null:
		return
	_trail_timer -= delta
	if _trail_timer > 0.0:
		return
	_trail_timer = trail_interval
	var g := Sprite2D.new()
	g.texture = sprite.texture
	g.hframes = sprite.hframes
	g.vframes = sprite.vframes
	g.frame = sprite.frame
	g.region_enabled = sprite.region_enabled
	g.region_rect = sprite.region_rect
	g.centered = sprite.centered
	g.offset = sprite.offset
	g.flip_h = sprite.flip_h
	g.flip_v = sprite.flip_v
	g.top_level = true
	add_child(g)
	g.global_transform = sprite.global_transform
	g.z_as_relative = sprite.z_as_relative
	g.z_index = sprite.z_index - 1
	g.modulate = trail_color
	if trail_rainbow:
		_trail_hue = fposmod(_trail_hue + trail_interval * trail_rainbow_speed, 1.0)
		g.modulate = Color.from_hsv(_trail_hue, trail_rainbow_saturation, 1.0, trail_color.a)
	var tw := g.create_tween().set_parallel(true)
	tw.tween_property(g, "global_position:x", g.global_position.x - trail_drift, trail_life)
	tw.tween_property(g, "modulate:a", 0.0, trail_life)
	tw.chain().tween_callback(g.queue_free)


# ---------------- HEALTH AND DAMAGE ----------------
func _emit_health() -> void:
	health_changed.emit(health, max_health)
	update_health_bar.emit(health, max_health)


func _on_hit_box_area_entered(area: Area2D) -> void:
	if state != State.IDLE and state != State.ATTACKING:
		return
	if area.is_in_group("item"):
		take_damage(1)
		area.get_parent().queue_free()
	if area.is_in_group("Playerattack"):
		take_damage(1)
		if area.is_in_group("Player"):
			var p = area.get_parent()
			if "can_stomp" in p:
				p.can_stomp = true
			if "bounce" in p:
				p.bounce = 0


func take_damage(amount: int = 1) -> void:
	if state != State.IDLE and state != State.ATTACKING:
		return
	health = maxi(health - amount, 0)
	_emit_health()
	hit_sfx.pick_random().play()
	_flash()
	if health <= 0:
		_die()


func _flash() -> void:
	var mat := sprite.material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("flash_amount", 1.0)
	await get_tree().create_timer(0.1).timeout
	mat.set_shader_parameter("flash_amount", 0.0)


func _play_anim(anim_name: StringName) -> void:
	if anim.has_animation(anim_name):
		anim.play(anim_name)
	else:
		push_warning("Flowery P2: missing animation '%s'" % anim_name)


func _die() -> void:
	state = State.DYING
	GlobalCanvasLayer.tricks += 10
	if lyrics:
		lyrics.stop(0.8)
	timer.stop()
	voice_player.stop()
	attack_box.set_deferred("monitoring", false)
	_play_anim(&"death")
	var overlay := get_node_or_null("TextureRect/AnimationPlayer") as AnimationPlayer
	if overlay and overlay.has_animation(&"end"):
		overlay.play(&"end")
	Engine.time_scale = 0.25
	var fall := create_tween().set_parallel(true)
	fall.tween_property(sprite, "global_position:y", sprite.global_position.y + 1500, 1.2) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fall.tween_property(sprite, "rotation", sprite.rotation + TAU * 2, 1.2)
	await get_tree().create_timer(0.35, true, false, true).timeout
	Engine.time_scale = 1.0
	await fall.finished
	defeated.emit()
	end.emit()
	queue_free()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


# ---------------- ONLINE (basic: intro and health only) ----------------
func net_setup(sync: Node) -> void:
	_sync = sync

func _online() -> bool:
	return _sync != null and _sync.net.online

func _my_players() -> Array:
	if not _online():
		return BossTargets.everyone(get_tree())
	var me = null if _sync.net.spectating else _sync.net._local_player()
	return [me] if me else []

func net_fight_started() -> bool:
	return _fight_requested

func net_in_middle() -> bool:
	return false

func net_start_middle() -> void:
	pass

func net_state() -> Dictionary:
	return {}

func net_apply_state(_d: Dictionary) -> void:
	pass

func net_event(_m: Dictionary) -> void:
	pass

func net_message(_m: Dictionary) -> void:
	pass

func net_set_health(value: int) -> void:
	health = value
	_emit_health()
	if health <= 0 and state != State.DYING:
		_die()
