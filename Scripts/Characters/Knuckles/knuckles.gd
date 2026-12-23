extends Player

@onready var glide_component: Node = $Glide
@onready var airup_component: Node = $Airup
@onready var airspin_component: Node = $Airspin
@onready var stomp_component: Node = $Stomp
@onready var trick_component: Node = $Trick
@onready var wall_climb_component: Node = $WallClimb
@onready var ground_boost_component: Components_Action = get_node_or_null("GroundBoost")   # Knuckles has none
var drill: Node   # digging through the ground (drill.gd)


func _ready() -> void:
	super._ready()
	if not scene_file_path.contains("/Knuckles/"):
		return   # Rouge shares this script: she doesn't dig
	drill = preload("res://Scripts/Characters/Knuckles/drill.gd").new()
	drill.name = "Drill"
	add_child(drill)


func _physics_process(delta) -> void:
	if drill and drill.active:
		drill.step(delta)   # underground: the drill moves him
		return
	super._physics_process(delta)
	if drill:
		drill.after_physics()

func handle_air_actions(is_grounded) -> void:
	glide_component.action()#
	airspin_component.action()	# Lower speed cap than Sonic's airspin (1300 vs 1200... actually 1300 here vs 1200 there)
	airup_component.action()
	stomp_component.action()
	trick_component.action()

func handle_ground_action() -> void:
	return
#	ground_boost_component.action()

func handle_wall_mechanics() -> void:
	wall_climb_component.action()
