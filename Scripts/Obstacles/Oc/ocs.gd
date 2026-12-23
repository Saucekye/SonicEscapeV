extends CharacterBody2D

const GROUNDED := preload("res://Scripts/Obstacles/grounded_sprite.gd")

@export var textures : Array[Texture2D]
@export var item_labels : Array[String]   # same order/index as textures

# Physics variables
var gravity = ProjectSettings.get_setting("physics/2d/default_gravity")
var bounce_factor = 0.0
var wall_bounce_factor = 0.8

var friction = 0.99
var min_bounce_velocity = 50

# Speed control
var speed_multiplier = 1.8

# State
var is_being_held = false
# Online: she was picked up on this machine
var _held_local := false
var _released_local := false
var _stuck := 0.0
var _z_before := 0
var has_touched_surface = false
var can_be_picked_up = false

# Spin
var is_spinning = false
var spin_speed = 0.0
var max_spin_speed = 35.0
var spin_decay_ground = 0.95

# Idle
var idle_timer = 0.0
var is_in_idle_state = false
var idle_variant := ""

# Upright
var upright_speed = 12.0
var upright_threshold = 0.1

# Facing
var current_player: Node2D = null


func _ready():
	var ocs: Array = Content.data().ocs.filter(func(e): return e != null and e.picture != null)
	if Test.playtest_look:
		ocs = ocs.filter(func(e): return e.picture == Test.playtest_look)   # the Sonic Escape panel's Play
	if not ocs.is_empty():
		var entry: OcEntry = ocs[Net.shared_rng("oc").randi_range(0, ocs.size() - 1)]
		$Sprite2D.texture = entry.picture
		$Sprite2D.scale = Vector2(0.011, 0.011) * entry.size
		$Label.text = entry.credit
	elif textures.size() > 0:
		var idx = Net.shared_rng("oc").randi_range(0, textures.size() - 1)
		$Sprite2D.texture = textures[idx]
		$Sprite2D.scale = Vector2(0.011, 0.011)
		$Label.text = item_labels[idx] if idx < item_labels.size() else ""

	$Label.visible = false
	$Sprite2D.flip_h = false   # never flipped: the way their artist drew them
	$Area2DFacePlayer.monitoring = false
	$Attackbox.monitorable = false
	$Attackbox.monitoring = false

# --------------------------------------------------
# GROUP CONTROL (ITEM ONLY WHEN THROWN)
# --------------------------------------------------

func set_item_group(active: bool) -> void:

	if active:
		if not is_in_group("item"):
			add_to_group("item")
	else:
		if is_in_group("item"):
			remove_from_group("item")


# Seconds of invincibility left after the OC appears
const SPAWN_SAFE_TIME := 2.0
var spawn_safe := SPAWN_SAFE_TIME
var knocked_off := false

func _physics_process(delta):
	if knocked_off:
		_fall_off_screen(delta)
		return
	if spawn_safe > 0.0:
		spawn_safe -= delta
		# Blink while invincible, in boss fights only
		if get_tree().get_first_node_in_group("boss_arena") != null:
			$Sprite2D.visible = spawn_safe <= 0.0 or int(spawn_safe * 12.0) % 2 == 0
	# Feet on the ground, like the playable characters
	GROUNDED.update(self, $Sprite2D, $CollisionShape2D, is_being_held)

	if is_being_held:
		$Label.visible = false
		_sit_on_shoulders()

		idle_timer = 0.0
		is_in_idle_state = false
		idle_variant = ""
		return

	# --------------------------------------------------
	# SPINNING (ITEM MODE ON)
	# --------------------------------------------------
	if is_spinning:

		set_item_group(true)

		rotation += spin_speed * delta * 1

		$Attackbox.monitorable = true
		$Attackbox.monitoring = true

		idle_timer = 0.0
		is_in_idle_state = false
		idle_variant = ""

		if has_touched_surface and (is_on_floor() or is_on_wall()):
			spin_speed *= spin_decay_ground

			if abs(spin_speed) < 0.5:
				is_spinning = false
				spin_speed = 0
				set_item_group(false)

	# AUTO-UPRIGHT
	if is_on_floor() and not is_spinning and has_touched_surface:
		if velocity.length() < upright_threshold * 100:
			var target_rot = 0.0
			var diff = fposmod(target_rot - rotation + PI, TAU) - PI
			rotation += diff * upright_speed * delta

			if abs(diff) < 0.1:
				rotation = 0

		$Attackbox.monitorable = false
		$Attackbox.monitoring = false

	# GRAVITY
	if not is_on_floor():
		velocity.y += gravity * delta
	else:
		if not has_touched_surface:
			has_touched_surface = true

		velocity.x = move_toward(
			velocity.x,
			0,
			abs(velocity.x) * (1.0 - friction) * delta * 120.0
		)

		if velocity.y > min_bounce_velocity:
			velocity.y = -velocity.y * bounce_factor
		else:
			velocity.y = 0

	# WALL BOUNCE
	if is_on_wall():
		if not has_touched_surface:
			has_touched_surface = true

		velocity.x = -velocity.x * wall_bounce_factor

	# MOVE
	var before := global_position
	move_and_slide()

	# Stuck in a wall or fell out of the level, she comes back to you
	if _in_ground() or (not is_on_floor() and global_position.distance_to(before) < 0.5):
		_stuck += delta
	else:
		_stuck = 0.0
	if (_stuck > 1.5 or global_position.y > Test.pit_y) and (not Net.online or Net.is_host):
		_come_back()

	# STOP CONDITION
	if is_on_floor() and has_touched_surface and abs(velocity.x) < 10 and abs(velocity.y) < 10:
		velocity = Vector2.ZERO
		is_spinning = false
		spin_speed = 0
		set_item_group(false)

	# IDLE SYSTEM
	var should_be_idle = (
		velocity == Vector2.ZERO and
		is_on_floor() and
		not is_spinning and
		has_touched_surface and
		abs(rotation) < 0.1
	)

	if should_be_idle:
		if not is_in_idle_state:
			$AnimationPlayer.play("wave")
			is_in_idle_state = true
			idle_timer = 0.0
		else:
			idle_timer += delta

			if idle_timer >= 4.0 and idle_variant == "":
				idle_variant = ["wave"].pick_random()
				$AnimationPlayer.play(idle_variant)
	else:
		idle_timer = 0.0
		is_in_idle_state = false
		idle_variant = ""

	# --------------------------------------------------
	# SPRITE FACES PLAYER (LABEL STAYS STATIC)
	# --------------------------------------------------
	pass   # (they don't turn to face you: always drawn the way their artist drew them)


func _in_ground() -> bool:
	var q := PhysicsPointQueryParameters2D.new()
	q.position = global_position
	q.exclude = [get_rid()]
	for hit in get_world_2d().direct_space_state.intersect_point(q, 4):
		if hit.collider is TileMapLayer:
			return true
	return false


func _come_back() -> void:
	var p := get_tree().get_first_node_in_group("active_player") as Node2D
	if p == null:
		return
	_stuck = 0.0
	global_position = p.global_position + Vector2(0, -80)
	velocity = Vector2.ZERO
	rotation = 0
	is_spinning = false
	spin_speed = 0
	set_item_group(false)
	Net.miku_event(self, "free")   # online, everyone sees her back


# --------------------------------------------------
# THROW (BECOMES ITEM HERE)
# --------------------------------------------------

func start_spinning(throw_direction: Vector2):
	if _released_local:
		_released_local = false
		Net.miku_event(self, "throw", {"vx": velocity.x, "vy": velocity.y, "dx": throw_direction.x, "dy": throw_direction.y})

	is_spinning = true
	has_touched_surface = false

	set_item_group(true) # 🔥 ITEM MODE ON

	var spin_x = throw_direction.x
	if abs(spin_x) < 0.05:
		spin_x = 0.25

	var spin_direction = sign(spin_x)

	spin_speed = max_spin_speed * spin_direction * speed_multiplier

	var angle_factor = abs(throw_direction.y)

	spin_speed *= (1.0 + angle_factor)

	velocity = throw_direction * 900 * speed_multiplier

# Carried, an OC sits on top of you like a carried Miku
const HELD_X := -0.04
const HELD_FEET := -0.45    # her feet, on top of your head, when it can't tell how tall you are
var _carrier: Node2D

func _sit_on_shoulders() -> void:
	var spr: Sprite2D = $Sprite2D
	if $AnimationPlayer.is_playing():
		$AnimationPlayer.stop(true)   # its poses would move the picture back up
	if spr.texture == null:
		return
	# Her feet (the lowest drawn row, not the bottom of the picture)
	var fh := spr.texture.get_height() / float(maxi(spr.vframes, 1))
	var feet := fh * 0.5
	var rows: Array = GROUNDED._rows(spr)
	if spr.frame < rows.size() and rows[spr.frame] >= 0:
		feet = float(rows[spr.frame] + 1) - fh * 0.5
	var down := (feet + spr.offset.y) * spr.global_scale.y   # centre to feet, in the world
	var head := _head_point()
	if head == Vector2.INF:
		spr.position = Vector2(HELD_X, HELD_FEET - down / maxf(global_scale.y, 0.001))
		return
	# On your head, and tipped with you on slopes, so she stays put on top
	var tilt := _carrier_tilt()
	spr.global_position = head - Vector2(0, down).rotated(tilt)
	spr.global_rotation = tilt


# The top of whoever's carrying her, turned with them on a slope
func _head_point() -> Vector2:
	var shape := _carrier.get_node_or_null("CollisionShape2D") as CollisionShape2D if is_instance_valid(_carrier) else null
	if shape == null or shape.shape == null:
		return Vector2.INF
	var top: float = shape.global_position.y - shape.shape.get_rect().size.y * 0.5 * absf(shape.global_scale.y)
	var up := _carrier.global_position.y - top
	return _carrier.global_position + Vector2(HELD_X * global_scale.x, -up).rotated(_carrier_tilt())


func _carrier_tilt() -> float:
	var s = _carrier.get("sprite") if is_instance_valid(_carrier) else null
	return s.global_rotation if s is Node2D else 0.0


# PICKUP

func disable_physics(by = null):
	if by != null:
		set_meta("by_p2", by.get("input_prefix") == "p2_")   # whose score she counts for

	is_being_held = true   # (the player only finds her by her pickup area now, so she always goes with them)
	_carrier = by
	_z_before = z_index
	if by != null and by is CanvasItem:
		z_index = by.z_index + 1   # in front of whoever's carrying her
	velocity = Vector2.ZERO
	is_spinning = false
	spin_speed = 0
	rotation = 0
	has_touched_surface = false

	set_item_group(false)

	if by != null and "my_meter" in by:
		by.my_meter += 25   # whoever picked her up
	else:
		Test.meter += 25
	_held_local = by != null and by.get("is_player") == true
	if _held_local:
		Net.miku_event(self, "held")   # online: the others see her with this player

# --------------------------------------------------
# DROP

func enable_physics():
	_released_local = _held_local
	if _held_local:
		_held_local = false
		Net.miku_event(self, "free")

	is_being_held = false
	z_index = _z_before
	has_touched_surface = false
	velocity = Vector2.ZERO
	is_spinning = false
	spin_speed = 0

	set_item_group(false)

	if Test.maxmeter > 100 + Test.meter_bonus:
		Test.maxmeter = 100 + Test.meter_bonus


func _on_area_2d_2_pickup_area_entered(area: Area2D) -> void:
	if area.is_in_group("Player"):
		$Label.visible = true
		can_be_picked_up = true


func _on_area_2d_2_pickup_area_exited(area: Area2D) -> void:
	if area.is_in_group("Player"):
		$Label.visible = false
		can_be_picked_up = false


func _on_area_2d_face_player_area_entered(area: Area2D) -> void:
	if area.is_in_group("Player"):
		current_player = area


func _on_area_2d_face_player_area_exited(area: Area2D) -> void:
	if area.is_in_group("Player"):
		current_player = null


# Hit while carrying her: she's knocked off and tumbles off the screen, like Miku
const KNOCK_SIDE := 320.0
const KNOCK_UP := -620.0
const KNOCK_GRAVITY := 1800.0

func knock_off(dir_x: float) -> void:
	if knocked_off or spawn_safe > 0.0:
		return
	knocked_off = true
	set_meta("lost", true)
	if dir_x == 0.0:
		dir_x = [-1.0, 1.0].pick_random()
	is_being_held = false
	is_spinning = false
	set_item_group(false)
	collision_layer = 0
	collision_mask = 0
	$CollisionShape2D.set_deferred("disabled", true)
	for a in [$Area2D2Pickup, $Area2DFacePlayer, $Attackbox]:
		a.set_deferred("monitoring", false)
		a.set_deferred("monitorable", false)
	$Label.visible = false
	z_index = 60
	velocity = Vector2(dir_x * KNOCK_SIDE, KNOCK_UP)
	spin_speed = dir_x * 14.0
	GlobalSignals.emit_signal("camerashake")
	get_tree().create_timer(3.0, false).timeout.connect(queue_free)


func _fall_off_screen(delta: float) -> void:
	velocity.y += KNOCK_GRAVITY * delta
	global_position += velocity * delta
	rotation += spin_speed * delta
