extends Player
# Silver: plays like Cream, but the airspin button is psychokinesis (grab an enemy, then throw it)

@onready var fly_component: Node = $Fly
@onready var psycho_component: Node = $Psychokinesis
@onready var stomp_component: Node = $Stomp
@onready var trick_component: Node = $Trick


func handle_air_actions(_is_grounded) -> void:
	fly_component.action()
	psycho_component.action()
	stomp_component.action()
	trick_component.action()

func handle_ground_action() -> void:
	psycho_component.action()

func handle_wall_mechanics() -> void:
	pass
