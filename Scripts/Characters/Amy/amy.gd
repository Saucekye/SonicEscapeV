extends Player

@onready var swipe_attack_component: Node = $SwipeAttack
@onready var double_jump_component: Node = $DoubleJump
@onready var stomp_component: Node = $Stomp
@onready var trick_component: Node = $Trick

func handle_air_actions(is_grounded) -> void:
	swipe_attack_component.action()
	double_jump_component.action()
	stomp_component.action()
	trick_component.action()
	
func handle_ground_action() -> void:
	# Only triggers when not already swiping
	swipe_attack_component.action()
	
func handle_wall_mechanics() -> void:
	pass
