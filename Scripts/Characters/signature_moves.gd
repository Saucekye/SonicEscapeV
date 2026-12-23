extends Node
# Small moves that fit the character (Knuckles' drill is in Knuckles/drill.gd)
# Amy: her stomp is a hammer pound: it knocks out everything round her and she bounces up high
# Blaze: boosting leaves a trail of fire on the ground that burns enemies

@export var hammer_radius := 300.0     ## Amy: how far the hammer pound reaches
@export var hammer_bounce := 1350.0    ## Amy: how high she bounces off it
@export var fire_every := 0.09         ## Blaze: seconds between flames while boosting
@export var fire_time := 0.9           ## Blaze: how long each flame burns
@export var fire_radius := 30.0        ## Blaze: each flame's reach

const FLAME := preload("res://Sprites/Effects/Pack/flame.png")
const HEARTS := preload("res://Sprites/Effects/Pack/hearts.png")

var player: CharacterBody2D
var id := ""
var _stomp_air := false
var _fire_t := 0.0


func _ready() -> void:
	player = get_parent() as CharacterBody2D
	id = str(player.get_meta("character_id", player.get("character_id")))
	if not player.get("is_player") or not id in ["Amy", "Blaze"]:
		set_physics_process(false)


func _physics_process(delta: float) -> void:
	if player.is_player_dead or not player.is_visible_in_tree():
		return
	var floor: bool = player.is_on_floor()
	match id:
		"Amy":
			if not floor and player.ap.current_animation == "stomp":
				_stomp_air = true
			elif floor and _stomp_air:
				_stomp_air = false
				_hammer_pound()
			elif not floor:
				_stomp_air = false
		"Blaze":
			if floor and player.is_boosting:
				_fire_t -= delta
				if _fire_t <= 0.0:
					_fire_t = fire_every
					_flame(player.sprite.global_position + Vector2(0, 24.0) * _px())


func _px() -> float:
	return absf(player.sprite.global_scale.y)


# A short-lived attack area (enemies and bosses take it like any hit)
func _attack(at: Vector2, radius: float, time: float) -> Area2D:
	var hit := Area2D.new()
	hit.add_to_group("Playerattack")
	hit.collision_layer = 0xFF
	hit.collision_mask = 0xFF
	var shape := CollisionShape2D.new()
	var c := CircleShape2D.new()
	c.radius = radius
	shape.shape = c
	hit.add_child(shape)
	player.get_parent().add_child(hit)
	hit.global_position = at
	get_tree().create_timer(time).timeout.connect(func():
		if is_instance_valid(hit):
			hit.queue_free())
	return hit


# --- Amy ---

func _hammer_pound() -> void:
	var feet: Vector2 = player.sprite.global_position + Vector2(0, 24.0) * _px()
	_attack(feet + Vector2(0, -20), hammer_radius, 0.15)
	player.motion.y = -hammer_bounce
	player.velocity.y = -hammer_bounce
	player.next_bounce = false
	# A ring of hearts out along the floor
	for i in 6:
		var s := Sprite2D.new()
		s.texture = HEARTS
		s.hframes = 23
		s.frame = 9
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.z_index = player.z_index + 1
		s.scale = Vector2.ONE * _px()
		player.get_parent().add_child(s)
		s.global_position = feet + Vector2(0, -10) * _px()
		var dir := Vector2.from_angle(PI + PI * (i + 0.5) / 6.0)
		var tw := s.create_tween().set_parallel()
		tw.tween_property(s, "global_position", s.global_position + dir * hammer_radius, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(s, "modulate:a", 0.0, 0.2).set_delay(0.2)
		tw.chain().tween_callback(s.queue_free)


# --- Blaze ---

func _flame(at: Vector2) -> void:
	var s := Sprite2D.new()
	s.texture = FLAME
	s.hframes = 15
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.centered = false
	s.offset = Vector2(-24, -64)
	s.z_index = player.z_index - 1
	s.scale = Vector2.ONE * _px()
	s.flip_h = randf() < 0.5
	player.get_parent().add_child(s)
	s.global_position = at
	s.frame = randi() % 15
	var tw := s.create_tween()
	tw.set_loops(int(fire_time * 15.0))
	tw.tween_callback(func(): s.frame = (s.frame + 1) % 15)
	tw.tween_interval(1.0 / 22.0)
	var fade := s.create_tween()
	fade.tween_property(s, "modulate:a", 0.0, 0.3).set_delay(fire_time - 0.3)
	fade.tween_callback(s.queue_free)
	_attack(at + Vector2(0, -fire_radius), fire_radius, fire_time)
