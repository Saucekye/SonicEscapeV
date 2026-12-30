extends Node2D
# I hate my life this shit is ass

enum BossState {INTRO, FLY, ATTACK1, ATTACK2, ATTACK3, ATTACK4, FALLING, PHASE2TRANSITION, DEAD, RUN}
signal end
signal dialogue2
signal over

@export var phase3_music_at := 111.0   ## phase 3 starts, the music skips to here (seconds: 1:51)
@export var phase3_start := 0.35   ## seconds from the white flash to the run starting (was 1.6 with black bars)
@export var hit_volume_db := -15.0   ## the sound when you hit him (was -8: too loud)
@export var move_ease_in := 0.3      ## moving to a spot: seconds to get up to speed
@export var move_ease_out_px := 220.0 ## and he slows down over this last stretch
@export var base_projectile_lifetime : float = 6.0
@export var max_projectile_lifetime : float = 10.0

@onready var attack_spawn_marker: Marker2D = $Sprite2D/AttackSpawnMarker

@export var positions : Array[Marker2D]
@export var attack1_projectile : PackedScene = preload("uid://pkgu0rai06d7")

var phase2_voice_played = false
var state = BossState.INTRO
var dash_direction = 0
var attackstaken = 0
var next_attack = 0
var health = 50
var max_health = 50
## Phase 2 health, times phase 1's (1.5 = 50% more)
@export var phase2_health_boost := 1.5
## Phase 3 (the running part) health, times phase 2's
@export var phase3_health := 0.8
## Phase 3: the rain comes down this much faster
@export var phase3_rain := 2.5
var _run: Node2D   # phase 3 (super_silver_run.gd)
var start = false
var begin = false

var active_player: CharacterBody2D

# Death / fall physics
var velocity = Vector2.ZERO
var gravity = 900
var dying = false

# Count how many times Attack2 happens
var attack2_count = 0
var hover_offset = 0.0

# Hit debounce (prevents multiple hitboxes/frames stacking damage from one hit)
var hit_cooldown = 0.0
const HIT_COOLDOWN_TIME = 0.1
var phase = 1

# Signal to emit to the boss hp bar UI element
signal update_health_bar(boss_health : int, boss_max_health : int)
signal playcutscene
signal dialogue

@onready var sprite = $Sprite2D
const DEATH_FRAME := 73                ## his knocked-back pose (his own sheet)
@export var hurt_hold := 0.8           ## beaten: he holds his hurt pose this long before he's flung away
@export var after_defeat_wait := 3.0   ## after he's off screen, this long before the next thing
var _hurt_left := 0.0
var _hurt_x := 0.0
var _gone := false
@onready var anim = $Sprite2D/AnimationPlayer
@onready var lightning_anim = get_node_or_null("Node/LightningEffect/AnimationTree")   # (not in every arena)
@onready var sprite_mat = $Sprite2D.material as ShaderMaterial

@onready var fly_center: Node2D = get_parent().get_node("Marker2D")

@onready var attack1_markers = [
	get_parent().get_node("Marker2D1"),
	get_parent().get_node("Marker2D2")
]

@onready var attack2_markers = [
	get_parent().get_node("Marker2D1"),
	get_parent().get_node("Marker2D2")
]

@onready var attack3_markers = [
	get_parent().get_node("Marker2D3")
]

# Extra rings for player
@onready var ring_strand_2: Node2D = $"../Ring Strand2"

func _start():
	randomize()
	if Test.level < 24:
		if begin: return

		anim.play("introto1")
		await anim.animation_finished
		if begin: return

		anim.play("introto1_2")
		get_parent().get_node("AnimatedSprite2D").visible = true
		emit_signal("playcutscene")
		emit_signal("dialogue")
		await (Engine.get_main_loop() as SceneTree).create_timer(40, false).timeout
		if begin: return

		anim.play("intro_2")
		await anim.animation_finished
		if begin: return

		anim.play("intro_3")
		await (Engine.get_main_loop() as SceneTree).create_timer(7, false).timeout
		if begin: return

		anim.play("intro_4")
		await anim.animation_finished
		if begin: return

		anim.play("intro_5")
		await (Engine.get_main_loop() as SceneTree).create_timer(3.5, false).timeout
		if begin: return

		anim.play("intro_6")
		await anim.animation_finished
		if begin: return

		_finish_intro()
	else:
		$AudioStreamPlayer.play()
		_finish_intro()

func _ready():
	add_to_group("super_silver")   # the one boss that can hurt Super forms
	$hitsfx.volume_db = hit_volume_db
	$hitsfx2.volume_db = -8.0
	add_child(preload("res://Scenes/LevelChunks/super_silver_power.gd").new())   # his psychic power all over the fight
	add_child(preload("res://Scenes/LevelChunks/super_silver_cinema.gd").new())  # bars and the camera on him for the big moments
	max_health = Test.boss_health(max_health)
	health = max_health
	$Sprite2D/CanvasLayer/RED.visible = false
	$TextureRect2.visible = false
	$TextureRect3.visible = false
	sprite_mat = sprite.material as ShaderMaterial
	anim.play("intro")
	get_parent().get_node("AnimatedSprite2D").visible = false

# FIND ACTIVE PLAYER

func _find_active_player() -> CharacterBody2D:
	# With more than one player it takes turns going after each
	return BossTargets.pick(self) as CharacterBody2D

# RESYNC ACTIVE PLAYER Call this every frame

func _resync_active_player() -> void:
	var current_player = _find_active_player()
	if current_player != null:
		active_player = current_player

# PROCESS

func _process(delta):
	if start:
		if state == BossState.DEAD:
			anim.stop()
			if _hurt_left > 0.0:
				# beaten: he holds his hurt pose a moment (shaking a pixel) before he's flung away
				_hurt_left -= delta
				sprite.frame = DEATH_FRAME
				sprite.position.x = _hurt_x + (1.0 if int(_hurt_left * 30.0) % 2 == 0 else -1.0)
				if _hurt_left <= 0.0:
					sprite.position.x = _hurt_x
					var end_fx := get_parent().get_node_or_null("TextureRect/AnimationPlayer") as AnimationPlayer
					if end_fx:
						end_fx.play("end")
				return
			Engine.time_scale = 0.25

			velocity.y += gravity * delta
			sprite.global_position += velocity * delta
			sprite.rotation += 12 * delta

			await get_tree().create_timer(0.35, true).timeout
			Engine.time_scale = 1.0
			
			if sprite.global_position.y > get_viewport_rect().size.y + 200 and not _gone:
				_gone = true   # (once)
				# he's gone: a moment of quiet before whatever's next
				await (Engine.get_main_loop() as SceneTree).create_timer(after_defeat_wait, false).timeout
				if Test.level < 24:
					GlobalSignals.emit_signal("complete")
				else:
					emit_signal("end")
					queue_free()
			return

		if state == BossState.FALLING:
			anim.stop()
			Engine.time_scale = 0.25

			velocity.y += gravity * delta
			sprite.global_position += velocity * delta
			sprite.rotation += 12 * delta

			if sprite.global_position.y > get_viewport_rect().size.y + 200:
				Engine.time_scale = 1.0
				$Sprite2D/HitBox.monitorable = false
				$Sprite2D/HitBox.monitoring = false
				start_phase2()
				return

			await (Engine.get_main_loop() as SceneTree).create_timer(0.35, true).timeout
			Engine.time_scale = 1.0

			return

		if state == BossState.INTRO or state == BossState.PHASE2TRANSITION:
			return

		# Always resync with whoever is currently in the "active_player" group.
		# (A character switch keeps the old node valid, so an is_instance_valid
		# check alone won't catch the swap — we need to re-query every frame.)
		_resync_active_player()

		if active_player == null or not is_instance_valid(active_player):
			return

		if state == BossState.FLY and phase != 3:   # phase 3 moves him itself
			fly_behavior(delta)

# MAIN LOOP

func start_attack_loop():

	while state != BossState.DEAD or BossState.FALLING:

		if state != BossState.FLY or phase == 3:
			await BossTargets.frame(Engine.get_main_loop())
			continue

		var wait_time = randf_range(3, 4)
		await (Engine.get_main_loop() as SceneTree).create_timer(wait_time, false).timeout

		if state != BossState.FLY or phase == 3:
			continue   # (phase 3 can start while he waits: its attacks are its own)

		if phase == 1:
			if next_attack == 0:
				await start_punch_attack()
				next_attack = 1
			elif next_attack == 1:
				await start_attack2()   # charges across the screen
				next_attack = 2
			else:
				await start_follow_attack() 
				next_attack = 0
		else:
			
			if next_attack == 0:
				await start_attack2()
				next_attack = 1
			elif next_attack == 1:
				await start_attack3()
				next_attack = 2
			else:
				await start_follow_attack()
				next_attack = 0

		_back_to_fly()

# FLYING

func fly_behavior(delta):

	if fly_center == null:
		return

	# -----------------------------
	# BASE CENTER (Marker2D)
	# -----------------------------
	var center = fly_center.global_position

	# ORBIT MOTION
	hover_offset += delta * 2.0

	var orbit_radius = 200.0

	var orbit_pos = center + Vector2(
		cos(hover_offset),
		sin(hover_offset)
	) * orbit_radius

	# SLIGHT PLAYER INFLUENCE
	var player_bias = Vector2.ZERO

	if active_player != null and is_instance_valid(active_player):
		player_bias = (active_player.global_position - center) * 0.2

	var target = orbit_pos + player_bias

	# SMOOTH MOVE
	global_position = global_position.lerp(target, delta * 2.5)

# MOVE TO POSITION

func move_to_position(target_pos: Vector2, speed: float) -> void:

	# eases in and out like Flowery (speeds up, then slows into place), not a robot slide at one speed
	var t := 0.0
	while global_position.distance_to(target_pos) > 3 and phase != 3:   # (phase 3 moves him itself)
		var dt := get_process_delta_time()
		t += dt
		var ramp := smoothstep(0.0, move_ease_in, t)
		var slow := clampf(global_position.distance_to(target_pos) / move_ease_out_px, 0.12, 1.0)
		global_position = global_position.move_toward(target_pos, speed * ramp * slow * dt + 0.5)
		await BossTargets.frame(Engine.get_main_loop())

# FACE PLAYER

func face_player():

	sprite.flip_h = active_player.global_position.x < global_position.x

# ATTACK 1

func start_punch_attack() -> void:

	state = BossState.ATTACK1

	var marker = attack1_markers.pick_random()

	if marker == null:
		return

	await move_to_position(marker.global_position, 1000)

	if marker.name == "Marker2D2":
		sprite.flip_h = true
		$TextureRect2/AnimationPlayer.play("right")
	elif marker.name == "Marker2D1":
		sprite.flip_h = false
		$TextureRect2/AnimationPlayer.play("left")
	await (Engine.get_main_loop() as SceneTree).create_timer(0.15, false).timeout

	# attack1 START
	anim.play("Attack1")
	await anim.animation_finished

	# attack1to (INTERRUPTIBLE + PLAYER SUCK)
	if state == BossState.FALLING or state == BossState.DEAD:
		return

	anim.play("Attack1to")
	$TextureRect2.visible = true

	var t := 0.0
	var max_time := 2.0
	var cancel_distance := 160.0
	var pull_strength := 800.0

	while t < max_time:

		_resync_active_player()

		if active_player == null or not is_instance_valid(active_player):
			break

		var dist = global_position.distance_to(active_player.global_position)

		# 🔥 EARLY CANCEL CONDITION
		if dist <= cancel_distance:
			break

		# 🌀 SUCK PLAYER IN
		BossTargets.pull_everyone(get_tree(), global_position, pull_strength, get_process_delta_time())   # every player, online too

		t += get_process_delta_time()
		await BossTargets.frame(Engine.get_main_loop())

	# attack1end (KEEP SUCKING UNTIL ANIMATION ENDS)
	anim.play("Attack1end")
	attack_behavior()
	
	while anim.is_playing():

		_resync_active_player()

		if active_player != null and is_instance_valid(active_player):
			BossTargets.pull_everyone(get_tree(), global_position, pull_strength, get_process_delta_time())   # every player, online too

			await BossTargets.frame(Engine.get_main_loop())

		# If boss falls/dies while the sucking animation is happening, bail out
		if state == BossState.FALLING or state == BossState.DEAD:
			return

	anim.play("Idle")
	$TextureRect2.visible = false

# ATTACK 4

# Online: phase 1 running out isn't the end
func net_more_phases() -> bool:
	return phase < 3


# After an attack: back to flying, unless he was beaten during it (then he has to fall)
func _back_to_fly() -> void:
	if state in [BossState.FALLING, BossState.PHASE2TRANSITION, BossState.DEAD, BossState.RUN] or phase == 3:
		return
	state = BossState.FLY


func start_follow_attack() -> void:

	state = BossState.ATTACK4

	if active_player == null or not is_instance_valid(active_player):
		return

	anim.play("Attack4")

	var rush_time = 1.5
	var t = 0.0

	while t < rush_time and phase != 3:

		_resync_active_player()

		if active_player == null or not is_instance_valid(active_player):
			break

		global_position = global_position.move_toward(
			active_player.global_position,
			1200 * smoothstep(0.0, move_ease_in, t) * get_process_delta_time()   # builds up speed
		)

		t += get_process_delta_time()
		await BossTargets.frame(Engine.get_main_loop())

	var locked_pos = global_position

	while anim.is_playing():

		_resync_active_player()

		if phase != 3:
			global_position = locked_pos

		if active_player != null and is_instance_valid(active_player):
			face_player()

		await BossTargets.frame(Engine.get_main_loop())

	anim.play("Idle")
	_back_to_fly()

# ATTACK 2

func start_attack2():
	if health > 0:
		attack2_count += 1
		state = BossState.ATTACK2

		var marker = attack2_markers.pick_random()
		self.global_position = marker.global_position

		if marker.name == "Marker2D1":
			$Sprite2D.flip_h = false
		elif marker.name == "Marker2D2":
			$Sprite2D.flip_h = true

		anim.play("Attack2")
		await anim.animation_finished
		if phase == 3:
			return   # phase 3 started during the windup: its moves are its own

		anim.play("Attack2to")

		var tween = _move_tween()

		if marker.name == "Marker2D1":
			dash_direction = 1
			tween.tween_property(self, "global_position:x", self.global_position.x + 550, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

		elif marker.name == "Marker2D2":
			dash_direction = -1
			tween.tween_property(self, "global_position:x", self.global_position.x - 550, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

		await tween.finished

		anim.play("Attack2end")

		var end_tween = _move_tween()
		end_tween.tween_property(self, "global_position:x", self.global_position.x + (dash_direction * 120), 0.22) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)   # glides to a stop (was a 0.025 s snap)

		await anim.animation_finished

		_back_to_fly()
		if dying == false:
			anim.play("Idle")

		attackstaken = 0

# --------------------------------------------------
# ATTACK 3 (Phase 2 only)
# --------------------------------------------------

func start_attack3() -> void:

	state = BossState.ATTACK3
	
	var marker = attack3_markers.pick_random()
	if marker == null:
		return
	
	await move_to_position(marker.global_position, 1000)
	face_player()
	
	anim.play("Attack3")  # swap to your actual animation name
	$Sprite2D.visible = true
	$TextureRect3.visible = true
	await (Engine.get_main_loop() as SceneTree).create_timer(3.3, false).timeout
	if phase == 3:
		return   # phase 2 ended during the windup

	# Resync here: the player may have switched characters during the
	# long windup above, and we're about to aim using their position.
	_resync_active_player()

	if active_player == null or not is_instance_valid(active_player):
		_back_to_fly()
		anim.play("Idle")
		return

	var direction = (active_player.global_position - self.global_position).normalized()
	var target_position = self.global_position + direction * 900

	var tween = _move_tween()
	tween.tween_property(self, "global_position", target_position, 0.95).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	await tween.finished

	anim.play("Idle")
	_back_to_fly()
	start_attack_loop()
# FLASH

func flash_sprite(duration: float = 0.1) -> void:

	sprite_mat.set_shader_parameter("flash_amount", 1.0)

	await get_tree().create_timer(duration, false).timeout

	sprite_mat.set_shader_parameter("flash_amount", 0.0)
	$hitsfx.play()
	health -= Test.boss_damage

	if health <= 0:
		if phase == 1:
			start_fall_phase1()
		elif phase == 2:
			start_phase3()
		elif not dying:
			emit_signal("over")
			start_death()

# PLAYER DETECTION

func _on_area_2d_area_entered(area: Area2D):

	if area.is_in_group("Player") and start == false:
		active_player = _find_active_player()
		if active_player == null:
			active_player = area.get_parent()
		start = true
		_start()
		if Net.online:
			Net.send({"t": "cutstart"})   # everyone sees the cutscene, wherever they are


# Online: someone else walked in
func net_start_cutscene() -> void:
	if start:
		return
	active_player = _find_active_player()
	start = true
	_start()

# DAMAGE

func take_damage(amount = 1):

	if state == BossState.DEAD or state == BossState.FALLING or state == BossState.PHASE2TRANSITION:
		return

	health -= amount

	if health <= 0:
		if phase == 1:
			start_fall_phase1()
		elif phase == 2:
			start_phase3()
		else:
			start_death()

# PHASE 1 "DEATH" -> FALL OFFSCREEN -> PHASE 2

func start_fall_phase1() -> void:
	GlobalCanvasLayer.tricks = 10
	anim.play("death")
	state = BossState.FALLING
	anim.stop()
	$AudioStreamPlayer.stop()
	#velocity.y = -600
	#velocity.x = randf_range(-200, 200)

# PHASE 2 TRANSITION

func start_phase2() -> void:
	state = BossState.PHASE2TRANSITION
	sprite.visible = false
	
	await get_tree().create_timer(5, false).timeout
	if not phase2_voice_played:
		phase2_voice_played = true
		emit_signal("dialogue2")
	
	phase = 2
	max_health = roundi(max_health * phase2_health_boost)   # phase 2 is tougher (more with more players too)
	health = max_health

	var ring_tween : Tween = get_tree().create_tween()
	ring_tween.tween_property(ring_strand_2, "global_position", Vector2(1086.584, 967.6416), 2.0)
	
	await (Engine.get_main_loop() as SceneTree).create_timer(9, false).timeout
	update_health_bar.emit(health, max_health)
	var display = get_parent().get_node("BossHPDisplay")
	display._set_new_boss(self, "Silver")
	($TextureRect2.material as ShaderMaterial).set_shader_parameter("base_rain_speed", 1.0) 
	velocity.y = 0
	sprite.position = Vector2.ZERO
	$Sprite2D/HitBox.monitorable = false
	$Sprite2D/HitBox.monitoring = false
	sprite.rotation = 0
	sprite.visible = false
	
	start_attack3()
	$Sprite2D/CanvasLayer/RED.visible = true

	await (Engine.get_main_loop() as SceneTree).create_timer(14, false).timeout

# --------------------------------------------------
# PHASE 3: a running fight (super_silver_run.gd)
# --------------------------------------------------

# His phase 1/2 moves' tweens, so phase 3 can stop them (one left going would fly him off, then he'd snap back)
var _moves: Array = []
func _move_tween() -> Tween:
	var tw := create_tween()
	_moves = _moves.filter(func(t): return t.is_valid())
	_moves.append(tw)
	return tw

func start_phase3() -> void:
	for tw in _moves:
		if tw.is_valid():
			tw.kill()
	_moves.clear()

	if phase == 3 or dying:
		return
	state = BossState.PHASE2TRANSITION   # can't be hurt while it starts
	phase = 3                            # super_silver_power.gd sees this: a flash, a shake, bursts of power
	GlobalCanvasLayer.tricks = 10
	anim.play("Idle")
	sprite.rotation = 0
	sprite.position = Vector2.ZERO
	sprite.visible = true
	$TextureRect3.visible = false
	# his last words, over the run
	var talk := get_parent().get_node_or_null("AnimatedSprite2D")
	if talk and talk.has_method("phase3_talk"):
		talk.phase3_talk()
	# the song jumps to its phase 3 part
	var mus := $AudioStreamPlayer as AudioStreamPlayer
	if mus.stream and mus.stream.get_length() > phase3_music_at:
		mus.play(phase3_music_at)
	max_health = maxi(roundi(max_health * phase3_health), 1)
	health = max_health
	update_health_bar.emit(health, max_health)
	var rain := $TextureRect2.material as ShaderMaterial
	if rain:
		rain.set_shader_parameter("base_rain_speed", phase3_rain)
	await get_tree().create_timer(phase3_start, false).timeout   # under the white flash
	if dying:
		return
	_run = preload("res://Scenes/LevelChunks/super_silver_run.gd").new()
	add_child(_run)
	$Sprite2D/HitBox.monitorable = true
	$Sprite2D/HitBox.monitoring = true
	$Sprite2D/AttackBox.monitorable = false
	$Sprite2D/AttackBox.monitoring = false
	state = BossState.RUN

# --------------------------------------------------
# REAL DEATH (Phase 3)
# --------------------------------------------------

func start_death():
	if dying:
		return
	GlobalCanvasLayer.tricks = 10
	dying = true
	Test.award_emerald(get_tree())   # after beating the run: an emerald
	if is_instance_valid(_run):
		_run.stop()
	state = BossState.DEAD
	$AudioStreamPlayer.stop()
	anim.play("death")
	_hurt_left = hurt_hold   # (the end effect plays once he's held his hurt pose)
	_hurt_x = sprite.position.x
	velocity.y = -600
	velocity.x = randf_range(-200, 200)


func _on_hit_box_area_entered(area: Area2D) -> void:
	if area.is_in_group("item") and preload("res://Scripts/Effects/item_hit.gd").counts(area, self):   # only a thrown Miku/OC hurts the boss
		update_health_bar.emit(health - Test.boss_damage, max_health)
		await flash_sprite()
		if is_instance_valid(area) and is_instance_valid(area.get_parent()):
			preload("res://Scripts/Effects/item_hit.gd").consume(area.get_parent(), self)   # she bounces away off screen

	if not is_instance_valid(area):
		return   # freed during an earlier hit flash
	if area.is_in_group("Playerattack"):
		update_health_bar.emit(health - Test.boss_damage, max_health)
		await flash_sprite()
		if is_instance_valid(area) and area.is_in_group("Player") and is_instance_valid(area.get_parent()):
			if "can_stomp" in area.get_parent():   # not every attack belongs to a character (Amy's hammer pound)
				area.get_parent().can_stomp = true
				area.get_parent().bounce = 0

func _on_animated_sprite_2d_music() -> void:
	$AudioStreamPlayer.play()


func _on_animated_sprite_2d_music_2() -> void:
	$AudioStreamPlayer.stream = load("res://Music/Boss/Super Silver/final2.MP3")   # phase 2 music
	$AudioStreamPlayer.volume_db = -10
	$AudioStreamPlayer.play()
	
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


func _on_button_pressed() -> void:
	if begin: return  # already finished or already skipped
	_finish_intro()


func _finish_intro() -> void:
	begin = true  # set first, so any sleeping _start() coroutine exits when it wakes up
	anim.play("Idle")
	$Sprite2D.z_index = -1
	state = BossState.FLY
	GlobalSignals.disable_boss_ui.emit(false)
	start_attack_loop()
