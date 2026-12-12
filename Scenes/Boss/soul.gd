extends CharacterBody2D

@onready var timer: Timer = $Timer
@onready var attackbox: Area2D = $Hitbox

@export var lifetime: float = 10.0

const PROJECTILE_SCALE: float = 3.0

@export var size := 1.25             ## heart and its hitbox, bigger than before
@export var show_arrow := true       ## little arrow over it so people know to hit it
@export var arrow_gap := 16.0        ## space between the heart and the arrow
@export var arrow_blink := 0.8       ## seconds per blink
var _arrow: Node2D

var current_player: Node2D
var start_speed: float = 650.0
var decelerration: float = 500.0
var base_speed: float = 350.0
var speed: float = start_speed

var direction: Vector2 = Vector2.ZERO
@onready var sprite_mat = $Sprite2D.material as ShaderMaterial

func _ready() -> void:
	scale *= size   # sprite and both hitboxes together
	if show_arrow:
		_arrow = Node2D.new()
		_arrow.top_level = true   # doesn't grow or spin with the heart
		_arrow.z_index = 5
		_arrow.draw.connect(_draw_arrow)
		add_child(_arrow)
	timer.start(lifetime)

	current_player = _get_current_player()

	if current_player != null:
		direction = (global_position - current_player.global_position).normalized()
	else:
		direction = Vector2.RIGHT

	velocity = direction * speed


func _process(_delta: float) -> void:
	if _arrow:
		_arrow.global_position = global_position + Vector2(0, -(12.0 * absf(global_scale.y) + arrow_gap))   # 12 = heart radius
		_arrow.visible = fmod(Time.get_ticks_msec() / 1000.0, arrow_blink) < arrow_blink * 0.6


# Small white arrow pointing down at the heart
func _draw_arrow() -> void:
	var tri := PackedVector2Array([Vector2(-11, -9), Vector2(11, -9), Vector2(0, 5)])
	_arrow.draw_colored_polygon(tri, Color.WHITE)


func _physics_process(delta: float) -> void:
	# Gradually slow down.
	speed = max(base_speed, speed - decelerration * delta)

	# Move and detect wall collisions.
	velocity = direction * speed

	var collision = move_and_collide(velocity * delta)

	if collision:
		# Bounce away from the wall.
		direction = direction.bounce(collision.get_normal()).normalized()
		velocity = direction * speed


func _get_current_player() -> Node2D:
	# With more than one player it takes turns going after each
	return BossTargets.pick(self)


func _on_timer_timeout() -> void:
	attackbox.monitoring = false
	attackbox.monitorable = false

	var tween_fade = get_tree().create_tween()
	tween_fade.tween_property(self, "modulate:a", 0.0, 0.333)

	await tween_fade.finished
	queue_free()

				
func flash_sprite(duration: float = 0.1) -> void:
	sprite_mat.set_shader_parameter("flash_amount", 1.0)

	await get_tree().create_timer(duration, false).timeout

	sprite_mat.set_shader_parameter("flash_amount", 0.0)


func _on_hitbox_area_entered(area: Area2D) -> void:
	if area.is_in_group("Playerattack") or area.is_in_group("Player") or area.is_in_group("item"):
		var enemies = get_tree().get_nodes_in_group("Enemy")
		for enemy in enemies:
			if enemy.has_method("take_damage"):
				enemy.take_damage(2)
				flash_sprite()
				break
