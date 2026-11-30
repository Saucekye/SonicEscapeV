extends Node2D

@onready var timer: Timer = $Timer
@onready var attackbox: Area2D = $Attackbox

@export var lifetime : float = 10

const PROJECTILE_SCALE : float = 3.0

var current_player
@export var start_speed : int = 650
@export var decelerration : int = 500
@export var base_speed : int = 350
@export var turn : float = 0.0   ## how fast it turns toward you, 0 is instantly
var speed : int = start_speed
var heading := Vector2.ZERO

func _ready() -> void:
	speed = start_speed
	timer.start(lifetime)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	current_player = _get_current_player()
	if current_player == null:
		return   # nobody to chase right now
	var to_player = (current_player.global_position- global_position).normalized()
	if turn > 0.0 and heading != Vector2.ZERO:
		# Turns slowly, so you can get out of its way
		var a := heading.angle_to(to_player)
		heading = heading.rotated(clampf(a, -turn * delta, turn * delta))
	else:
		heading = to_player
	global_position += heading * speed * delta
	if speed > base_speed:
		speed -= int(decelerration * delta)

func _get_current_player() -> Node2D:
	# With more than one player it takes turns going after each
	return BossTargets.pick(self)

func _on_timer_timeout() -> void:
	attackbox.monitoring = false
	attackbox.monitorable = false
	# tween until it disappears
	var tween_fade = get_tree().create_tween()
	tween_fade.tween_property(self, "modulate:a", 0, 0.333)
	await tween_fade.finished
	queue_free()
