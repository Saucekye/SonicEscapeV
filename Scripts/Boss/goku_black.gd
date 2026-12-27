extends Node2D

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var sprite: Sprite2D = $Sprite2D
@onready var defeat_flash_screen: ColorRect = $DefeatFlashScreen
@onready var flash_animation_player: AnimationPlayer = $DefeatFlashScreen/FlashAnimationPlayer
@onready var music: AudioStreamPlayer = $Music
@onready var action_timer: Timer = $ActionTimer
@onready var attack_spawn_marker: Marker2D = $AttackSpawnMarker

@export var positions : Array[Marker2D]
@export var attack1_projectile : PackedScene = preload("uid://pkgu0rai06d7")

# --- Projectile lifetime scaling ---
# At full health, projectiles live for base_projectile_lifetime seconds.
# At 0 health, projectiles live for max_projectile_lifetime seconds.
@export var base_projectile_lifetime : float = 3.0
@export var max_projectile_lifetime : float = 6.0

enum BossState {INTRO, IDLE, ATTACK_FOLLLOW, ATTACK_BARRAGE, DEAD, KICK}

var state = BossState.INTRO
var max_health: int 
var health: int

var active_player: Node2D
var start = false

var prev_choice : int = 0
var new_pos : Vector2
var current_pos_idx : int = 0

var sprite_mat : ShaderMaterial

var velocity = Vector2.ZERO
var gravity = 900
var dying = false

# --- Attack1 cooldown tracking ---
var attack1_uses : int = 0
var attack1_locked : bool = false
var is_attacking : bool = false

# --- Move-lock tracking ---
# If the boss moves twice in a row, it must land an attack1 before it's
# allowed to move again. If attack1 is itself on cooldown when the lock
# kicks in, the boss instead has to sit idle for move_idle_duration seconds
# before the move lock clears.
var move_uses : int = 0
var move_locked : bool = false
@export var move_idle_duration : float = 1.5
var default_action_timer_wait : float = 0.0

# --- Movement re-entry guard ---
# Prevents move_behavior() from being triggered again (e.g. by the action
# timer firing mid-animation) before the current move has actually resolved
# via move_end_behavior(). Without this, current_pos_idx / new_pos can be
# overwritten mid-flight, causing the boss to appear to "teleport" oddly
# or skip its intended destination.
var is_moving : bool = false

# --- Idle float ---
var sprite_base_position : Vector2
var idle_float_time : float = 0.0
@export var idle_float_amplitude : float = 45.0
@export var idle_float_speed : float = 1.5

# --- Flying kick ---
# Sometimes a teleport goes off screen instead: he flies back in with a kick right across the screen,
# out the other side, then teleports back in to idle
@export var kick_texture : Texture2D = preload("res://Sprites/Boss/Goku Black & Caine/goku_black_kick.png")
@export_range(0.0, 1.0) var kick_chance : float = 0.35   ## chance a teleport turns into the kick
@export var kick_windup : float = 0.55       ## off screen this long before he comes in
@export var kick_time : float = 0.95          ## seconds to cross the screen (0.6 was too fast)
@export var kick_track : float = 175.0       ## he steers up/down toward you this fast as he comes (px a second)
@export_range(0.0, 1.0) var kick_back_chance : float = 0.5   ## chance he turns round and kicks back across
@export var kick_back_pause : float = 0.25   ## off screen this long before the kick back
@export var kick_height : float = -30.0      ## up / down from the player he aims at
@export var kick_frame_time : float = 0.06   ## the two kick frames swap this fast
@export var kick_margin : float = 260.0      ## how far past the screen edge he starts and ends
var kick_sprite : Sprite2D
var kick_hit : Area2D
var _kick_next := false
var _kick_tween : Tween
var _kick_frame_t := 0.0

signal end
signal update_health_bar(boss_health : int, boss_max_health : int)	## Signal to emit to the boss hp bar UI element
signal boss_defeated

# READY

func _ready():
	sprite_mat = sprite.material
	defeat_flash_screen.visible = false
	global_position = positions[0].global_position
	current_pos_idx = 0
	sprite_base_position = sprite.position
	default_action_timer_wait = action_timer.wait_time
	max_health = Test.boss_health(min(75, max(10, Test.boss_floor() * 2)))
	health = max_health
	_make_kick()

func _on_caine_start_goku_black() -> void:
	music.play()
	state = BossState.INTRO
	animation_player.play("intro")
	await animation_player.animation_finished
	state = BossState.IDLE
	animation_player.play("idle")
	GlobalSignals.disable_boss_ui.emit(false)
	
# PROCESS

func _process(delta):

	if state == BossState.DEAD:
		animation_player.stop()
		Engine.time_scale = 0.25

		velocity.y += gravity * delta
		sprite.global_position += velocity * delta
		sprite.rotation += 12 * delta

		await get_tree().create_timer(0.35, true).timeout
		Engine.time_scale = 1.0

		if sprite.global_position.y > 1500:
			emit_signal("end")
			queue_free()
		return

	if state == BossState.INTRO:
		return

	if state == BossState.KICK:
		_kick_frame_t += delta
		if _kick_frame_t >= kick_frame_time:
			_kick_frame_t = 0.0
			kick_sprite.frame = 1 - kick_sprite.frame
		return

	if _get_current_player():
		face_player()

	if state == BossState.IDLE:
		idle_float_time += delta
		sprite.position.x = sprite_base_position.x + sin(idle_float_time * idle_float_speed) * idle_float_amplitude
	else:
		sprite.position.x = sprite_base_position.x

	if health <= 0 and not dying:
		start_death()

func _get_current_player() -> Node2D:
	# With more than one player it takes turns going after each
	active_player = BossTargets.pick(self)
	return active_player
	
# DO ATTACK

# Wrapper function for when timer ends
func _on_action_timer_timeout() -> void:
	if is_attacking or is_moving:
		return
	_attack_choice()

func _attack_choice():
	if is_attacking or is_moving:
		return

	var choices = {"stay" : 0, "move" : 1, "attack_follow" : 2, "attack_barrage" : 3}
	var choice : int = int(randf_range(0, choices.size()))
	
	if prev_choice == choices.stay and choice == prev_choice:
		choice = choices.move
	if prev_choice == choices.move and choice == prev_choice:
		choice = choices.attack_barrage

	# If attack1 has been used twice in a row, lock it out and force a move instead
	if attack1_locked and (choice == choices.attack_follow or choice == choices.attack_barrage):
		choice = choices.move

	# If the boss has moved twice in a row, it must land an attack1 next.
	# If attack1 is itself cooling down, force an idle period instead.
	if move_locked and choice == choices.move:
		choice = choices.attack_follow if not attack1_locked else choices.stay

	prev_choice = choice
	
	if choice == choices.stay:
		if move_locked:
			_force_idle_period()
		return
	elif choice == choices.move:
		move_uses += 1
		if move_uses >= 2 and not move_locked:
			move_locked = true
		move_behavior()
	elif choice == choices.attack_follow:
		move_uses = 0
		move_locked = false
		_play_attack1()
	else:
		move_uses = 0
		move_locked = false
		return

func _force_idle_period() -> void:
	# Hold the boss idle for move_idle_duration seconds, then clear the move lock
	action_timer.stop()
	action_timer.wait_time = move_idle_duration
	action_timer.start()
	await action_timer.timeout
	move_uses = 0
	move_locked = false
	action_timer.wait_time = default_action_timer_wait

func _play_attack1() -> void:
	is_attacking = true
#	attack1_uses += 1
	animation_player.play("attack1")

#	if attack1_uses >= 2 and not attack1_locked:
#		attack1_locked = true
#		_start_attack1_cooldown()

func _start_attack1_cooldown() -> void:
	await get_tree().create_timer(2.0, true).timeout
	attack1_uses = 0
	attack1_locked = false

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == "attack1":
		attack_behavior()
		animation_player.play("attack1end")
	if anim_name == "attack2":
		animation_player.play("attack2_2")
	if anim_name == "attack2":
		animation_player.play("attack1end")
	elif anim_name == "attack1end":
		is_attacking = false
		move_behavior()
	elif anim_name == "move":
		# Set position after move animation is completed
		if _kick_next and state != BossState.DEAD:
			_kick_next = false
			_flying_kick()
		else:
			move_end_behavior()
	elif anim_name == "move_end":
		animation_player.play("idle")
	elif anim_name == "intro":
		action_timer.start()

# MOVE

func move_behavior():
	# Guard against re-entry: if we're already mid-move, don't let a second
	# call (e.g. from the action timer, or from attack1end -> move_behavior)
	# stomp on the in-flight new_pos/current_pos_idx before move_end_behavior()
	# has had a chance to apply them.
	if is_moving:
		return
	is_moving = true

	animation_player.play("move")
	_kick_next = randf() < kick_chance and _get_current_player() != null
	# Get new position (never the same marker we're currently at) and set it after the animation is finished
	if positions.size() <= 1:
		new_pos = positions[0].global_position
		return

	var new_pos_idx : int = current_pos_idx
	while new_pos_idx == current_pos_idx:
		new_pos_idx = int(randf_range(0, positions.size()))

	current_pos_idx = new_pos_idx
	new_pos = positions[new_pos_idx].global_position
	
func move_end_behavior():
	animation_player.play("move_end")
	global_position = new_pos
	is_moving = false
	
# FLYING KICK

func _make_kick() -> void:
	kick_sprite = Sprite2D.new()
	kick_sprite.name = "KickSprite"
	kick_sprite.texture = kick_texture
	kick_sprite.hframes = 2
	kick_sprite.position = sprite.position
	kick_sprite.material = sprite.material   # flashes white when hit, like the rest of him
	kick_sprite.visible = false
	add_child(kick_sprite)
	# Hurts you along his whole body and the kick in front
	kick_hit = Area2D.new()
	kick_hit.name = "KickHit"
	kick_hit.add_to_group("enemyattack")   # what hurts you
	kick_hit.monitoring = false
	kick_hit.monitorable = false
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(170, 90)
	shape.shape = rect
	kick_hit.add_child(shape)
	add_child(kick_hit)


func _flying_kick() -> void:
	state = BossState.KICK
	var cam := get_viewport().get_camera_2d()
	var center := cam.get_screen_center_position() if cam else global_position
	var half := get_viewport().get_visible_rect().size.x * 0.5 / (cam.zoom.x if cam else 1.0)
	var dir := 1.0 if randf() < 0.5 else -1.0   # in from the left or the right
	var target := _get_current_player()
	var y := (target.global_position.y if target else global_position.y) + kick_height
	var from_x := center.x - dir * (half + kick_margin)
	var to_x := center.x + dir * (half + kick_margin)
	sprite.visible = false
	global_position = Vector2(from_x, y)
	await get_tree().create_timer(kick_windup, false).timeout
	if state != BossState.KICK:
		return
	# In he comes, the leg first
	kick_sprite.flip_h = dir < 0.0
	kick_sprite.frame = 0
	kick_sprite.visible = true
	(kick_hit.get_child(0) as CollisionShape2D).position = Vector2(dir * 20.0, sprite.position.y)
	kick_hit.set_deferred("monitorable", true)
	$Hitbox.set_deferred("monitoring", true)    # you can still hit him on the way past
	$Hitbox.set_deferred("monitorable", true)
	$AudioStreamPlayer2D.play()
	await _kick_across(from_x, to_x, dir)
	if state != BossState.KICK:
		return
	# and sometimes straight back the other way
	if randf() < kick_back_chance:
		kick_sprite.visible = false
		await (Engine.get_main_loop() as SceneTree).create_timer(kick_back_pause, false).timeout
		if state != BossState.KICK:
			return
		target = _get_current_player()
		global_position.y = (target.global_position.y if target else global_position.y) + kick_height
		dir = -dir
		kick_sprite.flip_h = dir < 0.0
		kick_sprite.visible = true
		(kick_hit.get_child(0) as CollisionShape2D).position = Vector2(dir * 20.0, sprite.position.y)
		$AudioStreamPlayer2D.play()
		await _kick_across(to_x, from_x, dir)
		if state != BossState.KICK:
			return
	_end_kick()
	# Then teleports back in and idles
	state = BossState.IDLE
	var idx := current_pos_idx
	if positions.size() > 1:
		while idx == current_pos_idx:
			idx = randi() % positions.size()
	current_pos_idx = idx
	new_pos = positions[idx].global_position
	move_end_behavior()


# Across the screen, steering toward your height as he comes
func _kick_across(from_x: float, to_x: float, dir: float) -> void:
	global_position.x = from_x
	var speed := absf(to_x - from_x) / maxf(kick_time, 0.1)
	# Decrease the speed by 10%
	speed -= sign(speed) * speed / 15
	while state == BossState.KICK and is_inside_tree() and (to_x - global_position.x) * dir > 0.0:
		var d := get_process_delta_time()
		global_position.x += dir * speed * d
		var t := _get_current_player()
		if t:
			global_position.y = move_toward(global_position.y, t.global_position.y + kick_height, kick_track * d)
		await (Engine.get_main_loop() as SceneTree).process_frame


func _end_kick() -> void:
	if _kick_tween and _kick_tween.is_valid():
		_kick_tween.kill()
	kick_sprite.visible = false
	kick_hit.set_deferred("monitorable", false)
	sprite.visible = true


# FACE PLAYER

func face_player():
	sprite.flip_h = active_player.global_position.x < global_position.x

# ATTACK 1

func attack_behavior() -> void:
	var projecitle = attack1_projectile.instantiate()
	var health_pct : float = clamp(float(health) / float(max_health), 0.0, 1.0)
	var missing_pct : float = 1.0 - health_pct
	var lifetime : float = lerp(base_projectile_lifetime, max_projectile_lifetime, missing_pct)

	if "lifetime" in projecitle:
		projecitle.lifetime = lifetime
	self.get_parent().add_child(projecitle)
	projecitle.global_position = attack_spawn_marker.global_position
	if sprite.flip_h:
		projecitle.global_position.x = attack_spawn_marker.global_position.x - attack_spawn_marker.position.x

	# Scale the projectile's lifetime with how low the boss's health is.
	# Full health -> base_projectile_lifetime, zero health -> max_projectile_lifetime.
	
# ATTACK 2

func start_follow_attack() -> void:
	pass

# FLASH

func flash_sprite(duration: float = 0.1) -> void:
	sprite_mat.set_shader_parameter("flash_amount", 1.0)
	await get_tree().create_timer(duration, false).timeout
	sprite_mat.set_shader_parameter("flash_amount", 0.0)

# HIT DETECTION

func _on_hitbox_area_entered(area: Area2D) -> void:
	if area.is_in_group("item") and preload("res://Scripts/Effects/item_hit.gd").counts(area, self):   # only a thrown Miku/OC hurts the boss
		update_health_bar.emit(health - Test.boss_damage, max_health)
		await flash_sprite()
		if is_instance_valid(area) and is_instance_valid(area.get_parent()):
			preload("res://Scripts/Effects/item_hit.gd").consume(area.get_parent(), self)   # she bounces away off screen
		take_damage(Test.boss_damage)
	if not is_instance_valid(area):
		return   # freed during an earlier hit flash
	if area.is_in_group("Playerattack"):
		update_health_bar.emit(health - Test.boss_damage, max_health)
		await flash_sprite()
		if is_instance_valid(area) and area.is_in_group("Player") and is_instance_valid(area.get_parent()):
			if "can_stomp" in area.get_parent():   # not every attack belongs to a character (Amy's hammer pound)
				area.get_parent().can_stomp = true
				area.get_parent().bounce = 0
		take_damage(Test.boss_damage)

# DAMAGE

func take_damage(amount = 1):
	if state == BossState.DEAD:
		return
		
	$hitsfx.play()
	health -= amount
	
	if health <= 0:
		start_death()

# DEATH

func start_death():
	action_timer.stop()
	if kick_sprite and kick_sprite.visible:
		_end_kick()
	GlobalCanvasLayer.tricks += 10
	dying = true
	state = BossState.DEAD
	boss_defeated.emit()
	get_tree().call_group("EnemyProjectile", "queue_free")
	music.stop()
	animation_player.play("death")
	flash_animation_player.play("end")
	velocity.y = -600
	velocity.x = randf_range(-200, 200)
	# Reset attack1 tracking in case the boss instance gets reused
	attack1_uses = 0
	attack1_locked = false
	is_attacking = false
	is_moving = false
	action_timer.wait_time = default_action_timer_wait
	move_uses = 0
	move_locked = false
