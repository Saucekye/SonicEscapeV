extends Node2D
# Flowery, phase 2. Same node tree as phase 1; attacks go in the ATTACKS section.

signal health_changed(current: int, maximum: int)
signal update_health_bar(boss_health: int, boss_max_health: int)
signal defeated
signal end # the chunk's level script listens to this
signal lunge_done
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

@export_group("Running (like the Sonic Advance 2 bosses)")
@export var run_speed: float = 600.0 ## how fast the floor goes by; let go and you keep running in place at this speed
@export var catch_up: bool = true ## between attacks he drops back to you, hangs there (hit him!), then races ahead
@export var catch_up_gap: float = 120.0 ## how far ahead of you he stops when he drops back
@export_range(0.0, 1.0, 0.05) var catch_up_drop: float = 1.0 ## how far down toward you he comes (0 = stays up, 1 = right above your head)
@export var catch_up_extra_time: float = 1.2 ## he waits this much longer when he drops back, so there's time to hit him
@export var catch_up_hitbox: float = 1.8 ## his hitbox is this much bigger while he's down by you

@export_group("Trail")
@export var trail_enabled: bool = true
@export var trail_interval: float = 0.04
@export var trail_life: float = 0.4
@export var trail_drift: float = 160.0
@export var trail_color: Color = Color(1.0, 1.0, 1.0, 0.4)
@export var trail_rainbow: bool = true
@export var trail_rainbow_speed: float = 1.0
@export_range(0.0, 1.0, 0.05) var trail_rainbow_saturation: float = 0.7

@export_group("Debug")
@export var debug_log_animations: bool = false # prints every animation and attack change (with the time) in the Output panel

@export_group("Audio")
@export var sfx_bus: StringName = &"SFX"
## Flowery's sound effects, this much quieter than the files (dB)
@export var sfx_trim_db := -7.0

@export_group("Attack: Bouncing Sprites")
# Sprites fly in from the right, off screen, and bounce along the floor and ceiling until they leave on the left.
# Some are blue: those are safe to hit, break when the player stomps/attacks them, and pay out the rewards below.
@export var bounce_sprites: Array[Texture2D] = [] # one is picked at random for each; empty = plain circles
@export var bounce_count: int = 12 # how many spawn per attack
@export var bounce_spawn_interval: float = 0.5 # seconds between one spawn and the next (smaller = more often)
@export var bounce_spawn_jitter: float = 0.0 # each gap is randomly this many seconds longer or shorter
@export_range(0.0, 1.0, 0.05) var bounce_blue_chance: float = 0.25 # chance that a sprite is blue and breakable
@export var bounce_blue_tint: Color = Color(0.4, 0.7, 1.0) # tint on blue sprites; also the colour of the break particles
@export var bounce_radius: float = 36.0 # radius of the circle hitbox (px)
@export var bounce_fit_sprite: bool = true # true: each texture is scaled so it fills the hitbox circle
@export var bounce_sprite_scale: Vector2 = Vector2.ONE # extra scale on the sprite (the hitbox is not affected)
@export var bounce_spin_max: float = 0.0 # radians per second; each sprite spins at a random speed up to this, either way
@export var bounce_speed_min: float = 250.0 # speed to the left (random between min and max)
@export var bounce_speed_max: float = 400.0
@export var bounce_vertical_speed_max: float = 500.0 # starting up/down speed, random up to this
@export var bounce_gravity: float = 1400.0
@export_range(0.5, 1.2, 0.01) var bounce_restitution: float = 1.0 # 1 = keeps its bounce height, lower = slowly settles
@export var bounce_space_node: NodePath # node whose coordinates the floor/ceiling numbers use. Empty = the arena (this node's parent)
@export var bounce_floor_y: float = 700.0 # y of the floor the sprites bounce on
@export var bounce_ceiling_y: float = 70.0 # y of the ceiling
@export var bounce_windup_anim: StringName = &"jaronaWindup" # Flowery's animation while the sprites go out (the same one as the phase 1 walls); empty = keep the idle one
@export var bounce_recover_anim: StringName = &"" # optional animation played after the last one has spawned (then he goes back to Floweridle); empty = skip
@export var bounce_windup_time: float = 0.5
@export var bounce_wait_for_clear: bool = true # true: the attack ends when the last sprite has gone, not when it spawned
@export var bounce_end_delay: float = 0.5
@export_range(0.1, 1.5, 0.05) var bounce_hitbox_scale: float = 0.7 # the circle hitbox is this fraction of bounce_radius (the sprite itself keeps its size)
@export var bounce_show_hitbox: bool = false # draws the hitbox as an opaque circle BEHIND each sprite
# Overlay colour: random, but never blue or purple. A blue (breakable) sprite always gets the blue tint above.

@export_group("Attack: Jarona (homing lunge)")
@export var jarona_count: int = 4 # lunges per attack
@export var jarona_start_speed: float = 600.0
@export var jarona_speed_increase: float = 100.0 # after a lunge that missed or was parried
@export var jarona_speed_decrease: float = 150.0 # after a lunge that hurt the player
@export var jarona_min_speed: float = 300.0
@export var jarona_max_speed: float = 1600.0
@export var jarona_max_lunge_time: float = 2.0 # safety: a lunge ends after this long even without a hit
@export var jarona_recoil_distance: float = 140.0
@export var jarona_recoil_time: float = 0.3
@export var home_return_time: float = 0.4 # time to fly back to the idle point between lunges
@export var jarona_windup_anim: StringName = &"jaronaWindup"
@export var jarona_lunge_anim: StringName = &"Jarona"
@export var jarona_deflected_anim: StringName = &"Deflected"
@export var jarona_voice_lines: Array[AudioStream] = [] # random clip on every lunge
@export_subgroup("Cancel")
@export_range(0.0, 1.0, 0.05) var jarona_cancel_chance: float = 0.25 # chance, per lunge, that he cancels it
@export var jarona_cancel_min_time: float = 0.1 # he cancels this long after the lunge starts (random between min and max)...
@export var jarona_cancel_max_time: float = 0.8 # ...unless the lunge already ended (hit, parried) by then
@export var jarona_cancel_voice_lines: Array[AudioStream] = [] # one is played when he cancels
@export var jarona_cancel_anim: StringName = &"" # the fake-out animation: the name of an animation on his AnimationPlayer (empty = keep the lunge one)
@export var jarona_cancel_anim_time: float = 0.4 # how long the fake-out plays before the next attack starts (only used when an animation is set; 0 = use its full length)
@export var jarona_cancel_return_time: float = 0.25 # how fast he snaps back to the idle point
@export var jarona_cancel_follow_ups: Array[StringName] = [] # attacks he may force out afterwards. Empty = any other attack in the list

@export_group("Rewards (blue things)")
@export var break_rings: int = 1
@export var break_meter: int = 5
@export var break_sound: AudioStream
@export var break_sound_volume_db: float = 0.0

var state: State = State.INACTIVE
var health: int
var active_player: CharacterBody2D

var _fight_requested := false
var _trail_timer := 0.0
var _sync: Node = null
var _start_position := Vector2.ZERO
var _trail_hue := 0.0
var _catch_up_tween: Tween
const FloweryRun := preload("res://Scenes/Boss/flowery/flowery_run.gd")
var _background: CanvasLayer
var _video: VideoStreamPlayer # stays paused as the background; "_video.paused = false" resumes it

# Add the names of your attack functions here, e.g. [&"attack_example"]
var attacks: Array[StringName] = [&"attack_bounce_sprites", &"attack_Jarona"]

var _rng := RandomNumberGenerator.new() # attack randomness, seeded by the host online
var _attack_token: int = 0
var _last_attack: StringName = &""
var _last_voice_line: AudioStream
var _active_tween: Tween
var _lunging := false
var _lunge_dir := Vector2.ZERO
var _lunge_speed := 0.0
var _lunge_time_left := 0.0
var _lunge_elapsed := 0.0
var _lunge_hit_player := false
var _deflected := false
var _cancel_at := -1.0 # seconds into the lunge when he cancels it (-1 = this lunge isn't cancelled)
var _jarona_cancelled := false
var _lunge_id := 0
var _target_id := 0 # online: the player he is going after (chosen by the host)
var _net_anim: StringName = &""
var _net_anim_count := 0
var _net_seen_anim := -1
var _net_pos := Vector2.ZERO
var _net_has_pos := false
var _net_lunge_attack := false # (client) copying the host's lunge attack
var _net_saw_attack := false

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
	_rng.randomize()
	max_health = Test.boss_health(max_health)
	health = max_health
	timer.one_shot = true
	for s in hit_sfx:
		s.bus = sfx_bus
	_trim_sfx_setup.call_deferred()
	if not timer.timeout.is_connected(_on_timer_timeout):
		timer.timeout.connect(_on_timer_timeout)
	if not hit_box.area_entered.is_connected(_on_hit_box_area_entered):
		hit_box.area_entered.connect(_on_hit_box_area_entered)
	attack_box.monitoring = false
	if not attack_box.area_entered.is_connected(_on_attack_box_area_entered):
		attack_box.area_entered.connect(_on_attack_box_area_entered)
	if not attack_box.body_entered.is_connected(_on_attack_box_body_entered):
		attack_box.body_entered.connect(_on_attack_box_body_entered)
	_setup_camera()
	_setup_background()
	FloweryRun.floor_speed(get_parent(), run_speed)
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
	await (Engine.get_main_loop() as SceneTree).physics_frame
	_resync_player()
	while active_player == null:
		await (Engine.get_main_loop() as SceneTree).process_frame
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
		await (Engine.get_main_loop() as SceneTree).process_frame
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
	if _is_client() and _net_has_pos and state != State.DYING and state != State.INTRO and state != State.INACTIVE:
		sprite.global_position = sprite.global_position.lerp(_net_pos, minf(delta * 20.0, 1.0))
	_resync_player()
	_update_trail(delta)


func _physics_process(delta: float) -> void:
	if state != State.IDLE and state != State.ATTACKING:
		FloweryRun.stop(get_tree())
		return
	_home_in(delta)
	FloweryRun.run(_my_players() if _online() else BossTargets.ours(get_tree()), run_speed, delta)


func _resync_player() -> void:
	if _online():
		# Host: the chosen target. Clients: our own player (for the hurt checks)
		var node: Node2D = _sync.net._local_player() if _is_client() else _aim_node_or_local()
		active_player = node as CharacterBody2D
		return
	var p := BossTargets.pick(self)
	if p:
		active_player = p as CharacterBody2D


func _home() -> Vector2:
	return idle_point.global_position if idle_point else _start_position


func _enter_idle() -> void:
	if state == State.DYING:
		return
	_log("idle")
	state = State.IDLE
	_play_anim(&"Floweridle")
	timer.start(idle_time)
	if catch_up and not _is_client():
		var t := timer.wait_time + catch_up_extra_time
		_catch_up_tween = FloweryRun.catch_up(self, sprite, _home(), active_player, t, catch_up_gap, catch_up_drop,
				hit_box.get_node_or_null("CollisionShape2D"), catch_up_hitbox)
		if _catch_up_tween:
			timer.start(t)


func _on_timer_timeout() -> void:
	if state == State.IDLE:
		_pick_next_attack()


func _pick_next_attack() -> void:
	if _is_client():
		return # the host chooses, the others follow (see net_event)
	timer.stop()
	var pool: Array = attacks.duplicate()
	if pool.is_empty():
		_enter_idle()
		return
	if pool.size() > 1:
		pool.erase(_last_attack)
	_run_attack(pool.pick_random())


# Online, the host sends the attack and its seed, so every machine spawns the same thing
func _run_attack(attack: StringName) -> void:
	_last_attack = attack
	if _online():
		var attack_seed := randi()
		_rng.seed = attack_seed
		_sync.send_boss_event(self, {"n": String(attack), "s": attack_seed})
	call(attack)


func _begin_attack() -> int:
	_log("attack starts: %s" % _last_attack)
	timer.stop()
	_stop_catch_up()
	state = State.ATTACKING
	_attack_token += 1
	return _attack_token


func _stop_catch_up() -> void:
	if _catch_up_tween and _catch_up_tween.is_valid():
		_catch_up_tween.kill()
	var shape := hit_box.get_node_or_null("CollisionShape2D") as Node2D
	if shape:
		shape.scale = Vector2.ONE


func _stale(token: int) -> bool:
	return token != _attack_token or state != State.ATTACKING


func _end_attack(token: int) -> void:
	if _stale(token):
		return
	_enter_idle()


# ---------------- ATTACKS ----------------
# Each attack is a function named attack_..., listed in "attacks" above.
# Start with _begin_attack(), check _stale(token) after every "await", finish with _end_attack(token).
# Use _rng (not randf()) for anything random, so the online players see the same attack.


# Attack 1: bouncing sprites from the right
func attack_bounce_sprites() -> void:
	var token := _begin_attack()
	if bounce_windup_anim != &"":
		_play_anim(bounce_windup_anim)
	if bounce_windup_time > 0.0:
		await get_tree().create_timer(bounce_windup_time).timeout
		if _stale(token):
			return
	var spawned: Array[BounceBall] = []
	var total := maxi(bounce_count, 1)
	for i in total:
		spawned.append(_spawn_bounce_ball())
		if i < total - 1:
			var gap := maxf(bounce_spawn_interval + _rng.randf_range(-bounce_spawn_jitter, bounce_spawn_jitter), 0.0)
			if gap > 0.0:
				await (Engine.get_main_loop() as SceneTree).create_timer(gap).timeout
				if _stale(token):
					return
	if bounce_recover_anim != &"":
		await _play_and_wait(bounce_recover_anim)
		if _stale(token):
			return
	_play_anim(&"Floweridle")
	if bounce_wait_for_clear:
		var waited := 0.0
		while waited < 15.0 and spawned.any(func(b): return is_instance_valid(b)):
			await (Engine.get_main_loop() as SceneTree).process_frame
			if _stale(token):
				return
			waited += get_process_delta_time()
	if bounce_end_delay > 0.0:
		await (Engine.get_main_loop() as SceneTree).create_timer(bounce_end_delay).timeout
	_end_attack(token)


# ---------------- ONLINE: TARGET ----------------
func _is_client() -> bool:
	return _online() and not _sync.net.is_host


func _is_down(id: int) -> bool:
	return _sync.net._down.has(id) or _sync.net._exe_caught.has(id)


# A player's character on this screen (ours, or their puppet)
func _player_node(id: int) -> Node2D:
	if id == _sync.net.my_id:
		return _sync.net._local_player()
	var pp = _sync.net._puppets.get(id)
	if pp and is_instance_valid(pp.node):
		return pp.node
	return null


# (Host) go after whoever alive is closest right now
func _choose_target() -> void:
	if not _online() or _is_client():
		return
	var best := INF
	for key in _sync.net.peers:
		var id := int(key)
		var node := _player_node(id)
		if _is_down(id) or node == null:
			continue
		var d := sprite.global_position.distance_squared_to(node.global_position)
		if d < best:
			best = d
			_target_id = id


func _aim_node_or_local() -> Node2D:
	var node := _player_node(_target_id)
	return node if node else _sync.net._local_player()


# Attack 2: Jarona, homing lunges. Each lunge may be cancelled (see "Cancel" above):
# he says a line, snaps back and a different attack starts right away.
func attack_Jarona() -> void:
	var t := _begin_attack()
	var speed := jarona_start_speed
	var telegraph := 0.5

	for i in jarona_count:
		_choose_target()
		_resync_player()
		if active_player == null:
			break
		_play_anim(jarona_windup_anim)
		await get_tree().create_timer(telegraph).timeout
		if _stale(t):
			return

		_choose_target()
		_resync_player()
		if active_player == null:
			break

		# Drawn before the lunge starts, so every machine agrees on it
		var cancel := _rng.randf() < jarona_cancel_chance
		var cancel_time := _rng.randf_range(minf(jarona_cancel_min_time, jarona_cancel_max_time), maxf(jarona_cancel_min_time, jarona_cancel_max_time))

		_lunge_dir = (active_player.global_position - sprite.global_position).normalized()
		_lunge_speed = speed
		_lunge_time_left = jarona_max_lunge_time
		_lunge_elapsed = 0.0
		_cancel_at = cancel_time if cancel else -1.0
		_lunge_hit_player = false
		_deflected = false
		_jarona_cancelled = false
		_lunging = true
		_lunge_id += 1 # the other players start the same lunge when they see this change
		attack_box.set_deferred("monitoring", true)

		_play_voice(jarona_voice_lines)
		_play_anim(jarona_lunge_anim)
		await lunge_done

		attack_box.set_deferred("monitoring", false)
		_cancel_at = -1.0
		if _stale(t):
			return

		if _jarona_cancelled:
			_cancel_into_other_attack(t)
			return

		if _deflected:
			await _recoil()
			if _stale(t):
				return

		await _return_home()
		if _stale(t):
			return

		# Player got hurt: ease off. Parried or timed out: speed up.
		if _lunge_hit_player:
			speed = maxf(speed - jarona_speed_decrease, jarona_min_speed)
			telegraph = minf(telegraph + 0.08, 0.5)
		else:
			speed = minf(speed + jarona_speed_increase, jarona_max_speed)
			telegraph = maxf(telegraph - 0.08, 0.15)

		await (Engine.get_main_loop() as SceneTree).create_timer(0.15).timeout
		if _stale(t):
			return

	await _play_and_wait(&"Idle")
	if _stale(t):
		return
	_end_attack(t)


# He cancelled mid-lunge: voice line, snap back to the idle point, and start a different attack straight away
func _cancel_into_other_attack(t: int) -> void:
	_log("lunge cancelled")
	_play_voice(jarona_cancel_voice_lines)
	if _online():
		_sync.send_boss_event(self, {"cx": true}) # the others drop their copy of the lunge and play the cancel line
	_active_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(sprite, "global_position", _home(), jarona_cancel_return_time)

	# The fake-out animation gets to play before the next attack takes over his animations
	if jarona_cancel_anim != &"":
		_play_anim(jarona_cancel_anim)
		var hold := jarona_cancel_anim_time
		if hold <= 0.0 and anim.has_animation(jarona_cancel_anim):
			hold = anim.get_animation(jarona_cancel_anim).length
		if hold > 0.0:
			await get_tree().create_timer(hold).timeout
			if _stale(t):
				return
		# Leave the fake-out pose now, even if the next attack's own animations are missing in this scene
		_play_anim(&"Floweridle")

	var pool: Array = []
	for a in (jarona_cancel_follow_ups if not jarona_cancel_follow_ups.is_empty() else attacks):
		if a != &"attack_Jarona" and has_method(a):
			pool.append(a)
	if pool.is_empty():
		_log("cancel: no other attack to start")
		_enter_idle() # nothing else to throw out
		return
	var next: StringName = pool[_rng.randi() % pool.size()]
	_last_attack = next
	if _online():
		var attack_seed := randi()
		_rng.seed = attack_seed
		_sync.send_boss_event(self, {"n": String(next), "s": attack_seed})
	call(next) # its _begin_attack takes over from here


# Steers toward the player every physics frame while a lunge is active.
func _home_in(delta: float) -> void:
	if not _lunging:
		return
	if active_player == null or not is_instance_valid(active_player):
		_end_lunge()
		return

	var to_player := active_player.global_position - sprite.global_position
	var step := _lunge_speed * delta
	if to_player.length() <= step:
		sprite.global_position = active_player.global_position
	else:
		_lunge_dir = to_player.normalized() # also keeps the recoil direction correct
		sprite.global_position += _lunge_dir * step

	_lunge_elapsed += delta
	if _cancel_at >= 0.0 and _lunge_elapsed >= _cancel_at:
		_jarona_cancelled = true
		_end_lunge()
		return
	_lunge_time_left -= delta
	if _lunge_time_left <= 0.0:
		_end_lunge()


func _end_lunge() -> void:
	if _lunging:
		_lunging = false
		lunge_done.emit.call_deferred()


func _deflect() -> void:
	_deflected = true
	_cancel_at = -1.0
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_end_lunge()


func _recoil() -> void:
	_play_anim(jarona_deflected_anim)
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(sprite, "global_position", sprite.global_position - _lunge_dir * jarona_recoil_distance, jarona_recoil_time)
	await tween.finished
	await (Engine.get_main_loop() as SceneTree).create_timer(0.25).timeout


func _return_home() -> void:
	_active_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(sprite, "global_position", _home(), home_return_time)
	await _active_tween.finished


func _play_voice(lines: Array[AudioStream]) -> void:
	if lines.is_empty():
		return
	var choices := lines.duplicate()
	if choices.size() > 1:
		choices.erase(_last_voice_line)
	_last_voice_line = choices.pick_random()
	voice_player.stream = _last_voice_line
	voice_player.play()


func _on_attack_box_area_entered(area: Area2D) -> void:
	if state != State.ATTACKING or _lunge_hit_player:
		return
	if area.is_in_group("Player"):
		_lunge_hit_player = true
		_hurt_player(area)
		_net_lunge_hit()
		_end_lunge()


func _on_attack_box_body_entered(body: Node2D) -> void:
	if state != State.ATTACKING or _lunge_hit_player or body != active_player:
		return
	_lunge_hit_player = true
	_hurt_player(body)
	_net_lunge_hit()
	_end_lunge()


func _net_lunge_hit() -> void:
	if _is_client():
		_sync.send_boss_message(self, {"k": "hit", "l": _lunge_id})


# One bouncing sprite: moves and bounces by itself, frees itself once it is off screen on the left
class BounceBall extends Node2D:
	var velocity := Vector2.ZERO
	var gravity := 1400.0
	var restitution := 1.0
	var radius := 36.0
	var floor_y := 700.0 # global
	var ceiling_y := 70.0 # global
	var left_limit := 0.0 # global x where it is removed
	var spin := 0.0
	var visual: Node2D
	var hit := false # has hurt the player (at most once)
	var broken := false

	func _physics_process(delta: float) -> void:
		velocity.y += gravity * delta
		global_position += velocity * delta
		if global_position.y + radius > floor_y:
			global_position.y = floor_y - radius
			velocity.y = -absf(velocity.y) * restitution
		elif global_position.y - radius < ceiling_y:
			global_position.y = ceiling_y + radius
			velocity.y = absf(velocity.y)
		if visual:
			visual.rotation += spin * delta
		if global_position.x < left_limit:
			queue_free()


func _bounce_host() -> Node:
	var n: Node = null
	if not bounce_space_node.is_empty():
		n = get_node_or_null(bounce_space_node)
	if n == null:
		n = get_parent()
	return n


func _host_y(host: Node, y: float) -> float:
	var h := host as Node2D
	return h.to_global(Vector2(0.0, y)).y if h else y


func _screen_rect() -> Rect2:
	return get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()


func _spawn_bounce_ball() -> BounceBall:
	var host := _bounce_host()
	var view := _screen_rect()
	var r := maxf(bounce_radius, 1.0)
	var floor_g := _host_y(host, bounce_floor_y)
	var ceil_g := minf(_host_y(host, bounce_ceiling_y), floor_g - r * 2.0)

	# Every random number is drawn in the same order on every machine
	var blue := _rng.randf() < bounce_blue_chance
	var tex_index := _rng.randi()
	var start_y := _rng.randf_range(ceil_g + r, floor_g - r)
	var vx := -_rng.randf_range(minf(bounce_speed_min, bounce_speed_max), maxf(bounce_speed_min, bounce_speed_max))
	var vy := _rng.randf_range(-bounce_vertical_speed_max, bounce_vertical_speed_max)
	var spin := _rng.randf_range(-bounce_spin_max, bounce_spin_max)
	var overlay_hue := _rng.randf()

	var ball := BounceBall.new()
	ball.add_to_group("jarona_hitbox") # so _die() clears it, and the online sync leaves it alone
	host.add_child(ball)
	ball.global_position = Vector2(view.end.x + r + 20.0, start_y)
	ball.velocity = Vector2(vx, vy)
	ball.gravity = bounce_gravity
	ball.restitution = bounce_restitution
	ball.radius = r
	ball.floor_y = floor_g
	ball.ceiling_y = ceil_g
	ball.left_limit = view.position.x - r - 60.0
	ball.spin = spin

	# Look
	var visual := Node2D.new()
	ball.add_child(visual)
	ball.visual = visual
	var hr := r * bounce_hitbox_scale # radius of the real hitbox

	# Optional opaque circle showing the hitbox, behind the sprite: blue if the sprite is blue,
	# otherwise a random colour that is not blue or purple
	if bounce_show_hitbox:
		var col: Color
		if blue:
			col = bounce_blue_tint
		else:
			var hue := overlay_hue * 0.60 # hues 0.45 - 0.85 (cyan, blue, purple, magenta) are skipped
			if hue >= 0.45:
				hue += 0.40
			col = Color.from_hsv(hue, 0.9, 1.0)
		col.a = 1.0
		var ring := Polygon2D.new()
		var ring_pts := PackedVector2Array()
		for k in 32:
			ring_pts.append(Vector2(cos(TAU * k / 32.0), sin(TAU * k / 32.0)) * hr)
		ring.polygon = ring_pts
		ring.color = col
		visual.add_child(ring)

	if not bounce_sprites.is_empty() and bounce_sprites[tex_index % bounce_sprites.size()] != null:
		var tex: Texture2D = bounce_sprites[tex_index % bounce_sprites.size()]
		var sp := Sprite2D.new()
		sp.texture = tex
		var fit := (r * 2.0) / maxf(float(maxi(tex.get_width(), tex.get_height())), 1.0) if bounce_fit_sprite else 1.0
		sp.scale = Vector2.ONE * fit * bounce_sprite_scale
		if blue:
			sp.modulate = bounce_blue_tint
		visual.add_child(sp)
	elif not bounce_show_hitbox:
		# No textures set: a plain circle (red = hurts, blue = breakable)
		var poly := Polygon2D.new()
		var pts := PackedVector2Array()
		for k in 24:
			pts.append(Vector2(cos(TAU * k / 24.0), sin(TAU * k / 24.0)) * hr)
		poly.polygon = pts
		poly.color = Color(bounce_blue_tint, 1.0) if blue else Color(1.0, 0.3, 0.4, 1.0)
		visual.add_child(poly)

	# Circle hitbox: hurts the player; the blue ones also detect the player's attacks
	var area := Area2D.new()
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = hr
	shape.shape = circle
	area.add_child(shape)
	area.collision_layer = attack_box.collision_layer
	area.collision_mask = attack_box.collision_mask
	if blue:
		area.collision_mask |= hit_box.collision_mask
	area.area_entered.connect(_on_bounce_area_entered.bind(ball, blue))
	area.body_entered.connect(_on_bounce_body_entered.bind(ball, blue))
	ball.add_child(area)
	return ball


func _on_bounce_area_entered(area: Area2D, ball: BounceBall, blue: bool) -> void:
	if not is_instance_valid(ball) or ball.broken:
		return
	# Stomping or attacking a blue one breaks it
	if blue and area.is_in_group("Playerattack"):
		_break_bounce_ball(ball)
		if area.is_in_group("Player"):
			var p = area.get_parent()
			if "can_stomp" in p:
				p.can_stomp = true
			if "bounce" in p:
				p.bounce = 0
		return
	if ball.hit or not area.is_in_group("Player"):
		return
	ball.hit = true
	_hurt_player(area)


func _on_bounce_body_entered(body: Node2D, ball: BounceBall, blue: bool) -> void:
	if not is_instance_valid(ball) or ball.hit or not _my_players().has(body):
		return
	if blue:
		# Give a stomp one physics frame to break it before the body counts as a hit
		await get_tree().physics_frame
		if not is_instance_valid(ball) or ball.broken or ball.hit:
			return
	ball.hit = true
	_hurt_player(body)


func _break_bounce_ball(ball: BounceBall) -> void:
	if ball.broken:
		return
	ball.broken = true
	_grant_break_reward()
	_spawn_break_particles(ball.global_position, Vector2.ONE * ball.radius * 2.0)
	ball.queue_free()


func _grant_break_reward() -> void:
	Test.rings += break_rings
	Test.meter += break_meter
	if break_sound:
		var snd := AudioStreamPlayer.new()
		snd.stream = break_sound
		snd.volume_db = break_sound_volume_db
		snd.bus = sfx_bus
		add_child(snd)
		snd.finished.connect(snd.queue_free)
		snd.play()


# Small burst where a blue one was; lives in the arena because the ball is freed right away
func _spawn_break_particles(pos: Vector2, size: Vector2) -> void:
	var p := CPUParticles2D.new()
	_bounce_host().add_child(p)
	p.global_position = pos
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 18
	p.lifetime = 0.45
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = size * 0.5
	p.direction = Vector2.ZERO
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 120.0
	p.initial_velocity_max = 260.0
	p.damping_min = 150.0
	p.damping_max = 250.0
	p.scale_amount_min = 3.0
	p.scale_amount_max = 6.0
	p.color = bounce_blue_tint
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = grad
	p.finished.connect(p.queue_free)
	p.emitting = true


# Finds whoever can be hurt: the node itself, or its nearest parent that has hurt()
func _hurt_player(node: Node) -> bool:
	var n := node
	while n != null and n != get_tree().root:
		if n.has_method("hurt"):
			n.hurt()
			return true
		n = n.get_parent()
	return false


func _clear_hitboxes() -> void:
	for hb in get_tree().get_nodes_in_group("jarona_hitbox"):
		hb.queue_free()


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
	await (Engine.get_main_loop() as SceneTree).create_timer(length).timeout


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
		return
	if _lunging:
		_deflect()


func _flash() -> void:
	var mat := sprite.material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("flash_amount", 1.0)
	await get_tree().create_timer(0.1).timeout
	mat.set_shader_parameter("flash_amount", 0.0)


func _log(text: String) -> void:
	if debug_log_animations:
		print("[Flowery P2 %.2f] %s" % [Time.get_ticks_msec() / 1000.0, text])


func _play_anim(anim_name: StringName) -> void:
	_log("anim %s" % anim_name)
	_net_anim = anim_name
	_net_anim_count += 1
	if anim.has_animation(anim_name):
		anim.play(anim_name)
	else:
		push_warning("Flowery P2: missing animation '%s'" % anim_name)


# Waits for the animation's length with a timer, so a missing or looping animation can never freeze the fight
func _play_and_wait(anim_name: StringName) -> void:
	if not anim.has_animation(anim_name):
		push_warning("Flowery P2: missing animation '%s'" % anim_name)
		return
	_log("anim %s (waiting %.2fs)" % [anim_name, anim.get_animation(anim_name).length])
	_net_anim = anim_name
	_net_anim_count += 1
	anim.play(anim_name)
	await get_tree().create_timer(anim.current_animation_length).timeout


## The end: the last hit sends him flying off into the distance, then a cut to white
@export var fly_away_time := 2.4
@export var fly_away_offset := Vector2(1700, -1100)   # away from whoever hit him (flipped if they're on his right)
@export var white_hold := 0.6                          # how long the screen stays white before the fight's over

func _die() -> void:
	state = State.DYING
	_stop_catch_up()
	FloweryRun.stop(get_tree())
	_attack_token += 1
	_lunging = false
	attack_box.set_deferred("monitoring", false)
	_clear_hitboxes()
	GlobalCanvasLayer.tricks += 10
	if lyrics:
		lyrics.stop(0.8)
	timer.stop()
	voice_player.stop()
	_play_anim(&"death")
	# A moment of slow motion on the hit
	Engine.time_scale = 0.25
	await get_tree().create_timer(0.35, true, false, true).timeout
	Engine.time_scale = 1.0
	# Off he flies, away from the players, spinning and getting smaller
	var dir := 1.0
	if active_player and is_instance_valid(active_player) and active_player.global_position.x > sprite.global_position.x:
		dir = -1.0
	var off := Vector2(fly_away_offset.x * dir, fly_away_offset.y)
	var fly := create_tween().set_parallel(true)
	fly.tween_property(sprite, "global_position", sprite.global_position + off, fly_away_time) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fly.tween_property(sprite, "rotation", sprite.rotation + TAU * 3.0 * dir, fly_away_time)
	fly.tween_property(sprite, "scale", sprite.scale * 0.15, fly_away_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await fly.finished
	# Cut to white, and the fight's over
	var layer := CanvasLayer.new()
	layer.layer = 110
	var white := ColorRect.new()
	white.color = Color.WHITE
	white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(white)
	white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(Engine.get_main_loop() as SceneTree).root.add_child(layer)   # outlives him and the arena
	sprite.visible = false
	await (Engine.get_main_loop() as SceneTree).create_timer(white_hold, true, false, true).timeout
	defeated.emit()
	end.emit()
	var fade := white.create_tween()
	fade.tween_interval(0.3)
	fade.tween_property(white, "color:a", 0.0, 0.8)
	fade.tween_callback(layer.queue_free)
	queue_free()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	FloweryRun.stop(get_tree())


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
	return {"x": sprite.global_position.x, "y": sprite.global_position.y, "an": String(_net_anim),
		"n": _net_anim_count, "l": _lunging, "k": _lunge_id, "at": state == State.ATTACKING, "tg": _target_id}


# (Client) show him exactly where the host has him
func net_apply_state(d: Dictionary) -> void:
	if d.is_empty() or state == State.INACTIVE or state == State.INTRO or state == State.DYING:
		return
	_net_pos = Vector2(float(d.x), float(d.y))
	_net_has_pos = true
	_target_id = int(d.tg)
	if int(d.n) != _net_seen_anim:
		_net_seen_anim = int(d.n)
		if anim.has_animation(StringName(str(d.an))):
			anim.play(StringName(str(d.an)))
	if not _net_lunge_attack:
		return
	if int(d.k) != _lunge_id:
		_lunge_id = int(d.k)
		_lunge_hit_player = false
		_play_voice(jarona_voice_lines)
	attack_box.set_deferred("monitoring", bool(d.l))
	if bool(d.at):
		_net_saw_attack = true
	elif _net_saw_attack:
		_net_lunge_attack = false
		_enter_idle()

# (Client) the host started an attack: same attack, same seed
func net_event(m: Dictionary) -> void:
	if m.get("cx", false):
		# The host cancelled his lunge: stop copying it, play the line (the animation follows the host)
		if state == State.ATTACKING and _net_lunge_attack:
			_net_lunge_attack = false
			attack_box.set_deferred("monitoring", false)
			_play_voice(jarona_cancel_voice_lines)
		return
	var attack := StringName(str(m.get("n", "")))
	if state == State.INACTIVE or state == State.INTRO or state == State.DYING:
		return
	if not String(attack).begins_with("attack_") or not has_method(attack):
		return
	timer.stop()
	_end_lunge()
	attack_box.set_deferred("monitoring", false)
	_rng.seed = int(m.get("s", 0))
	_last_attack = attack
	_net_lunge_attack = attack == &"attack_Jarona"
	_net_saw_attack = false
	if _net_lunge_attack:
		_begin_attack() # movement, animation and hurt box come from the host
	else:
		call(attack)


# (Host) a client was hit by the lunge
func net_message(m: Dictionary) -> void:
	if not _online():
		return
	if str(m.get("k", "")) == "hit":
		if not _is_client() and int(m.get("l", -1)) == _lunge_id and _lunging:
			_lunge_hit_player = true
			_end_lunge()

func net_set_health(value: int) -> void:
	health = value
	_emit_health()
	if health <= 0 and state != State.DYING:
		_die()


# Flowery's sound effects sit this much under everything else (they were drowning out the song)
func _trim_sfx_setup() -> void:
	for n in find_children("*", "", true, false):
		_trim_sfx(n)
	get_tree().node_added.connect(func(n: Node):
		if is_ancestor_of(n):
			_trim_sfx.call_deferred(n))


func _trim_sfx(n: Node) -> void:
	if not is_instance_valid(n) or n.has_meta("sfx_trimmed"):
		return
	if (n is AudioStreamPlayer or n is AudioStreamPlayer2D) and n.bus == sfx_bus:
		n.set_meta("sfx_trimmed", true)
		n.volume_db += sfx_trim_db
