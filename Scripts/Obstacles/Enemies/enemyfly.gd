extends CharacterBody2D

const PSYCHIC := preload("res://Scripts/Characters/Components/psychokinesis.gd")

const SPEED = 300.0
const JUMP_VELOCITY = -100.0
const GRAVITY = 900
const HURT_JUMP_FORCE = -400.0
const DAMAGE_COOLDOWN = 0.5
const SPIN_SPEED = deg_to_rad(720)  # 720 deg/sec
const TOTAL_SPIN = deg_to_rad(360 * 4)  # 4 full spins

var direction := 0
var player_body = null
var enemy_body = null
var damage_timer = 0.0
var hurt = false
var dying = false
var _gone := false   # death() ran
var launch = 0

var spin = false
var spin_amount = 0.0

var smoke = preload("res://misc/explode/explosion.tscn")


func _ready() -> void:
	randomize()
	$Sprite2D/AnimationPlayer.play("idle")

func _physics_process(delta: float) -> void:
	if hurt and not is_on_floor():
		velocity.y += GRAVITY * delta

	if spin:
		var spin_step = SPIN_SPEED * delta
		spin_amount += spin_step
		$Sprite2D.rotation += spin_step
		if spin_amount >= TOTAL_SPIN:
			spin = false
			spin_amount = 0.0
			$Sprite2D.rotation = 0
			
	if is_on_floor() and hurt:
		death()

	if not hurt:
		damage(delta)
	else:
		dead()
		
	

	move_and_slide()

func damage(delta):
	if player_body != null:
		damage_timer -= delta
		if damage_timer <= 0.0:
			if not player_body.invincible:
				player_body.hurt()
				$AudioStreamPlayer2D.stream = load("res://Sounds/Obstacles/Enemies/16_enmsn_egft_sword_ver.wav")
				$AudioStreamPlayer2D.play()
				$Sprite2D/AnimationPlayer.play("attack")
				damage_timer = DAMAGE_COOLDOWN

func dead():
	if not dying:
		dying = true
		velocity.y = HURT_JUMP_FORCE
		velocity.x = launch
		$Sprite2D/AnimationPlayer.play("hurt")
		var sounds = [
			load("res://Sounds/Obstacles/Enemies/01_enmsn_cmn_damage1.wav"),
			load("res://Sounds/Obstacles/Enemies/01_enmsn_cmn_damage3.wav")
		]
		$AudioStreamPlayer2D.stream = sounds[randi() % sounds.size()]
		$AudioStreamPlayer2D.play()
		GlobalCanvasLayer.tricks += 1
		start_death_check()

func start_death_check() -> void:
	await get_tree().create_timer(SUPER_FLIGHT if _super_hit else 0.25).timeout


func death():
	if _gone:
		return
	if PSYCHIC.catch(self):
		return   # Silver caught it instead
	_gone = true
	Net.obj_gone(self, "enemy")   # online: defeated for everyone
	var boom = smoke.instantiate()
	boom.position = position
	get_parent().add_child(boom)
	boom.scale = Vector2(2,2)
	spin = false
	spin_amount = 0.0
	$Sprite2D.rotation = 0
	queue_free()

func _on_area_2d_area_entered(area: Area2D) -> void:
	# Super: just touching him sends it flying off the screen
	if area.is_in_group("Player") and not hurt and area.get_parent().get("is_super"):
		_super_smash(area.get_parent())
		return
	if area.is_in_group("Playerattack"):
		set_meta("hit_by", area.get_parent())   # who knocked it out (Silver catches his)
	if area.is_in_group("Enemy"):
		enemy_body = area.get_parent()
		while enemy_body and not (enemy_body is CharacterBody2D):
			enemy_body = enemy_body.get_parent()   # the area can sit under the sprite
		if enemy_body and enemy_body.get("hurt") == true:
			hurt = true
			if enemy_body.has_meta("hit_by"):
				set_meta("hit_by", enemy_body.get_meta("hit_by"))

	if area.is_in_group("Playerattack"):
		hurt = true
		GlobalSignals.emit_signal("camerashake")
		player_body = area.get_parent()
		if player_body.is_in_group("Player"):
			var player_position = player_body.global_position
			var enemy_position = global_position
			
			if "can_stomp" in player_body:
				if not player_body.can_stomp:
					player_body.can_stomp = true
					death()
					return

			if player_position.x < enemy_position.x:
				$Sprite2D.flip_h = true
				if player_body.time_elapsed > 60:
					spin = true
					launch = 650
				else:
					launch = 250
			else:
				$Sprite2D.flip_h = false
				if player_body.time_elapsed > 60:
					spin = true
					launch = -650
				else:
					launch = -250

	if area.is_in_group("Player"):
		player_body = area.get_parent()
		var player_position = player_body.global_position
		var enemy_position = global_position

		$Sprite2D.flip_h = player_position.x < enemy_position.x
		damage_timer = 0.0

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == "attack":
		$Sprite2D/AnimationPlayer.play("idle")

func _on_area_2d_area_exited(area: Area2D) -> void:
	if area.is_in_group("Player"):
		player_body = null


# Online: another player defeated this enemy
func net_remove(_kind: String) -> void:
	if not _gone:
		death()


const SUPER_LAUNCH := Vector2(4200, -1000)   # how hard Super sends it flying
const SUPER_FLIGHT := 1.25                    # seconds from the touch to it blowing up (fly off, barrage, boom)
var _super_hit := false

func _super_smash(by: Node2D) -> void:
	hurt = true
	_super_hit = true
	player_body = by
	set_meta("hit_by", by)
	var away := signf(global_position.x - by.global_position.x)
	if away == 0.0:
		away = 1.0
	launch = SUPER_LAUNCH.x * away
	spin = true
	dead()
	velocity.y = SUPER_LAUNCH.y
	preload("res://Scripts/Characters/super_fx.gd").chase(by, self, SUPER_FLIGHT)
