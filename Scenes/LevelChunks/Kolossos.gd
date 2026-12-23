extends Node2D

enum BossState {INTRO, IDLE, ATTACK, DEAD}

var state = BossState.INTRO
var max_health: int 
var health: int
var active_player: Node2D
var dying = false
var attacking = false

# Determine if defeating Kolossos can end the floor
# Only set to true from Fleetway sending a signal after being defeated first
var can_end_floor : bool = false

# SPIKE RAIN: he points, giant spikes line up above the arena, slam down and stop just over the floor,
# then go back up. Stay on the ground (don't jump) and they miss you
@export var point_texture: Texture2D = preload("res://Sprites/Boss/Kolossos & Fleetway/kolossos_point.png")
@export var spike_texture: Texture2D = preload("res://Sprites/Boss/Kolossos & Fleetway/kolossos_spike.png")
@export_range(0.0, 1.0) var spike_chance := 0.4   ## chance an attack is the spikes instead of the charge
@export var spike_spacing := 150.0   ## gap between spikes across the arena
@export var spike_scale := 1.7       ## spike size
@export var spike_peek := 110.0      ## how far they poke into view while getting ready
@export var spike_prep := 1.0        ## how long they shake up top before coming down
@export var spike_drop_time := 0.14  ## how fast they come down
@export var spike_stay := 0.7        ## how long they stay down
@export var spike_rise_time := 0.5   ## how long they take to go back up
@export var spike_floor_gap := 75.0  ## tips stop this far above the floor: standing is safe, jumping isn't
@export var point_frame_time := 0.07
var point_sprite: Sprite2D
var _spikes: Node2D

## Extra health on top of the usual (1.3 = 30% more)
@export var health_boost := 1.3

signal phase2
# Signal to emit to the boss hp bar UI element
signal update_health_bar(boss_health : int, boss_max_health : int)

@onready var anim = $Sprite2D/AnimationPlayer2
@onready var sprite = $Sprite2D
@onready var sprite_mat = $Sprite2D.material as ShaderMaterial

@onready var marker_left: Node2D = get_parent().get_node("Marker2D")
@onready var marker_right: Node2D = get_parent().get_node("Marker2D2")

# Death physics
var death_velocity := Vector2.ZERO
var gravity := 900

# READY

func _ready():
	randomize()
	var bg = preload("res://Scripts/Level/flesh_background.gd").new()   # a flesh wall and a metal floor
	bg.arena = get_parent()
	get_parent().add_child.call_deferred(bg)
	max_health = Test.boss_health(int(round(min(75, max(10, Test.boss_floor() * 2))/2 * health_boost)))
	health = max_health
	point_sprite = Sprite2D.new()
	point_sprite.name = "PointSprite"
	point_sprite.texture = point_texture
	point_sprite.hframes = 9
	point_sprite.position = sprite.position
	point_sprite.scale = sprite.scale
	point_sprite.material = sprite.material   # flashes when hit like the rest of him
	point_sprite.visible = false
	add_child(point_sprite)
# PROCESS

func _process(delta):

	if state == BossState.DEAD:

		death_velocity.y += gravity * delta
		global_position += death_velocity * delta

		sprite.rotation += 8 * delta

		if global_position.y > 1500:
			if can_end_floor:
				emit_signal("end")
			queue_free()

# --------------------------------------------------
# PLAYER DETECTION → START
# --------------------------------------------------

func _on_area_2d_area_entered(area: Area2D):

	if area.is_in_group("Player") and state == BossState.INTRO:

		active_player = area.get_parent()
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
	
	GlobalSignals.disable_boss_ui.emit(false)

	start_attack_loop()

# ATTACK LOOP

func start_attack_loop():

	while state != BossState.DEAD:

		# Wait until boss is idle
		if state != BossState.IDLE:
			await BossTargets.frame(Engine.get_main_loop())
			continue

		# Delay before attack
		await (Engine.get_main_loop() as SceneTree).create_timer(randf_range(1.0, 2.0), false).timeout

		if state == BossState.DEAD:
			break

		# Double-check still idle
		if state == BossState.IDLE:
			if randf() < spike_chance:
				await do_spike_rain()
			else:
				await do_charge()

# CHARGE ATTACK

func do_charge():

	if attacking:
		return

	attacking = true
	state = BossState.ATTACK

	# Pick closest marker
	var dist_left = global_position.distance_to(marker_left.global_position)
	var dist_right = global_position.distance_to(marker_right.global_position)

	var from_marker = marker_left if dist_left <= dist_right else marker_right
	var to_marker = marker_right if dist_left <= dist_right else marker_left

	# Teleport to start
	global_position = from_marker.global_position

	# Face direction
	sprite.flip_h = from_marker == marker_right

	# Wind-up
	anim.play("attack1")
	await anim.animation_finished

	if state == BossState.DEAD:
		return

	# Charge
	anim.play("attack1to")

	var tween = create_tween()
	tween.tween_property(self, "global_position:x", to_marker.global_position.x, 1)
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_OUT)

	await tween.finished

	if state == BossState.DEAD:
		return

	# Recovery
	anim.play("attack1toend")
	await anim.animation_finished

	if state == BossState.DEAD:
		return

	attacking = false
	state = BossState.IDLE
	anim.play("idle")

# SPIKE RAIN

func do_spike_rain():
	if attacking:
		return
	attacking = true
	state = BossState.ATTACK
	anim.stop()
	# He points
	var p := BossTargets.pick(self) as Node2D
	point_sprite.flip_h = p != null and p.global_position.x < global_position.x
	sprite.visible = false
	point_sprite.visible = true
	for f in 9:
		point_sprite.frame = f
		await get_tree().create_timer(point_frame_time, false).timeout
		if state == BossState.DEAD:
			_spikes_gone()
			return
	# Spikes line up above the screen, across the whole arena
	var cam := get_viewport().get_camera_2d()
	var center := cam.get_screen_center_position() if cam else global_position
	var half := get_viewport().get_visible_rect().size * 0.5 / (cam.zoom if cam else Vector2.ONE)
	var top := center.y - half.y
	var floor_y: float = get_parent().get_node("Start").global_position.y
	var length: float = spike_texture.get_height() * spike_scale
	var width: float = spike_texture.get_width() * spike_scale
	_spikes = Node2D.new()
	_spikes.name = "KolossosSpikes"
	get_parent().add_child(_spikes)
	var fleet := get_parent().get_node_or_null("Fleetway")
	if fleet:
		get_parent().move_child(_spikes, fleet.get_index())   # drawn behind Fleetway, so he's never hidden
		_spikes.z_index = fleet.z_index
	var count := int(ceil(half.x * 2.0 / spike_spacing)) + 1
	var left := center.x - (count - 1) * spike_spacing * 0.5
	var spikes: Array[Node2D] = []
	for i in count:
		var sp := Node2D.new()
		var img := Sprite2D.new()
		img.texture = spike_texture
		img.scale = Vector2(spike_scale, spike_scale)
		img.offset.y = -spike_texture.get_height() * 0.5   # its tip on the spike's own origin
		sp.add_child(img)
		var hurt := Area2D.new()
		hurt.add_to_group("enemyattack")   # what hurts you
		hurt.monitoring = false
		hurt.monitorable = false
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(spike_spacing, length * 0.95)   # no gaps to jump through between them
		shape.shape = rect
		shape.position = Vector2(0, -length * 0.5)
		hurt.add_child(shape)
		sp.add_child(hurt)
		sp.global_position = Vector2(left + i * spike_spacing + randf_range(-20, 20), top - 10.0)   # tip just out of sight
		_spikes.add_child(sp)
		spikes.append(sp)
	pass   # no sound for the spikes (_spike_sound("res://Sounds/BossSFX/Fleetway & Kolossos/charge up.MP3", -10.0))
	# Poke into view and shake
	var tw := _spikes.create_tween().set_parallel()
	for sp in spikes:
		tw.tween_property(sp, "global_position:y", top + spike_peek, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tw.finished
	var t := 0.0
	while t < spike_prep - 0.3:
		if state == BossState.DEAD or not is_instance_valid(_spikes):
			_spikes_gone()
			return
		for sp in spikes:
			sp.get_child(0).position.x = randf_range(-3.0, 3.0)
		t += get_process_delta_time()
		await BossTargets.frame(Engine.get_main_loop())
	# Down they come, stopping just over the floor
	for sp in spikes:
		sp.get_child(0).position.x = 0.0
		sp.get_child(1).monitorable = true
	tw = _spikes.create_tween().set_parallel()
	for sp in spikes:
		tw.tween_property(sp, "global_position:y", floor_y - spike_floor_gap, spike_drop_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw.finished
	if state == BossState.DEAD or not is_instance_valid(_spikes):
		_spikes_gone()
		return
	pass   # no sound for the spikes (_spike_sound("res://Sounds/BossSFX/Fleetway & Kolossos/release.MP3", -6.0))
	await (Engine.get_main_loop() as SceneTree).create_timer(spike_stay, false).timeout
	if state == BossState.DEAD or not is_instance_valid(_spikes):
		_spikes_gone()
		return
	# And back up, while his arm comes back down (the point played backwards) into his idle
	tw = _spikes.create_tween().set_parallel()
	for sp in spikes:
		tw.tween_property(sp, "global_position:y", top - 20.0, spike_rise_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var back := spike_rise_time / 9.0
	for f in range(8, -1, -1):
		point_sprite.frame = f
		await (Engine.get_main_loop() as SceneTree).create_timer(back, false).timeout
		if state == BossState.DEAD:
			_spikes_gone()
			return
	if tw.is_valid() and tw.is_running():
		await tw.finished
	_spikes_gone()
	if state == BossState.DEAD:
		return
	attacking = false
	state = BossState.IDLE
	anim.play("idle")


func _spikes_gone() -> void:
	if is_instance_valid(_spikes):
		_spikes.queue_free()
	_spikes = null
	if point_sprite:
		point_sprite.visible = false
	sprite.visible = true


var _spike_player: AudioStreamPlayer

func _spike_sound(path: String, db: float) -> void:
	if _spike_player == null:
		_spike_player = AudioStreamPlayer.new()
		_spike_player.bus = &"SFX"
		add_child(_spike_player)
	_spike_player.stream = load(path)
	_spike_player.volume_db = db
	_spike_player.play()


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

	if state == BossState.DEAD:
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
	dying = true
	attacking = false
	state = BossState.DEAD
	_spikes_gone()
	emit_signal("phase2")

	anim.play("death")
	get_parent().get_node("TextureRect/AnimationPlayer").play("end")
	# Slow motion
	Engine.time_scale = 0.25

	await get_tree().create_timer(0.35, true).timeout

	Engine.time_scale = 1.0

	# Launch body
	death_velocity.y = -600
	death_velocity.x = randf_range(-150, 150)


func _on_fleetway_early_fleetway_defeat() -> void:
	can_end_floor = true
