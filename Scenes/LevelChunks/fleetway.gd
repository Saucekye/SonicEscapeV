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

# AFTERIMAGE LASERS (phase 2): see-through copies of him spread round the arena and fire lasers for a while
@export var afterimage_texture: Texture2D = preload("res://Sprites/Boss/Kolossos & Fleetway/fleetway_afterimage.png")
@export var afterimage_count := 5          ## how many copies
@export var afterimage_alpha := 0.45       ## how see-through they are
@export var afterimage_spread := 430.0     ## how far from the middle of the arena they sit
@export var laser_attack_time := 7.0       ## how long they keep firing
@export var laser_warning := 0.5           ## the thin line before each laser fires
@export var laser_fire_time := 0.3         ## how long each laser stays on
@export var laser_gap := Vector2(0.6, 1.3) ## rest between one copy's lasers (min, max)
@export_range(0.0, 1.0) var laser_aimed := 0.5   ## share of lasers aimed at you, the rest anywhere
@export var laser_width := 30.0
@export var laser_color := Color(1.0, 0.2, 0.1)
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
			await BossTargets.frame(get_tree())
			continue
			
		if phase2:
			await get_tree().create_timer(randf_range(1.0, 2.0), false).timeout
		else:
			await get_tree().create_timer(randf_range(3.0, 5.0), false).timeout

		if state == BossState.DEAD:
			break

		if phase2:
			state = BossState.FLY
			await get_tree().create_timer(2.0, false).timeout
			
		if state == BossState.IDLE or state == BossState.FLY:
			
			if phase2:
						
				match randi() % 3:
					0:
						await do_beam_attack()
					1:
						await do_chase_attack()
					2:
						await do_afterimage_lasers()
						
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
		await BossTargets.frame(get_tree())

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

		await BossTargets.frame(get_tree())
		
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
func do_afterimage_lasers():
	if dying or state == BossState.DEAD or not phase2 or attacking:
		return
	attacking = true
	state = BossState.ATTACK
	_afterimages = Node2D.new()
	_afterimages.name = "FleetwayAfterimages"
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
		_afterimages.add_child(c)
		copies.append(c)
		# They fly out of him to their spots
		var tw := c.create_tween().set_parallel()
		tw.tween_property(c, "global_position", spot, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(c, "modulate:a", afterimage_alpha, 0.35)
	flash_lite()
	await get_tree().create_timer(0.4, false).timeout
	var t_end := Time.get_ticks_msec() + int(laser_attack_time * 1000.0)
	for c in copies:
		_copy_fire_loop(c, t_end)
	# Wait it out (the copies animate and face you meanwhile)
	while Time.get_ticks_msec() < t_end + int((laser_warning + laser_fire_time) * 1000.0):
		if state == BossState.DEAD or not is_instance_valid(_afterimages):
			return
		var p := _get_current_player()
		for c in copies:
			if is_instance_valid(c):
				c.frame = (Time.get_ticks_msec() / 100 + c.get_index()) % 4
				if p:
					c.flip_h = p.global_position.x < c.global_position.x
		await BossTargets.frame(get_tree())
	# Gone again
	if is_instance_valid(_afterimages):
		var box := _afterimages
		var tw := box.create_tween()
		tw.tween_property(box, "modulate:a", 0.0, 0.3)
		tw.tween_callback(box.queue_free)
	_afterimages = null
	attacking = false
	if state != BossState.DEAD:
		state = BossState.FLY
		anim.play("idle")


func flash_lite() -> void:
	sprite_mat.set_shader_parameter("flash_amount", 0.6)
	await get_tree().create_timer(0.1, false).timeout
	sprite_mat.set_shader_parameter("flash_amount", 0.0)


# One copy: warn, fire, rest, again, till the time's up
func _copy_fire_loop(c: Sprite2D, t_end: int) -> void:
	await get_tree().create_timer(randf_range(0.0, 1.0), false).timeout   # not all at once
	while is_instance_valid(c) and Time.get_ticks_msec() < t_end and state != BossState.DEAD:
		var p := _get_current_player()
		var angle := randf() * TAU
		if p and randf() < laser_aimed:
			angle = (p.global_position - c.global_position).angle() + randf_range(-0.12, 0.12)
		await _laser(c, angle)
		await get_tree().create_timer(randf_range(laser_gap.x, laser_gap.y), false).timeout


func _laser(c: Sprite2D, angle: float) -> void:
	if not is_instance_valid(c) or not is_instance_valid(_afterimages):
		return
	var length := 3200.0
	var beam := Node2D.new()
	beam.global_position = c.global_position
	beam.rotation = angle
	_afterimages.add_child(beam)
	# Warning: a thin flickering line
	var warn := Line2D.new()
	warn.points = PackedVector2Array([Vector2.ZERO, Vector2(length, 0)])
	warn.width = 3.0
	warn.default_color = Color(laser_color, 0.7)
	beam.add_child(warn)
	var t := 0.0
	while t < laser_warning:
		if not is_instance_valid(beam) or state == BossState.DEAD:
			return
		warn.visible = int(t * 20.0) % 2 == 0
		c.modulate.a = lerpf(afterimage_alpha, 0.95, t / laser_warning)   # lights up before it fires
		t += get_process_delta_time()
		await BossTargets.frame(get_tree())
	warn.queue_free()
	# Fire
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var glow := Line2D.new()
	glow.points = warn.points
	glow.width = laser_width
	glow.default_color = Color(laser_color, 0.8)
	glow.begin_cap_mode = Line2D.LINE_CAP_ROUND
	glow.material = add
	beam.add_child(glow)
	var core := Line2D.new()
	core.points = warn.points
	core.width = laser_width * 0.35
	core.default_color = Color(1, 0.95, 0.75)
	core.begin_cap_mode = Line2D.LINE_CAP_ROUND
	beam.add_child(core)
	var hurt := Area2D.new()
	hurt.add_to_group("enemyattack")   # what hurts you
	hurt.monitoring = false
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(length, laser_width * 0.6)
	shape.shape = rect
	shape.position = Vector2(length * 0.5, 0)
	hurt.add_child(shape)
	beam.add_child(hurt)
	_laser_sound()
	var tw := beam.create_tween()
	tw.tween_property(beam, "scale:y", 1.0, laser_fire_time * 0.7).from(1.6)
	tw.tween_property(beam, "modulate:a", 0.0, laser_fire_time * 0.3)
	await tw.finished
	if is_instance_valid(beam):
		beam.queue_free()
	if is_instance_valid(c):
		c.modulate.a = afterimage_alpha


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
