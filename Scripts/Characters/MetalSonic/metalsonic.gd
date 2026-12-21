extends Player

@onready var fly_component: Node = $Fly
@onready var airspin_component: Node = $Airspin
@onready var airspinup_component: Components_Action = $Airspinup
@onready var stomp_component: Node = $Stomp
@onready var trick_component: Node = $Trick
@onready var homingattack_component: Node = $"Homing Attack"
@onready var ground_boost_component: Components_Action = $GroundBoost
@onready var wall_jump_component: Node = $WallJump
@onready var drop_dash_component: Node = $DropDash

func handle_air_actions(is_grounded) -> void:
	# Don't Homing Attack if Down + ui_accept are pressed together
	if inp_just_pressed("ui_accept") and not inp_pressed("ui_down"):
		if homingattack_component.has_target():
			homingattack_component.action()
			return

	# Normal air actions
	fly_component.action()
	if flying:
		# Holding jump to fly isn't a drop dash
		drop_dash_charge = 0.0
		is_drop_dashing = false
	airspinup_component.action()
	airspin_component.action()
	stomp_component.action()
	trick_component.action()
	ground_boost_component.air_handler()

func handle_ground_action() -> void:
	drop_dash_component.action()
	ground_boost_component.action()

func handle_wall_mechanics() -> void:
	pass


func _on_boost_animation_finished() -> void:
	$Boost.play("default")
