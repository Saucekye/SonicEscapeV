extends Node2D

enum BossState {INTRO, IDLE, FLY, ATTACK, DEAD}

var state = BossState.INTRO
var max_health: int 
var health: int

var dying = false
var attacking = false

var active_player

# Phase 2
var phase2 = false

# Allow flight movement
var can_fly = true

# AFTERIMAGE LASERS (phase 2): the moment phase 2 starts, see-through copies of him spread round the
# arena and keep firing red laser lines from their eyes for the rest of the fight, while he does his other attacks
@export var afterimage_texture: Texture2D = preload("res://Sprites/Boss/Kolossos & Fleetway/fleetway_afterimage.png")
@export var afterimage_count := 4          ## how many copies
@export var afterimage_alpha := 0.45       ## how see-through they are
@export var afterimage_spread := 430.0     ## how far from the middle of the arena they sit
@export var laser_warning := 0.5           ## the thin line before each laser fires
@export var laser_fire_time := 0.3         ## how long each laser stays on
@export var laser_gap := Vector2(1.8, 3.2) ## rest between one copy's lasers (min, max)
@export_range(0.0, 1.0) var laser_aimed := 0.5   ## share of lasers aimed at you, the rest anywhere
@export var laser_thickness := 2           ## pixels thick (in his own sprite's pixels)
@export var laser_color := Color(1.0, 0.08, 0.08)
const EYES := [Vector2(-11, -19), Vector2(5, -19)]   # where his eyes are on the afterimage (sprite pixels from its middle)
var _afterimages: Node2D

## Extra health on top of the usual (1.3 = 30% more)
@export var health_boost := 1.3

signal end

# Signal to change the boss for the HP bar
signal set_new_boss(boss : Node2D, name : String)

# Signal to emit to the boss hp bar UI element
signal update_health_bar(boss_health : int, boss_max_health : int)

@onready var anim = $Sprite2D/AnimationPlayer
@onready var sprite = $Sprite2D
@onready var sprite_mat = $Sprite2D.material as ShaderMaterial
@onready var hitbox: Area2D = $Sprite2D/Hitbox

@onready var marker: Node2D = get_parent().get_node("Marker2D3")

# DEATH PHYSICS

var death_velocity := Vector2.ZERO
var gravity := 900

# FLY VARIABLES

var hover_offset = 0.0

# READY

func _ready():
	randomize()
	add_to_group("hurts_super")   # Fleetway's own attacks can hurt Super forms (Kolossos' can't)
	max_health = Test.boss_health(int(round(min(75, max(15, Test.boss_floor() * 2))/2 * health_boost)))
	health = max_health # Update the boss HP bar immediately update_health_bar.emit
# GET CURRENT PLAYER

func _get_current_player() -> Node2D:
	# With more than one player it takes turns going after each
	active_player = BossTargets.pick(self)
	return active_player

# PROCESS

func _process(delta):
	
	# Disable hurtbox, ergo being damaged, while not in phase 1
	if !phase2:
		hitbox.monitorable = false
		hitbox.monitoring = false

	# PHASE 2 FLIGHT (ALWAYS FOLLOWS CURRENT PLAYER)
	if phase2 and can_fly and state != BossState.DEAD:
		fly_behavior(delta)

	# DEATH
	if state == BossState.DEAD:

		death_velocity.y += gravity * delta
		global_position += death_velocity * delta
		sprite.rotation += 8 * delta

		if global_position.y > 1500:
			emit_signal("end")
			queue_free()
	elif (state == BossState.IDLE or state == BossState.FLY) and _get_current_player() != null:
		face_player()

# PLAYER DETECTION

func _on_area_2d_area_entered(area: Area2D):

	if area.is_in_group("Player") and state == BossState.INTRO:

		start_intro()

# INTRO

func start_intro():

	state = BossState.INTRO

	anim.play("intro")
	await anim.animation_finished

	if state == BossState.DEAD:
		return

	state = BossState.IDLE

	anim.play("idle")

	start_attack_loop()
	
# FACE PLAYER

func face_player():
	sprite.flip_h = active_player.global_position.x < global_position.x

# ATTACK LOOP

func start_attack_loop():

	while state != BossState.DEAD:

		if state != BossState.IDLE and state != BossState.FLY:
			await BossTargets.frame(Engine.get_main_loop())
			continue
			
		if phase2:
			await (Engine.get_main_loop() as SceneTree).create_timer(randf_range(1.0, 2.0), false).timeout
		else:
			await (Engine.get_main_loop() as SceneTree).create_timer(randf_range(3.0, 5.0), false).timeout

		if state == BossState.DEAD:
			break

		if phase2:
			state = BossState.FLY
			await (Engine.get_main_loop() as SceneTree).create_timer(2.0, false).timeout
			
		if state == BossState.IDLE or state == BossState.FLY:
			
			if phase2:
						
				match randi() % 2:   # the afterimages are already out, firing the whole time
					0:
						await do_beam_attack()
					1:
						await do_chase_attack()
						
			else:
				await do_beam_attack()

# FLY BEHAVIOR

func fly_behavior(delta):

	var center = marker.global_position

	hover_offset += delta * 2.0

	var orbit_radius = 200.0

	var orbit_pos = center + Vector2(
		cos(hover_offset),
		sin(hover_offset)
	) * orbit_radius

	var current_player = _get_current_player()

	var player_bias = Vector2.ZERO

	if current_player:

		player_bias = (
			current_player.global_position - center
		) * 0.2

	var target = orbit_pos + player_bias

	global_position = global_position.lerp(
		target,
		delta * 2.5
	)

# BEAM ATTACK

func do_beam_attack():
	if dying or state == BossState.DEAD:
		return
		
	if attacking:
		return

	attacking = true
	state = BossState.ATTACK

	anim.play("attack1")
	await anim.animation_finished

	anim.play("attack1to")

	var charge_time := 3.0
	if phase2:
		charge_time = 1.8

	var timer := 0.0

	while timer < charge_time:

		if state == BossState.DEAD:
			return

		var current_player = _get_current_player()

		if current_player:

			var direction = current_player.global_position - global_position

			rotation = lerp_angle(
				rotation,
				direction.angle() + deg_to_rad(-34),
				0.9
			)

		timer += get_process_delta_time()
		await BossTargets.frame(Engine.get_main_loop())

	can_fly = false

	anim.play("attack1toend")
	await anim.animation_finished

	if state == BossState.DEAD:
		return

	can_fly = true
	rotation = 0
	attacking = false

	if phase2:
		state = BossState.FLY
	else:
		state = BossState.IDLE

	anim.play("idle")

# --------------------------------------------------
# PHASE 2
# --------------------------------------------------
# --------------------------------------------------
# Chase Attack
# --------------------------------------------------
func do_chase_attack():
	if dying or state == BossState.DEAD:
		return
		
	if !phase2:
		return

	if attacking:
		return
	
	attacking = true
	state = BossState.ATTACK

	can_fly = false

	anim.play("attack2")

	var chase_speed := 450.0

	while anim.current_animation == "attack2" and anim.is_playing():


		var current_player = _get_current_player()

		if current_player:

			var direction = (
				current_player.global_position
				- global_position
			).normalized()

			global_position += (
				direction
				* chase_speed
				* get_process_delta_time()
			)

			rotation = lerp_angle(
				rotation,
				direction.angle() + deg_to_rad(-34),
				0.25
			)

		await BossTargets.frame(Engine.get_main_loop())
		
		if state == BossState.DEAD:
			attacking = false
			return

	rotation = 0

	can_fly = true
	attacking = false

	state = BossState.FLY
	anim.play("idle")


# --------------------------------------------------
# Afterimage Lasers
# --------------------------------------------------
func start_afterimages():
	if dying or state == BossState.DEAD or is_instance_valid(_afterimages):
		return
	_afterimages = Node2D.new()
	_afterimages.name = "FleetwayAfterimages"
	_afterimages.add_to_group("hurts_super")   # their lasers too
	get_parent().add_child(_afterimages)
	var center: Vector2 = marker.global_position
	var copies: Array[Sprite2D] = []
	var turn := randf() * TAU
	for i in afterimage_count:
		var a := turn + TAU * i / float(afterimage_count) + randf_range(-0.25, 0.25)
		var spot := center + Vector2(cos(a), sin(a) * 0.55) * afterimage_spread   # flatter than a circle, the arena is wide
		spot.y = minf(spot.y, center.y + 120.0)   # not down in the floor
		var c := Sprite2D.new()
		c.texture = afterimage_texture
		c.hframes = 4
		c.frame = i % 4
		c.scale = sprite.scale
		c.global_position = global_position
		c.modulate = Color(1, 1, 1, 0.0)
		c.set_meta("home", spot)
		_afterimages.add_child(c)
		copies.append(c)
		# They fly out of him to their spots
		var tw := c.create_tween().set_parallel()
		tw.tween_property(c, "global_position", spot, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(c, "modulate:a", afterimage_alpha, 0.45)
	flash_lite()
	await get_tree().create_timer(0.5, false).timeout
	for c in copies:
		_copy_fire_loop(c)
	# They hover, animate and watch you till he's beaten
	var box := _afterimages
	while is_instance_valid(box) and state != BossState.DEAD:
		var p := _get_current_player()
		var t := Time.get_ticks_msec() / 1000.0
		for c in copies:
			if is_instance_valid(c):
				c.frame = (int(t * 10.0) + c.get_index()) % 4
				c.global_position = c.get_meta("home") + Vector2(0, sin(t * 2.0 + c.get_index()) * 6.0)
				if p and not c.get_meta("firing", false):
					c.flip_h = p.global_position.x < c.global_position.x
		await BossTargets.frame(Engine.get_main_loop())
	if is_instance_valid(box):
		var fade := box.create_tween()
		fade.tween_property(box, "modulate:a", 0.0, 0.3)
		fade.tween_callback(box.queue_free)


func flash_lite() -> void:
	sprite_mat.set_shader_parameter("flash_amount", 0.6)
	await get_tree().create_timer(0.1, false).timeout
	sprite_mat.set_shader_parameter("flash_amount", 0.0)


# One copy: warn, fire, rest, again, till he's beaten
func _copy_fire_loop(c: Sprite2D) -> void:
	await get_tree().create_timer(randf_range(0.0, 2.0), false).timeout   # not all at once
	while is_instance_valid(c) and state != BossState.DEAD:
		var p := _get_current_player()
		var angle := randf() * TAU
		if p and randf() < laser_aimed:
			angle = (p.global_position - c.global_position).angle() + randf_range(-0.12, 0.12)
		await _laser(c, angle)
		await (Engine.get_main_loop() as SceneTree).create_timer(randf_range(laser_gap.x, laser_gap.y), false).timeout


# Red pixel lines out of the copy's eyes: a faint flickering one first, then it fires
func _laser(c: Sprite2D, angle: float) -> void:
	if not is_instance_valid(c) or not is_instance_valid(_afterimages):
		return
	c.set_meta("firing", true)
	c.flip_h = cos(angle) < 0.0   # looks where it fires
	var px: float = absf(c.scale.x)   # one of his pixels, in the world
	var dir := Vector2.from_angle(angle)
	var length := 3200.0
	var starts: Array[Vector2] = []
	for e in EYES:
		starts.append(c.global_position + Vector2(-e.x if c.flip_h else e.x, e.y) * px)
	var warn := PixelLines.new()
	warn.setup(starts, dir, length, px, 1, Color(laser_color, 0.45))
	_afterimages.add_child(warn)
	var t := 0.0
	while t < laser_warning:
		if not is_instance_valid(warn) or state == BossState.DEAD:
			return
		warn.visible = int(t * 20.0) % 2 == 0
		if is_instance_valid(c):
			c.modulate.a = lerpf(afterimage_alpha, 0.95, t / laser_warning)   # lights up before it fires
		t += get_process_delta_time()
		await BossTargets.frame(Engine.get_main_loop())
	if is_instance_valid(warn):   # (may be gone already)
		warn.queue_free()
	if not is_instance_valid(_afterimages) or state == BossState.DEAD:
		return   # afterimages gone (he lost)
	# Fire
	var beam := PixelLines.new()
	beam.setup(starts, dir, length, px, laser_thickness, laser_color)
	_afterimages.add_child(beam)
	var hurt := Area2D.new()
	hurt.add_to_group("enemyattack")   # what hurts you
	hurt.monitoring = false
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(length, (absf(EYES[1].x - EYES[0].x) + laser_thickness * 2) * px)
	shape.shape = rect
	shape.position = Vector2(length * 0.5, 0)
	hurt.add_child(shape)
	hurt.rotation = angle
	hurt.global_position = (starts[0] + starts[1]) * 0.5
	beam.add_child(hurt)
	pass   # no sound for the laser eyes
	await (Engine.get_main_loop() as SceneTree).create_timer(laser_fire_time, false).timeout
	if is_instance_valid(beam):
		beam.queue_free()
	if is_instance_valid(c):
		c.modulate.a = afterimage_alpha
		c.set_meta("firing", false)


# Straight lines drawn in square pixels (his pixel size), so they look like pixel art
class PixelLines extends Node2D:
	var _starts: Array[Vector2] = []
	var _dir := Vector2.RIGHT
	var _length := 0.0
	var _px := 1.0
	var _thick := 1
	var _color := Color.RED

	func setup(starts: Array[Vector2], dir: Vector2, length: float, px: float, thick: int, color: Color) -> void:
		_starts = starts
		_dir = dir
		_length = length
		_px = maxf(px, 0.5)
		_thick = thick
		_color = color
		top_level = true   # draws in world space, on the world's pixel grid
		z_index = 5

	func _draw() -> void:
		var size := Vector2.ONE * _px * _thick
		var steps := int(_length / _px)
		for s in _starts:
			var last := Vector2.INF
			for i in steps:
				var p := s + _dir * (i * _px)
				var cell := (p / _px).floor() * _px   # snapped to the pixel grid: stair steps
				if cell != last:
					draw_rect(Rect2(cell, size), _color)
					last = cell


var _laser_player: AudioStreamPlayer

func _laser_sound() -> void:
	if _laser_player == null:
		_laser_player = AudioStreamPlayer.new()
		_laser_player.stream = load("res://Sounds/BossSFX/Fleetway & Kolossos/release.MP3")
		_laser_player.volume_db = -12.0
		_laser_player.max_polyphony = 4
		_laser_player.bus = &"SFX"
		add_child(_laser_player)
	_laser_player.play()


func _on_node_2d_phase_2() -> void:

	if dying or state == BossState.DEAD:
		return

	phase2 = true
	
	$AudioStreamPlayer2.play()
	state = BossState.FLY
	
	# Set the Boss HP bar to now reflect Fleetway
	set_new_boss.emit(self, "Fleetway")
	start_afterimages()   # straight away, and they stay
	
# FLASH / HIT

func flash_sprite(duration: float = 0.1):

	sprite_mat.set_shader_parameter("flash_amount", 1.0)

	await get_tree().create_timer(duration, false).timeout

	sprite_mat.set_shader_parameter("flash_amount", 0.0)

	$hitsfx.play()

	health -= Test.boss_damage

	if health <= 0 and not dying:
		start_death()

func _on_hitbox_area_entered(area: Area2D):

	if dying or state == BossState.DEAD:
		return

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

		if is_instance_valid(area) and is_instance_valid(area.get_parent()):
			if "can_stomp" in area.get_parent():   # not every attack belongs to a character (Amy's hammer pound)
				area.get_parent().can_stomp = true
				area.get_parent().bounce = 0

# DEATH
func start_death():

	if dying:
		return
		
	GlobalCanvasLayer.tricks += 10
	$AudioStreamPlayer2.stop()
	dying = true
	attacking = false
	state = BossState.DEAD
	if is_instance_valid(_afterimages):
		_afterimages.queue_free()   # copies and lasers go with him
	anim.play("death")
	get_parent().get_node("TextureRect/AnimationPlayer").play("end")
	# Slow motion
	Engine.time_scale = 0.25

	await get_tree().create_timer(0.35, true).timeout

	Engine.time_scale = 1.0

	# Launch body
	death_velocity.y = -600
	death_velocity.x = randf_range(-150, 150)
