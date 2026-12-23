
extends Node2D

enum BossState {INTRO, IDLE, ATTACK1, ATTACK2, ATTACK3, DEAD}

var state = BossState.INTRO
var max_health: int
var health: int
var begin = false
var attacking: bool = false

var active_player: CharacterBody2D
var axe_throw_position_x: float

# Heart projectile
const HEART_SCENE = preload("res://Scenes/Boss/Heart.tscn")
var heart_active: bool = false
var active_heart: Node2D = null

# Idle after the intro, before the first attack
const IDLE_AFTER_INTRO_TIME: float = 2.0

# Axe slam tuning
const AXE_TRACK_SPEED: float = 700.0
const AXE_LOCK_TIME: float = 0.2
const AXE_X_OFFSET: float = -130.0
const AXE_SPIN_FROM: float = 0.4   # where Attack2part1's spinning

# Axe x tracking state
var axe_hold_x: bool = false
var axe_chase_x: bool = false
var axe_x: float

# Death physics
var velocity = Vector2.ZERO
var gravity = 900
var dying = false

# Signals
signal update_health_bar(boss_health: int, boss_max_health: int)
signal end
signal phase1_finished(hp: int)   # with a phase 2 chunk: the level generator swaps it in

@export var phase2_chunk: PackedScene   ## fought after this one (Chainsaw Man); empty = the floor ends here
var _phase2_sent := false
## Before Chainsaw Man: how long after they go down until the first line
@export var phase2_wait := 1.0
## Each line stays up this long (they go by themselves, so everyone online sees the same)
@export var phase2_line_time := 1.4
## The lines. The last one gets the rumble and the dark before the flash
@export var phase2_lines: PackedStringArray = [
	"* \"Not bad. Denji, come here.\"",
	"* Something revs in the dark...",
]
## How long the rumble builds on the last line before the flash
@export var phase2_rumble_time := 1.6
## How hard it's shaking by the end of the rumble
@export var phase2_rumble_shake := 40.0

@export var position_1: Marker2D
@export var position_2: Marker2D
@export var axe_launch_marker: Marker2D
## How long the hammer follows you before it comes down
@export var axe_track_time := 2.5

# Attack 3: Aki & Ralsei charge up, then Kon bites the other half of the arena.
# Stand on Aki & Ralsei's side to dodge it, and hit them while they charge for a heart.
const KON_TEX = preload("res://Sprites/Boss/Fun Gang & Makima/Kon.png")
## How long Aki & Ralsei charge before Kon comes
@export var kon_charge_time := 2.0
## How big Kon's head is
@export var kon_scale := 3.2
## Where Kon's head goes, from Aki & Ralsei (mirrored when they're on the right)
@export var kon_offset := Vector2(1080, -170)
## How long Kon takes to slide in from off screen (too fast to react to: Aki & Ralsei are the warning)
@export var kon_slide_time := 0.22
## How hard the screen shakes when he bites
@export var kon_shake := 32.0
## How long he stays biting before he slides back out
@export var kon_bite_time := 0.4
## What Kon's bite covers, from Aki & Ralsei: the far half of the arena, too tall to jump
@export var kon_bite_rect := Rect2(520, -300, 900, 400)
var kon: Sprite2D
var kon_bite: CollisionShape2D
var _kon_sfx: AudioStreamPlayer
## Kon's bite sound
@export var kon_sound: AudioStream = preload("res://Sounds/BossSFX/Fun Gang & Makima/Fire.MP3")
var aki_hurt: CollisionShape2D

@onready var sprite = $Sprite2D
@onready var lightning_anim = get_node_or_null("Node/LightningEffect/AnimationTree")   # (not in every arena)
@onready var sprite_mat = $Sprite2D.material as ShaderMaterial
@onready var hitsfx: AudioStreamPlayer = $hitsfx
@onready var flash_animation_player: AnimationPlayer = $DefeatFlashScreen/FlashAnimationPlayer
@onready var anim: AnimationPlayer = $AnimationPlayer
@onready var line_attack: CollisionShape2D = $HitBox/LineAttack
@onready var line_2d: Line2D = $Line2D


func _ready():
	max_health = Test.boss_health(min(75, max(20, Test.boss_floor() * 2)))
	health = max_health
	process_priority = 100
	_build_attack3()


# HEART PROJECTILE

func spawn_heart() -> void:
	if dying or heart_active:
		return

	var heart = HEART_SCENE.instantiate()

	active_heart = heart
	heart_active = true

	heart.tree_exited.connect(_on_heart_removed)

	get_tree().current_scene.add_child(heart)
	heart.global_position = global_position


func _on_heart_removed() -> void:
	heart_active = false
	active_heart = null


func remove_heart() -> void:
	if is_instance_valid(active_heart):
		active_heart.queue_free()

	active_heart = null
	heart_active = false


# INTRO

func _start():
	randomize()
	anim.play("Intro")
	if $AudioStreamPlayer.stream is AudioStreamMP3:
		$AudioStreamPlayer.stream.loop = true
	$AudioStreamPlayer.play()

	await anim.animation_finished

	if dying:
		return

	begin = true
	GlobalSignals.disable_boss_ui.emit(false)

	state = BossState.IDLE
	anim.play("Idle")

	await (Engine.get_main_loop() as SceneTree).create_timer(IDLE_AFTER_INTRO_TIME, false).timeout

	if dying:
		return

	state = BossState.ATTACK1


func _on_makima_intro_done() -> void:
	_start()


# FIND ACTIVE PLAYER

func _find_active_player() -> CharacterBody2D:
	# With more than one player it takes turns going after each
	return BossTargets.pick(self) as CharacterBody2D


# RESYNC ACTIVE PLAYER

func _resync_active_player() -> void:
	var current_player = _find_active_player()

	if current_player != null:
		active_player = current_player


# Screen shake on whatever camera is showing: a new random jolt every frame, no easing
var _shake_amt := 0.0
var _shake_left := 0.0
var _shake_cam: Camera2D
var _shake_prev := Vector2.ZERO
var _shake_set := Vector2.ZERO

func shake_screen(amount: float, time: float) -> void:
	_shake_amt = maxf(amount, _shake_amt if _shake_left > 0.0 else 0.0)
	_shake_left = maxf(time, _shake_left)


func _do_shake() -> void:
	var cam := get_viewport().get_camera_2d()
	if cam != _shake_cam:
		_shake_cam = cam
		_shake_prev = Vector2.ZERO
	if cam == null:
		return
	# Take off last frame's jolt, unless the camera already reset its own offset
	var base := cam.offset - _shake_prev if cam.offset.is_equal_approx(_shake_set) else cam.offset
	_shake_prev = Vector2.ZERO
	if _shake_left > 0.0:
		_shake_left -= get_process_delta_time() / maxf(Engine.time_scale, 0.01)
		var k: float = _shake_amt * (Test.display.screen_shake if Test.display else 1.0)
		_shake_prev = Vector2(randf_range(-k, k), randf_range(-k, k))
	cam.offset = base + _shake_prev
	_shake_set = cam.offset


func _process(delta):
	_do_shake()
	_resync_active_player()

	# Axe x tracking
	if axe_hold_x:
		if axe_chase_x and active_player != null:
			var target_x: float = active_player.global_position.x + AXE_X_OFFSET * sign(scale.x)
			axe_x = move_toward(axe_x, target_x, AXE_TRACK_SPEED * delta)

		global_position.x = axe_x

	match state:
		BossState.INTRO, BossState.IDLE:
			return

		BossState.ATTACK1:
			attack_line()

		BossState.ATTACK2:
			attack_axe_throw()

		BossState.ATTACK3:
			attack_kon()

		BossState.DEAD:
			_death_physics(delta)

	if health <= 0 and not dying:
		start_death()


func flip(face_right: bool = true):
	self.scale.x = -1 if face_right else 1


func _on_action_timer_timeout() -> void:
	pass


# ATTACKS

func attack_line():
	if dying or attacking:
		return

	attacking = true

	anim.play("Attack1to")
	await anim.animation_finished

	if dying:
		return

	anim.play("Attack1")

	var wait_time: float = randf_range(1.5, 2.0)
	await (Engine.get_main_loop() as SceneTree).create_timer(wait_time, false).timeout

	if dying:
		return

	anim.play("Attack1end")


func attack_line_create_collision() -> void:
	if dying or active_player == null:
		return

	var attack_stall_time: float = 0.1
	var line_attack_duration: float = 0.1
	var line_scalar: float = 50.0

	var line_collision: SegmentShape2D = line_attack.shape

	line_collision.a = Vector2.ZERO
	line_collision.b = line_attack.to_local(active_player.global_position) * line_scalar

	line_2d.clear_points()
	line_2d.points = PackedVector2Array([
		line_collision.a,
		line_collision.b
	])

	await get_tree().create_timer(attack_stall_time, false).timeout

	if dying:
		return

	line_attack.disabled = false
	line_2d.visible = true

	await (Engine.get_main_loop() as SceneTree).create_timer(line_attack_duration, false).timeout

	line_attack.disabled = true
	line_2d.visible = false


func attack_axe_throw():
	if dying or attacking:
		return

	attacking = true

	anim.play("Attack2to")
	await anim.animation_finished

	if dying:
		return

	axe_x = global_position.x
	axe_hold_x = true
	axe_chase_x = true

	anim.play("Attack2part1")

	# The hammer spins over you and follows you for axe_track_time seconds
	var chased := 0.0
	while anim.is_playing() and anim.current_animation == "Attack2part1" and not dying:
		var time_left: float = anim.current_animation_length - anim.current_animation_position
		if time_left <= AXE_LOCK_TIME + 0.05 and chased < axe_track_time:
			anim.seek(AXE_SPIN_FROM, true)
			time_left = anim.current_animation_length - anim.current_animation_position
		axe_chase_x = time_left > AXE_LOCK_TIME
		await BossTargets.frame(Engine.get_main_loop())
		chased += get_process_delta_time()

	axe_chase_x = false

	if dying:
		axe_hold_x = false
		return

	anim.play("Attack2part2")
	await anim.animation_finished

	if dying:
		axe_hold_x = false
		return

	anim.play("Attack2end")


func attack_kon():
	if dying or attacking:
		return

	attacking = true

	anim.play("Attack3to")
	await anim.animation_finished

	if dying:
		return

	anim.play("Attack3")   # charging
	await (Engine.get_main_loop() as SceneTree).create_timer(kon_charge_time, false).timeout

	if dying:
		return

	anim.play("Attack3kon")


func _kon_bite_fx() -> void:
	_kon_sfx.play()
	shake_screen(kon_shake, kon_bite_time + 0.25)


# Kon, Aki & Ralsei's hurtbox, Kon's bite and the attack's animations (made here so the
# scene doesn't need touching; online they play like the others)
func _build_attack3() -> void:
	kon = Sprite2D.new()
	kon.name = "Kon"
	kon.texture = KON_TEX
	kon.hframes = 5
	kon.scale = Vector2.ONE * kon_scale
	kon.position = kon_offset
	kon.visible = false
	kon.z_index = 5
	add_child(kon)
	_kon_sfx = AudioStreamPlayer.new()
	_kon_sfx.stream = kon_sound
	_kon_sfx.bus = &"SFX"
	add_child(_kon_sfx)

	aki_hurt = CollisionShape2D.new()
	aki_hurt.name = "AkiHurtbox"
	var r := RectangleShape2D.new()
	r.size = Vector2(110, 200)
	aki_hurt.shape = r
	aki_hurt.position = Vector2(36, -4) - $Hurtbox.position
	aki_hurt.disabled = true
	$Hurtbox.add_child(aki_hurt)

	kon_bite = CollisionShape2D.new()
	kon_bite.name = "KonBite"
	var b := RectangleShape2D.new()
	b.size = kon_bite_rect.size
	kon_bite.shape = b
	kon_bite.position = kon_bite_rect.get_center() - $HitBox.position
	kon_bite.disabled = true
	$HitBox.add_child(kon_bite)

	var lib: AnimationLibrary = anim.get_animation_library("")
	var off := {"Hurtbox/NormalHurtboxCollision:disabled": true, "Hurtbox/SmallHurtboxCollision:disabled": true,
		"HitBox/FlyingAttackCollision:disabled": true, "HitBox/FallingAttackCollision:disabled": true}

	# Ralsei pops in, then Aki
	var a := _anim(0.9, false, off)
	_key(a, "Sprite2D:frame", [[0.0, 61], [0.1, 62], [0.2, 63], [0.3, 64], [0.4, 65], [0.5, 66], [0.6, 67], [0.75, 68]])
	_key(a, "Hurtbox/AkiHurtbox:disabled", [[0.0, true], [0.75, false]])
	_key(a, "HitBox/KonBite:disabled", [[0.0, true]])
	_key(a, "Kon:visible", [[0.0, false]])
	lib.add_animation("Attack3to", a)

	# Charging
	a = _anim(0.3, true, off)
	_key(a, "Sprite2D:frame", [[0.0, 69], [0.1, 70], [0.2, 71]])
	_key(a, "Hurtbox/AkiHurtbox:disabled", [[0.0, false]])
	lib.add_animation("Attack3", a)

	# Kon slides in from off screen on the other side, bites, and slides back out
	var t_in := kon_slide_time
	var t_out := t_in + kon_bite_time
	var away := kon_offset + Vector2(2000, 0)
	a = _anim(t_out + 0.35, false, off)
	var fr := []
	for i in int((t_out + 0.35) / 0.1) + 1:
		fr.append([i * 0.1, 69 + i % 3])
	_key(a, "Sprite2D:frame", fr)
	_key(a, "Hurtbox/AkiHurtbox:disabled", [[0.0, false]])
	_key(a, "Kon:visible", [[0.0, true], [t_out + 0.3, false]])
	_key(a, "Kon:modulate", [[0.0, Color.WHITE]])
	_key(a, "Kon:frame", [[0.0, 2], [t_in, 3], [t_in + 0.2, 4]])
	# eases in to a stop, eases out on the way back
	var tr := a.add_track(Animation.TYPE_VALUE)
	a.track_set_path(tr, "Kon:position")
	a.track_insert_key(tr, 0.0, away, 0.22)
	a.track_insert_key(tr, t_in, kon_offset)
	a.track_insert_key(tr, t_out, kon_offset, 3.0)
	a.track_insert_key(tr, t_out + 0.3, away)
	_key(a, "HitBox/KonBite:disabled", [[0.0, true], [t_in * 0.5, false], [t_out, true]])
	_key(a, "HitBox:monitorable", [[0.0, false], [t_in * 0.5, true], [t_out, false]])
	_key(a, "HitBox:monitoring", [[0.0, false], [t_in * 0.5, true], [t_out, false]])
	var m := a.add_track(Animation.TYPE_METHOD)
	a.track_set_path(m, ".")
	a.track_insert_key(m, t_in, {"method": &"_kon_bite_fx", "args": []})
	lib.add_animation("Attack3kon", a)

	# Aki & Ralsei go
	a = _anim(0.3, false, off)
	_key(a, "Sprite2D:frame", [[0.0, 72]])
	_key(a, "Hurtbox/AkiHurtbox:disabled", [[0.0, true]])
	_key(a, "Kon:visible", [[0.0, false]])
	lib.add_animation("Attack3end", a)


func _anim(length: float, loop: bool, keys: Dictionary) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	for path in keys:
		_key(a, path, [[0.0, keys[path]]])
	return a


func _key(a: Animation, path: String, keys: Array, discrete := true) -> void:
	var t := a.add_track(Animation.TYPE_VALUE)
	a.track_set_path(t, path)
	a.value_track_set_update_mode(t, Animation.UPDATE_DISCRETE if discrete else Animation.UPDATE_CONTINUOUS)
	for k in keys:
		a.track_insert_key(t, k[0], k[1])


# ATTACK CHAIN

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if dying:
		return

	if anim_name == "Attack1end":
		set_new_position()
		attacking = false
		state = BossState.ATTACK2

	elif anim_name == "Attack2end":
		axe_hold_x = false
		set_new_position()
		attacking = false
		state = BossState.ATTACK3

	elif anim_name == "Attack3kon":
		anim.play("Attack3end")

	elif anim_name == "Attack3end":
		set_new_position()
		attacking = false
		state = BossState.ATTACK1


func set_new_position() -> void:
	if position_1 == null or position_2 == null:
		return

	if randf() > 0.5:
		global_position.x = position_1.global_position.x
		flip(false)
	else:
		global_position.x = position_2.global_position.x
		flip(true)


# DEATH

func start_death():
	if dying:
		return

	dying = true

	# Remove the active Heart as soon as the boss starts dying.
	remove_heart()

	axe_hold_x = false
	axe_chase_x = false
	state = BossState.DEAD
	if kon:
		kon.visible = false
		kon_bite.set_deferred("disabled", true)
		aki_hurt.set_deferred("disabled", true)

	GlobalCanvasLayer.tricks += 10

	# The song stops at 0 health; with a phase 2 it picks back up from here after the flash
	var mp := $AudioStreamPlayer as AudioStreamPlayer
	if phase2_chunk and mp.stream and mp.playing:
		Test.set_meta("boss_song", [mp.stream.resource_path, mp.get_playback_position()])
	mp.stop()

	anim.play("Death")
	flash_animation_player.play("end")

	velocity.y = -600
	velocity.x = randf_range(-200, 200)

	# Phase 2 next: some buildup first, on every machine (online the others don't run his death)
	if phase2_chunk:
		get_tree().create_timer(phase2_wait, true, false, true).timeout.connect(_phase2_buildup)


func _to_phase2() -> void:
	if _phase2_sent or not is_inside_tree():
		return
	_phase2_sent = true
	Engine.time_scale = 1.0
	phase1_finished.emit(0)


# Lines in a Deltarune box (silent), a rumble, then the flash into Chainsaw Man
func _phase2_buildup() -> void:
	if _phase2_sent or not is_inside_tree():
		return
	var screen := get_viewport().get_visible_rect().size
	var layer := CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	var dark := ColorRect.new()
	dark.color = Color(0, 0, 0, 0)
	dark.size = screen
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(dark)
	var box := Panel.new()
	var w := minf(1500.0, screen.x - 80.0)
	box.size = Vector2(w, 230)
	box.position = Vector2((screen.x - w) * 0.5, screen.y - 230 - 40)
	var st := StyleBoxFlat.new()
	st.bg_color = Color.BLACK
	st.border_color = Color.WHITE
	st.set_border_width_all(7)
	box.add_theme_stylebox_override("panel", st)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.modulate.a = 0.0
	layer.add_child(box)
	var text := Label.new()
	text.add_theme_font_override("font", preload("res://Scripts/Boss/chainsaw_fight.gd")._ut_font())
	text.add_theme_font_size_override("font_size", 48)
	text.position = Vector2(48, 36)
	text.size = box.size - Vector2(96, 60)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(text)
	_fade(box, 1.0, 0.3)

	for i in phase2_lines.size():
		var line := phase2_lines[i]
		var last := i == phase2_lines.size() - 1
		if last:
			_rumble(dark)
		text.text = line
		text.visible_characters = 0
		var start := Time.get_ticks_msec()
		while text.visible_characters < line.length():
			var shown := mini(int((Time.get_ticks_msec() - start) / 1000.0 * 35.0) + 1, line.length())
			text.visible_characters = shown
			await get_tree().process_frame
			if not is_inside_tree():
				return
		await (Engine.get_main_loop() as SceneTree).create_timer(phase2_rumble_time if last else phase2_line_time, true, false, true).timeout
		if not is_inside_tree():
			return
	_to_phase2()


# The ground shakes harder and harder and the screen goes dark
func _rumble(dark: ColorRect) -> void:
	_fade(dark, 0.75, phase2_rumble_time)
	var steps := 12
	for i in steps:
		_shake_amt = 0.0
		shake_screen(6.0 + phase2_rumble_shake * float(i + 1) / steps, phase2_rumble_time / steps + 0.1)
		await get_tree().create_timer(phase2_rumble_time / steps, true, false, true).timeout
		if not is_inside_tree():
			return


func _fade(n: CanvasItem, to: float, time: float) -> void:
	var tw := n.create_tween()
	tw.set_ignore_time_scale(true)
	if n is ColorRect:
		tw.tween_property(n, "color:a", to, time)
	else:
		tw.tween_property(n, "modulate:a", to, time)


func _death_physics(delta: float):
	anim.stop()
	Engine.time_scale = 0.25

	velocity.y += gravity * delta
	sprite.global_position += velocity * delta
	sprite.rotation += 12 * delta

	await get_tree().create_timer(0.35, true).timeout
	Engine.time_scale = 1.0

	if not is_instance_valid(sprite):
		return

	if sprite.global_position.y > 1500:
		if phase2_chunk:
			state = BossState.INTRO   # gone; the buildup takes it from here
			sprite.visible = false
			Engine.time_scale = 1.0
			return
		emit_signal("end")
		queue_free()


# SPRITE FLASH

func flash_sprite(duration: float = 0.1) -> void:
	if sprite_mat == null:
		return

	sprite_mat.set_shader_parameter("flash_amount", 1.0)

	await get_tree().create_timer(duration, false).timeout

	if not is_instance_valid(self) or dying:
		return

	sprite_mat.set_shader_parameter("flash_amount", 0.0)
	hitsfx.play()


# DAMAGE

func take_damage(amount = 1):
	if dying or state == BossState.DEAD:
		return

	hitsfx.play()
	health -= amount
	update_health_bar.emit(max(health, 0), max_health)

	if health <= 0:
		start_death()


func _on_hurtbox_area_entered(area: Area2D) -> void:
	if dying:
		return

	if area.is_in_group("item") and preload("res://Scripts/Effects/item_hit.gd").counts(area, self):   # only a thrown Miku/OC hurts the boss
		await flash_sprite()

		if dying:
			return

		if is_instance_valid(area) and is_instance_valid(area.get_parent()):
			preload("res://Scripts/Effects/item_hit.gd").consume(area.get_parent(), self)   # she bounces away off screen

		spawn_heart()   # only the heart hurts them

	elif area.is_in_group("Playerattack"):
		await flash_sprite()

		if dying:
			return

		spawn_heart()   # only the heart hurts them

		if area.is_in_group("Player"):
			var player = area.get_parent()

			if is_instance_valid(player):
				player.can_stomp = true
				player.bounce = 0
