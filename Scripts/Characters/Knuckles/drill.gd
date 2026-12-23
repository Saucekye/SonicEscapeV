extends Node
# Knuckles digs, holding airspin: stomp into the ground holding it, down + airspin on the ground, or a
# sideways airspin into a wall, and he drills through it, steering freely with the directions (like
# Pepper Grinder). Once he's in you can let go of airspin. Come out of the dirt and he launches out.
# Jump steers him up and out.

@export var speed := 1250.0          ## drilling speed
@export var turn := 7.0              ## how fast he turns toward the way you hold (radians a second)
@export var exit_boost := 1.25       ## launch speed out of the dirt, times the drilling speed
@export var min_exit_up := 750.0     ## always pops up at least this fast
@export var max_depth := 900.0       ## how deep below where he went in (then he turns back up)
@export var max_time := 7.0          ## seconds before he heads up and out by himself
@export var shake := 6.0             ## screen shake going in / coming out
@export var drain := 14.0            ## meter a second while drilling (runs out: he heads up and out)
@export var min_meter := 50.0        ## meter you need to start digging (it burns while he digs: empty, he heads up and out)

const DIG_SOUND := preload("res://Sounds/SonicSFX/rail_grind.wav")
const IN_SOUND := preload("res://Sounds/SonicSFX/Spiked.wav")
const OUT_SOUND := preload("res://Sounds/SonicSFX/Break Speed.wav")
const DUST_RING := preload("res://Sprites/Effects/Pack/dust_ring.png")
const DIRT := [Color(0.42, 0.3, 0.2), Color(0.55, 0.4, 0.26), Color(0.33, 0.24, 0.17)]

var player: CharacterBody2D
var active := false
var heading := Vector2.DOWN
var _speed := 0.0
var _mask := 0
var _start_y := 0.0
var _time := 0.0
var _trail_t := 0.0
var _chunk_t := 0.0
var _stomp_air := false
var _inside := false
var _last_stamp := Vector2.INF
var _hum: AudioStreamPlayer2D
static var _hole_tex: Texture2D
static var _rim_tex: Texture2D
const HOLE_R := 13        # tunnel radius, in Knuckles' pixels


func _ready() -> void:
	player = get_parent() as CharacterBody2D
	_hum = AudioStreamPlayer2D.new()
	_hum.stream = DIG_SOUND
	_hum.pitch_scale = 0.6
	_hum.volume_db = -6.0
	_hum.bus = "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	player.add_child.call_deferred(_hum)
	if _hole_tex == null:
		_hole_tex = _disc(HOLE_R, Color(0.11, 0.07, 0.05))
		_rim_tex = _disc(HOLE_R + 1, Color(0.3, 0.2, 0.13))


# A flat pixel disc
static func _disc(r: int, c: Color) -> Texture2D:
	var img := Image.create(r * 2, r * 2, false, Image.FORMAT_RGBA8)
	for y in r * 2:
		for x in r * 2:
			if Vector2(x + 0.5 - r, y + 0.5 - r).length() <= r:
				img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


# --- Checked after the player's own physics each frame ---

func after_physics() -> void:
	if not player.is_player or player.is_player_dead or player.get("grinding") or player.get("is_super"):
		_stomp_air = false
		return
	var floor: bool = player.is_on_floor()
	var stomping: bool = player.ap.current_animation == "stomp"
	if not floor and stomping:
		_stomp_air = true
	elif floor and _stomp_air:
		_stomp_air = false
		if player.inp_pressed("airspin"):   # holding airspin as the stomp lands
			_try_start(Vector2.DOWN)
	elif not floor:
		_stomp_air = false
	# On the ground: down + airspin digs straight in
	if floor and player.inp_pressed("ui_down") and player.inp_just_pressed("airspin"):
		var facing := -1.0 if player.sprite.flip_h else 1.0
		_try_start(Vector2(facing * 0.5, 1.0).normalized())
	# A sideways airspin into a wall, still holding it: straight into the wall
	elif not floor and player.ap.current_animation == "airspin" and player.inp_pressed("airspin") and player.is_on_wall():
		var side := -1.0 if player.sprite.flip_h else 1.0
		_try_start(Vector2(side, 0.0))


func _solid(at: Vector2) -> bool:
	var q := PhysicsPointQueryParameters2D.new()
	q.position = at
	q.collision_mask = _mask if active else player.collision_mask
	for r in player.get_world_2d().direct_space_state.intersect_point(q, 4):
		if r.collider is TileMapLayer or r.collider is StaticBody2D:
			return true
	return false


func _feet() -> Vector2:
	return player.sprite.global_position + Vector2(0, 24.0) * absf(player.sprite.global_scale.y)


# Not in rest areas or boss fights (too strong there)
static func allowed() -> bool:
	return not Test.in_rest_area and Pause.current_scene != "Boss" and not (Test.level > 0 and Test.level % 4 == 0)


func _try_start(dir: Vector2) -> void:
	if not allowed():
		return
	var px := absf(player.sprite.global_scale.y)
	var into: Vector2 = _feet() + Vector2(0, 16) if dir.y > 0.5 else player.sprite.global_position + dir * 34.0 * px
	if active or not _solid(into):
		return   # nothing to dig into (a thin platform edge, a bridge...)
	if player.my_meter < Test.meter_cost(min_meter, player):
		return   # not enough meter
	active = true
	heading = dir
	_speed = speed
	_time = 0.0
	_inside = false
	_mask = player.collision_mask
	_start_y = player.global_position.y
	player.collision_mask = 0          # straight through the ground
	player.is_boosting = false
	player.next_bounce = false
	player.bounce = 0
	player.ball = true
	player.motion = Vector2.ZERO
	player.velocity = Vector2.ZERO
	player.trail.visible = false   # just the tunnel underground
	_last_stamp = Vector2.INF
	player.ap.play("airspin")
	_play(IN_SOUND, 0.8)
	_hum.play()
	_burst(_feet(), 1.6)
	_shake(shake)


# --- While digging, instead of the player's own physics ---

func step(delta: float) -> void:
	_time += delta
	# Where you're holding
	var want := Vector2(
		float(player.inp_pressed("ui_right")) - float(player.inp_pressed("ui_left")),
		float(player.inp_pressed("ui_down")) - float(player.inp_pressed("ui_up")))
	if player.inp_pressed("ui_accept"):
		want = Vector2(want.x * 0.4, -1.0)   # jump: up and out
	player.my_meter = maxf(player.my_meter - drain * delta, 0.0)   # drilling burns meter
	var deep: bool = player.global_position.y - _start_y > max_depth or player.global_position.y > Test.pit_y - 400.0
	if _time > max_time or deep or player.my_meter <= 0.0:
		want = Vector2(heading.x * 0.3, -1.0)
	if want != Vector2.ZERO:
		var a := heading.angle()
		var to := want.normalized().angle()
		heading = Vector2.from_angle(rotate_toward(a, to, turn * delta))
	_speed = move_toward(_speed, speed, 3000.0 * delta)
	player.global_position += heading * _speed * delta
	player.motion = heading * _speed
	player.velocity = player.motion
	# Looks: his airspin, pointed the way he goes (quarter turns only: clean pixels)
	var left := heading.x < -0.01
	player.sprite.flip_h = left
	player.sprite.rotation = snappedf(heading.angle() - (PI if left else 0.0), PI / 2.0)
	if player.ap.current_animation != "airspin":
		player.ap.play("airspin")
	_hum.pitch_scale = 0.5 + 0.3 * (_speed / speed)
	_tunnel(delta)
	# Out of the dirt: launch (once he's been under)
	if _solid(player.sprite.global_position):
		_inside = true
	elif _inside or _time > 0.35:
		_exit()


func _exit() -> void:
	active = false
	_hum.stop()
	# clear of the ground before it's solid again
	var space := player.get_world_2d().direct_space_state
	var shape_node := player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node and shape_node.shape:
		var q := PhysicsShapeQueryParameters2D.new()
		q.shape = shape_node.shape
		q.collision_mask = _mask
		for i in 24:
			q.transform = shape_node.global_transform
			if space.intersect_shape(q, 1).is_empty():
				break
			player.global_position += heading * 6.0
	player.collision_mask = _mask
	player.sprite.rotation = 0.0
	var out := heading * _speed * exit_boost
	if heading.y < 0.2:
		out.y = minf(out.y, -min_exit_up)   # always a good hop out
	player.motion = out
	player.velocity = out
	player.ball = true
	player.falling = true
	player.has_jumped = true
	player.can_stomp = true
	player.can_dash = true
	player.ap.play("jump")
	player.trail.visible = true
	_play(OUT_SOUND, 1.0)
	_burst(player.sprite.global_position, 1.3)
	_shake(shake)


# --- Looks ---

func _tunnel(delta: float) -> void:
	var world := player.get_parent()
	var px := absf(player.sprite.global_scale.y)
	# a stamp every few pixels travelled, so the tunnel is one clean piece
	var here := _snap(player.sprite.global_position)
	if _last_stamp.distance_to(here) >= px * 4.0:
		_last_stamp = here
		var at := here
		for layer in [[_rim_tex, -2], [_hole_tex, -1]]:
			var h := Sprite2D.new()
			h.texture = layer[0]
			h.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			h.scale = Vector2.ONE * px
			h.z_index = player.z_index + layer[1]
			world.add_child(h)
			h.global_position = at
			var tw := h.create_tween()
			tw.tween_interval(1.6)
			tw.tween_callback(h.queue_free)
	_chunk_t -= delta
	if _chunk_t <= 0.0:
		_chunk_t = 0.05
		_chunks(player.sprite.global_position, 2, 0.35)


func _chunks(at: Vector2, count: int, life: float) -> void:
	var world := player.get_parent()
	var px := absf(player.sprite.global_scale.y)
	for i in count:
		var b := ColorRect.new()
		b.size = Vector2.ONE * (1 if randf() < 0.6 else 2) * px
		b.color = DIRT.pick_random()
		b.z_index = player.z_index + 1
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		world.add_child(b)
		b.global_position = _snap(at + Vector2(randi_range(-8, 8), randi_range(-8, 8)) * px)
		var away := (-heading.rotated(randf_range(-1.0, 1.0))) * randf_range(20, 50) * px
		var tw := b.create_tween()
		tw.tween_property(b, "global_position", b.global_position + away + Vector2(0, 10) * px, life).set_ease(Tween.EASE_OUT)
		tw.tween_callback(b.queue_free)


func _burst(at: Vector2, size: float) -> void:
	var world := player.get_parent()
	var px := absf(player.sprite.global_scale.y)
	var s := Sprite2D.new()
	s.texture = DUST_RING
	s.hframes = 10
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.z_index = player.z_index + 1
	world.add_child(s)
	s.global_position = at
	s.scale = Vector2.ONE * px
	var tw := s.create_tween()
	for f in 10:
		tw.tween_callback(s.set.bind("frame", f))
		tw.tween_interval(1.0 / 27.0)
	tw.tween_callback(s.queue_free)
	_chunks(at, 14, 0.6)


func _snap(at: Vector2) -> Vector2:
	var px := absf(player.sprite.global_scale.y)
	return (at / px).round() * px


func _shake(k: float) -> void:
	preload("res://Scripts/Effects/storm_fx.gd").shake(player, k, 0.25)


func _play(s: AudioStream, pitch: float) -> void:
	var sfx: AudioStreamPlayer2D = player.get("sfx")
	if sfx:
		sfx.stream = s
		sfx.pitch_scale = pitch
		sfx.play()
